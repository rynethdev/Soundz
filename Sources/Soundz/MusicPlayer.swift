import AVFoundation
import Combine

@MainActor
final class MusicPlayer: ObservableObject {
    @Published private(set) var current: Track?
    @Published private(set) var pending: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var playlist = PlaybackQueue()
    @Published private(set) var isRadioEnabled = false
    @Published private(set) var isFetchingRadio = false
    @Published private(set) var radioSeed: Track?
    @Published private(set) var radioError: String?
    @Published var error: String?
    @Published var volume: Double {
        didSet {
            player.volume = Float(volume)
            defaults.set(volume, forKey: "music.volume")
        }
    }
    private let player = AVPlayer()
    private let defaults: UserDefaults
    private let resolveAudio: (Track) async throws -> ResolvedAudio
    private let recommend: (Track, Int) async throws -> [Track]
    private var resolutionTask: Task<Void, Never>?
    private var radioTask: Task<Void, Never>?
    private var request = UUID(), radioRequest = UUID()
    private var wantsPlayback = false
    private var waitingForRadio = false
    private var consecutiveFailures = 0
    private var itemObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var timeObserver: Any?
    var onTrackResolved: ((Track) -> Void)?

    init(defaults: UserDefaults = .standard, muted: Bool = false,
         resolve: @escaping (Track) async throws -> ResolvedAudio = { try await YTDLP().resolve($0) },
         recommend: @escaping (Track, Int) async throws -> [Track] = { try await YTDLP().radio($0, count: $1) }) {
        self.defaults = defaults
        self.resolveAudio = resolve
        self.recommend = recommend
        volume = defaults.object(forKey: "music.volume") as? Double ?? 0.65
        player.volume = Float(volume)
        player.isMuted = muted
        player.automaticallyWaitsToMinimizeStalling = true
        rateObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let playing = player.timeControlStatus != .paused
            Task { @MainActor in self?.isPlaying = playing }
        }
    }

    var queue: [Track] { playlist.tracks }
    var upcoming: [Track] { playlist.upcoming }
    var canGoBack: Bool { playlist.previous != nil }
    var canGoForward: Bool { playlist.next != nil || isRadioEnabled }

    func select(_ track: Track, from list: [Track]) {
        if isRadioEnabled, track.youtubeID != nil { startRadio(from: track) }
        else {
            if isRadioEnabled { toggleRadio() }
            play(track, queue: list)
        }
    }

    func play(_ track: Track, queue: [Track]? = nil) {
        resolutionTask?.cancel()
        if let queue { playlist.reset(queue, startingAt: track) }
        else { playlist.select(track) }
        let token = UUID()
        request = token
        wantsPlayback = true
        waitingForRadio = false
        pending = track
        isLoading = true
        error = nil
        resolutionTask = Task {
            do {
                let audio = try await resolveAudio(track)
                try Task.checkCancellation()
                guard request == token, wantsPlayback else { return }
                replace(with: audio)
            } catch is CancellationError { }
            catch {
                guard request == token else { return }
                pending = nil
                isLoading = false
                handlePlaybackFailure(error.localizedDescription)
            }
        }
    }

    func startRadio(from seed: Track, playSeed: Bool = true) {
        cancelRadioFetch()
        isRadioEnabled = true
        radioSeed = seed
        radioError = nil
        consecutiveFailures = 0
        playlist.reset([seed], startingAt: seed)
        if current?.identity == seed.identity, pending == nil {
            if playSeed { wantsPlayback = true; player.play() }
        } else if playSeed { play(seed) }
        replenishRadio(force: true)
    }

    func toggleRadio() {
        if isRadioEnabled {
            isRadioEnabled = false
            cancelRadioFetch()
            radioError = nil
            if waitingForRadio { waitingForRadio = false; isLoading = false; wantsPlayback = false; player.pause() }
        } else if let seed = pending ?? current {
            startRadio(from: seed, playSeed: false)
        }
    }

    func retryRadio() {
        guard isRadioEnabled else { return }
        if waitingForRadio { wantsPlayback = true; isLoading = true }
        replenishRadio(force: true)
    }

    private func replenishRadio(force: Bool = false) {
        guard isRadioEnabled, !isFetchingRadio, force || (wantsPlayback && upcoming.count <= 2),
              let seed = pending ?? current ?? radioSeed else { return }
        let token = UUID()
        radioRequest = token
        radioSeed = seed
        isFetchingRadio = true
        radioError = nil
        radioTask = Task {
            do {
                var candidates = try await recommend(seed, 24)
                try Task.checkCancellation()
                guard radioRequest == token, isRadioEnabled else { return }
                var added = playlist.appendRecommendations(candidates)
                if added == 0 {
                    candidates = try await recommend(seed, 60)
                    try Task.checkCancellation()
                    guard radioRequest == token, isRadioEnabled else { return }
                    added = playlist.appendRecommendations(candidates)
                }
                isFetchingRadio = false
                radioTask = nil
                if added == 0 { radioError = "No llegaron canciones nuevas. Puedes reintentar la radio." }
                if waitingForRadio, wantsPlayback {
                    if let next = playlist.next { play(next) }
                    else { stopWaitingForRadio() }
                }
            } catch is CancellationError { }
            catch {
                guard radioRequest == token else { return }
                isFetchingRadio = false
                radioTask = nil
                radioError = "No se pudo ampliar la radio. Revisa tu conexión y reintenta."
                if waitingForRadio { stopWaitingForRadio() }
            }
        }
    }

    private func cancelRadioFetch() {
        radioTask?.cancel()
        radioTask = nil
        radioRequest = UUID()
        isFetchingRadio = false
    }

    private func stopWaitingForRadio() {
        isLoading = false
        wantsPlayback = false
        player.pause()
        // Keep this flag so Play retries the radio instead of replaying an ended track.
        waitingForRadio = true
    }

    private func replace(with audio: ResolvedAudio) {
        clearItemObservers()
        let item = AVPlayerItem(asset: audio.makeAsset())
        item.preferredForwardBufferDuration = 15
        current = audio.track
        pending = nil
        elapsed = 0
        duration = 0
        updateDuration(from: item)
        player.replaceCurrentItem(with: item)
        onTrackResolved?(audio.track)
        itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                switch status {
                case .readyToPlay:
                    if self.pending == nil { self.isLoading = false }
                    self.consecutiveFailures = 0
                    self.updateDuration(from: item)
                case .failed:
                    guard self.pending == nil else { return }
                    self.player.pause()
                    self.isLoading = false
                    self.handlePlaybackFailure("No se pudo reproducir este stream. Prueba otra pista o vuelve a cargarla.")
                default: break
                }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item, self.pending == nil, self.wantsPlayback else { return }
                self.advance()
            }
        }
        failedObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime,
                                                                object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item, self.pending == nil else { return }
                self.isLoading = false
                self.handlePlaybackFailure("Se interrumpió el stream. Pulsa reproducir para intentarlo otra vez.")
            }
        }
        player.play()
        replenishRadio()
    }

    private func handlePlaybackFailure(_ message: String) {
        consecutiveFailures += 1
        if isRadioEnabled, wantsPlayback, consecutiveFailures <= 3 {
            radioError = "Se omitió una pista que no estaba disponible."
            advance()
        } else {
            player.pause()
            wantsPlayback = false
            error = message
        }
    }

    private func advance() {
        if let next = playlist.next { play(next) }
        else if isRadioEnabled {
            waitingForRadio = true
            isLoading = true
            replenishRadio(force: true)
        } else {
            wantsPlayback = false
            player.pause()
            player.seek(to: .zero)
            elapsed = 0
        }
    }

    func toggle() {
        if isLoading { pause(); return }
        if waitingForRadio, isRadioEnabled {
            wantsPlayback = true
            isLoading = true
            replenishRadio(force: true)
            return
        }
        guard let current else { return }
        if player.currentItem?.status == .failed || error != nil { play(current) }
        else if player.timeControlStatus != .paused { pause() }
        else { wantsPlayback = true; player.play(); replenishRadio() }
    }

    func pause() {
        wantsPlayback = false
        resolutionTask?.cancel()
        request = UUID()
        cancelRadioFetch()
        if pending != nil, let current { playlist.select(current) }
        pending = nil
        isLoading = false
        player.pause()
    }

    func next() {
        wantsPlayback = true
        advance()
    }

    func previous() {
        if elapsed > 3 { seek(to: 0); return }
        guard let previous = playlist.previous else { return }
        play(previous)
    }

    func seek(to seconds: Double) {
        guard duration > 0, seconds.isFinite else { return }
        let target = min(max(seconds, 0), duration)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 0.1, preferredTimescale: 600))
        elapsed = target
    }

    private func updateDuration(from item: AVPlayerItem) {
        // DASH streams can expose a wrong AVPlayer estimate. yt-dlp's resolved
        // video metadata is authoritative, and resets with each selected track.
        if current?.isLive == true { duration = 0 }
        else if let known = current?.duration, known.isFinite, known > 0 { duration = known }
        else {
            let estimate = item.duration.seconds
            duration = estimate.isFinite && estimate > 0 ? estimate : 0
        }
    }

    func setPanelVisible(_ visible: Bool) {
        if let timeObserver { player.removeTimeObserver(timeObserver); self.timeObserver = nil }
        guard visible else { return }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                      queue: .main) { [weak self] time in
            Task { @MainActor in
                self?.elapsed = time.seconds.isFinite ? max(time.seconds, 0) : 0
                if let item = self?.player.currentItem { self?.updateDuration(from: item) }
            }
        }
    }

    func shutdown() {
        pause()
        setPanelVisible(false)
        clearItemObservers()
        player.replaceCurrentItem(with: nil)
    }

    private func clearItemObservers() {
        itemObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver = nil }
        if let failedObserver { NotificationCenter.default.removeObserver(failedObserver); self.failedObserver = nil }
    }
}
