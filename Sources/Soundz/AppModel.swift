import AppKit
import Combine

@MainActor
final class AppModel: ObservableObject {
    let ambient = AmbientEngine()
    let music = MusicPlayer()
    @Published var query = ""
    @Published private(set) var results: [Track] = []
    @Published private(set) var recent: [Track] = []
    @Published private(set) var isSearching = false
    @Published var searchError: String?
    @Published var hasSearched = false
    let hasYTDLP = YTDLP.extractorURL != nil
    private var searchTask: Task<Void, Never>?
    private var searchID = UUID()

    init() {
        if let data = UserDefaults.standard.data(forKey: "music.recent"),
           let tracks = try? JSONDecoder().decode([Track].self, from: data) { recent = Array(tracks.prefix(8)) }
        music.onTrackResolved = { [weak self] track in self?.remember(track) }
    }

    func search() {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        searchTask?.cancel()
        let token = UUID()
        searchID = token
        isSearching = true
        searchError = nil
        hasSearched = true
        let input = query
        searchTask = Task {
            do {
                let found = try await YTDLP().search(input)
                try Task.checkCancellation()
                guard searchID == token else { return }
                results = found
                isSearching = false
            } catch is CancellationError { }
            catch {
                guard searchID == token else { return }
                results = []
                isSearching = false
                searchError = error.localizedDescription
            }
        }
    }

    func clearSearch() {
        searchTask?.cancel()
        searchID = UUID()
        query = ""
        results = []
        hasSearched = false
        isSearching = false
        searchError = nil
    }

    func play(_ track: Track) { music.select(track, from: hasSearched ? results : recent) }

    func playAll() {
        let tracks = hasSearched ? results : recent
        guard let first = tracks.first else { return }
        if music.isRadioEnabled { music.toggleRadio() }
        music.play(first, queue: tracks)
    }

    private func remember(_ track: Track) {
        recent.removeAll { $0.webpageURL == track.webpageURL }
        recent.insert(track, at: 0)
        recent = Array(recent.prefix(8))
        if let data = try? JSONEncoder().encode(recent) { UserDefaults.standard.set(data, forKey: "music.recent") }
    }

    func pauseAll() { ambient.stop(); music.pause() }

    func shutdown() {
        searchTask?.cancel()
        ambient.stop()
        music.shutdown()
    }
}
