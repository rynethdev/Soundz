import Foundation
import AVFoundation
import CryptoKit

// Standalone checks also run with Command Line Tools (which omit XCTest).
struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw CheckFailure(description: message) }
}

func expectFailure(_ action: () throws -> Void) throws {
    var failed = false
    do { try action() } catch { failed = true }
    try expect(failed, "Expected invalid input to fail")
}

@main
struct SoundzChecks {
    static func main() async {
        let checks: [(String, () async throws -> Void)] = [
            ("Six distinct original clips decode and prepare for playback", ambientOriginals),
            ("Search input validation and flag isolation", searchInput),
            ("YouTube metadata with missing optional fields", metadata),
            ("Resolver rejects unusable stream URLs", resolver),
            ("Radio URLs normalize YouTube links and reject other hosts", radioURLs),
            ("Radio queue keeps order and filters duplicate recommendations", radioQueue),
            ("Long radio sessions keep bounded queue metadata", boundedRadio),
            ("Radio advances and replenishes with the panel closed", { try await continuousRadio() }),
            ("Pausing prevents pending radio requests from restarting playback", { try await pausedRadio() }),
            ("Finite playlists play in order and stop at the end", { try await finitePlaylist() }),
            ("Changing station discards stale recommendations", { try await changedRadio() }),
            ("Timeline keeps each track's real duration and handles live streams", { try await trackDurations() }),
            ("Concurrent stderr draining avoids pipe deadlock", processPipes),
            ("Process deadline terminates the helper", processDeadline),
            ("Task cancellation terminates the helper", processCancellation),
            ("Time formatting handles live and long audio", timeFormatting)
        ]
        var failures = 0
        for (name, run) in checks {
            do { try await run(); print("✓ \(name)") }
            catch { failures += 1; print("✗ \(name): \(error)") }
        }
        print("\(checks.count - failures)/\(checks.count) checks passed")
        exit(failures == 0 ? 0 : 1)
    }

    static func ambientOriginals() async throws {
        var fingerprints = Set<String>()
        for sound in AmbientSound.allCases {
            guard let url = AmbientLibrary.url(for: sound) else {
                throw CheckFailure(description: "Missing original clip for \(sound). Run scripts/import-apple-sounds.py.")
            }
            let data = try Data(contentsOf: url)
            fingerprints.insert(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
            let file = try AVAudioFile(forReading: url)
            let length = Double(file.length) / file.processingFormat.sampleRate
            try expect(length > 10, "Original clip too short: \(sound)")
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 48_000) else {
                throw CheckFailure(description: "Cannot decode \(sound)")
            }
            try file.read(into: buffer)
            guard let channel = buffer.floatChannelData?[0] else { throw CheckFailure(description: "No PCM audio") }
            let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
            try expect(power > 0.000001, "Original clip is silent: \(sound)")
            let player = try AVAudioPlayer(contentsOf: url)
            try expect(player.prepareToPlay(), "Original clip cannot play: \(sound)")
            player.stop()
        }
        try expect(fingerprints.count == AmbientSound.allCases.count, "Two sounds use the same audio")
    }

    static func searchInput() async throws {
        let query = try YTDLP.target(for: "  Nujabes jazz  ")
        try expect(query == "ytsearch6:Nujabes jazz", "Query normalization failed")
        let flags = try YTDLP.target(for: "--exec malicious")
        try expect(flags == "ytsearch6:--exec malicious", "Flag-like text wasn't treated as a query")
        try expectFailure { _ = try YTDLP.target(for: "file:///etc/passwd") }
        try expectFailure { _ = try YTDLP.target(for: "") }
        try expectFailure { _ = try YTDLP.target(for: String(repeating: "a", count: 501)) }
        let link = "https://www.youtube.com/watch?v=test&list=hello"
        let target = try YTDLP.target(for: link)
        try expect(target == link, "URL query parameters were altered")
    }

    static func metadata() async throws {
        let object: [String: Any] = ["id": "abc123", "title": "A track", "ie_key": "Youtube",
                                     "channel": "An artist", "duration": 120,
                                     "thumbnails": [["url": "https://example.com/image.jpg"]]]
        guard let track = Track.parse(object) else { throw CheckFailure(description: "Flat result not parsed") }
        try expect(track.webpageURL.absoluteString == "https://www.youtube.com/watch?v=abc123", "Missing video URL")
        try expect(track.artist == "An artist" && track.duration == 120 && track.thumbnail != nil, "Missing metadata")
        try expect(Track.parse(["id": "bad", "title": "Missing URL"]) == nil, "Invalid track accepted")
    }

    static func resolver() async throws {
        let track = Track(id: "1", title: "One", artist: "Artist", webpageURL: URL(string: "https://example.com/one")!,
                          thumbnail: nil, duration: nil)
        try expectFailure { _ = try YTDLP.decodeAudio(Data("{}".utf8), fallback: track) }
        try expectFailure { _ = try YTDLP.decodeAudio(Data(#"{"url":"file:///tmp/test"}"#.utf8), fallback: track) }
        let result = try YTDLP.decodeAudio(Data(#"{"url":"https://example.com/audio.m4a"}"#.utf8), fallback: track)
        try expect(result.track == track && result.url.pathExtension == "m4a", "Compatible stream rejected")
    }

    static func radioTrack(_ number: Int) -> Track {
        let id = String(format: "test%07d", number)
        return Track(id: id, title: "Test \(number)", artist: "Soundz checks",
                     webpageURL: URL(string: "https://www.youtube.com/watch?v=\(id)")!, thumbnail: nil, duration: 0.6)
    }

    static func radioURLs() async throws {
        var track = radioTrack(1)
        let id = track.id
        track = Track(id: id, title: "Short URL", artist: "Test", webpageURL: URL(string: "https://youtu.be/\(id)?t=30")!, thumbnail: nil, duration: nil)
        let url = try YTDLP.radioURL(for: track)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        try expect(items.first(where: { $0.name == "list" })?.value == "RD\(id)", "Wrong mix seed")
        try expect(track.identity == radioTrack(1).identity, "Same video was treated as two tracks")
        let external = Track(id: id, title: "Other host", artist: "Test", webpageURL: URL(string: "https://youtube.com.example.org/watch?v=\(id)")!, thumbnail: nil, duration: nil)
        try expectFailure { _ = try YTDLP.radioURL(for: external) }
    }

    static func radioQueue() async throws {
        let tracks = (0..<5).map(radioTrack)
        var queue = PlaybackQueue()
        queue.reset([tracks[0], tracks[1], tracks[1], tracks[2]], startingAt: tracks[1])
        try expect(queue.current?.id == tracks[1].id && queue.previous?.id == tracks[0].id && queue.next?.id == tracks[2].id, "Playlist navigation lost its order")
        let count = queue.appendRecommendations([tracks[1], tracks[2], tracks[3], tracks[3], tracks[4]])
        try expect(count == 2 && queue.upcoming.map(\.id) == [tracks[2].id, tracks[3].id, tracks[4].id], "Repeated or unordered recommendations")
        queue.select(tracks[4])
        try expect(queue.next == nil && queue.previous?.id == tracks[3].id, "Selecting a queued track replaced the list")
    }

    static func boundedRadio() async throws {
        var queue = PlaybackQueue()
        queue.reset([radioTrack(0)], startingAt: radioTrack(0))
        for batch in 0..<80 {
            let recommendations = ((batch * 8 + 1)...(batch * 8 + 8)).map(radioTrack)
            _ = queue.appendRecommendations(recommendations)
            for _ in 0..<8 { if let next = queue.next { queue.select(next) } }
            try expect(queue.tracks.count <= 19, "Queue metadata grows without bounds")
            try expect(queue.appendRecommendations([radioTrack(batch * 8 + 8)]) == 0, "A recently played track was repeated")
        }
    }

    static func silentFixture() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("soundz-check-\(UUID().uuidString).caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let frames: AVAudioFrameCount = 26_460
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for index in 0..<Int(frames) { buffer.floatChannelData![0][index] = Float(sin(Double(index) * 0.06) * 0.05) }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }

    @MainActor
    static func waitUntil(_ condition: () -> Bool, seconds: Double = 8) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline { try await Task.sleep(nanoseconds: 50_000_000) }
        try expect(condition(), "Playback state did not arrive before the deadline")
    }

    @MainActor
    static func continuousRadio() async throws {
        let fixture = try silentFixture()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let suite = "soundz-checks-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var recommendations = 0
        var played: [String] = []
        let player = MusicPlayer(defaults: defaults, muted: true, resolve: { track in
            ResolvedAudio(track: track, url: fixture, userAgent: nil, mimeType: nil, formatID: nil)
        }, recommend: { seed, _ in
            recommendations += 1
            return (0..<24).map { radioTrack(recommendations * 24 + $0) }
        })
        defer { player.shutdown() }
        player.onTrackResolved = { played.append($0.id) }
        player.startRadio(from: radioTrack(0))
        try await waitUntil({ played.count >= 8 && recommendations >= 2 }, seconds: 12)
        try expect(Set(played).count == played.count, "Radio repeated a recent track")
        try expect(player.upcoming.count > 0 && player.isRadioEnabled, "Radio did not replenish")
        player.toggleRadio()
        try expect(!player.isRadioEnabled && !player.upcoming.isEmpty, "Disabling radio discarded the existing list")
    }

    @MainActor
    static func pausedRadio() async throws {
        let fixture = try silentFixture()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let suite = "soundz-checks-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = MusicPlayer(defaults: defaults, muted: true, resolve: { track in
            ResolvedAudio(track: track, url: fixture, userAgent: nil, mimeType: nil, formatID: nil)
        }, recommend: { _, _ in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            return (1..<8).map(radioTrack)
        })
        defer { player.shutdown() }
        player.startRadio(from: radioTrack(0))
        try await waitUntil({ player.current != nil && player.isFetchingRadio })
        player.pause()
        try await Task.sleep(nanoseconds: 1_200_000_000)
        try expect(!player.isPlaying && !player.isLoading && !player.isFetchingRadio, "A cancelled radio task restarted playback")
        try expect(player.queue.count == 1, "A cancelled radio task changed the queue")
    }

    @MainActor
    static func finitePlaylist() async throws {
        let fixture = try silentFixture()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let suite = "soundz-checks-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var played: [String] = []
        let tracks = (0..<3).map(radioTrack)
        let player = MusicPlayer(defaults: defaults, muted: true, resolve: { track in
            ResolvedAudio(track: track, url: fixture, userAgent: nil, mimeType: nil, formatID: nil)
        }, recommend: { _, _ in throw CheckFailure(description: "Finite playlist requested radio") })
        defer { player.shutdown() }
        player.onTrackResolved = { played.append($0.id) }
        player.play(tracks[0], queue: tracks)
        try await waitUntil({ played.count == 3 && !player.isPlaying && !player.isLoading })
        try expect(played == tracks.map(\.id), "Finite playlist played out of order")
        try expect(!player.canGoForward && !player.isRadioEnabled, "Finite playlist did not stop")
    }

    @MainActor
    static func changedRadio() async throws {
        let fixture = try silentFixture()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let suite = "soundz-checks-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = MusicPlayer(defaults: defaults, muted: true, resolve: { track in
            ResolvedAudio(track: track, url: fixture, userAgent: nil, mimeType: nil, formatID: nil)
        }, recommend: { seed, _ in
            if seed.id == radioTrack(0).id {
                try? await Task.sleep(nanoseconds: 400_000_000)
                return (1..<8).map(radioTrack)
            }
            return (200..<208).map(radioTrack)
        })
        defer { player.shutdown() }
        player.startRadio(from: radioTrack(0))
        try await waitUntil({ player.current != nil && player.isFetchingRadio })
        player.startRadio(from: radioTrack(100))
        try await waitUntil({ player.current?.id == radioTrack(100).id && !player.upcoming.isEmpty })
        try await Task.sleep(nanoseconds: 500_000_000)
        let oldIDs = Set((0..<8).map { radioTrack($0).id })
        try expect(player.queue.allSatisfy { !oldIDs.contains($0.id) }, "An old station's response contaminated the new queue")
    }

    @MainActor
    static func trackDurations() async throws {
        let fixture = try silentFixture()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let suite = "soundz-checks-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let player = MusicPlayer(defaults: defaults, muted: true, resolve: { track in
            ResolvedAudio(track: track, url: fixture, userAgent: nil, mimeType: nil, formatID: nil)
        })
        defer { player.shutdown() }
        player.setPanelVisible(true)
        for (number, length) in [(1, 175.0), (2, 732.0)] {
            let base = radioTrack(number)
            let track = Track(id: base.id, title: base.title, artist: base.artist, webpageURL: base.webpageURL, thumbnail: nil, duration: length)
            player.play(track, queue: [track])
            try await waitUntil({ player.current?.id == track.id && !player.isLoading })
            player.pause()
            try await Task.sleep(nanoseconds: 600_000_000)
            try expect(player.duration == length, "AVPlayer's estimate overwrote the track's actual duration")
            player.seek(to: -10)
            try expect(player.elapsed == 0, "Negative seek was not clamped")
            player.seek(to: .nan)
            try expect(player.elapsed.isFinite, "Invalid seek contaminated the timeline")
        }
        let base = radioTrack(3)
        let unknown = Track(id: base.id, title: "Unknown length", artist: base.artist, webpageURL: base.webpageURL, thumbnail: nil, duration: nil)
        player.play(unknown, queue: [unknown])
        try await waitUntil({ player.current?.id == unknown.id && !player.isLoading })
        player.pause()
        try expect(abs(player.duration - 0.6) < 0.05, "Unknown track kept the previous duration instead of using its asset")
        var live = radioTrack(4)
        live.isLive = true
        player.play(live, queue: [live])
        try await waitUntil({ player.current?.id == live.id && !player.isLoading })
        player.pause()
        try expect(player.duration == 0, "Live stream got a misleading fixed duration")
    }

    static func processPipes() async throws {
        let data = try await ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "i=0; while [ $i -lt 5000 ]; do printf 'error error error error error error\\n' >&2; i=$((i+1)); done; printf 'ok'"], timeout: 10)
        try expect(String(decoding: data, as: UTF8.self) == "ok", "Output corrupted")
    }

    static func processDeadline() async throws {
        let start = Date()
        var failed = false
        do {
            _ = try await ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"], timeout: 0.15)
        } catch { failed = error.localizedDescription.contains("tardó") }
        try expect(failed && Date().timeIntervalSince(start) < 3, "Deadline didn't terminate the process")
    }

    static func processCancellation() async throws {
        let start = Date()
        let task = Task { try await ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"]) }
        try await Task.sleep(nanoseconds: 100_000_000)
        task.cancel()
        var cancelled = false
        do { _ = try await task.value } catch { cancelled = error is CancellationError }
        try expect(cancelled && Date().timeIntervalSince(start) < 3, "Cancellation didn't terminate the process")
    }

    static func timeFormatting() async throws {
        try expect(clockText(.nan) == "0:00" && clockText(.infinity) == "0:00", "Invalid duration formatting")
        try expect(clockText(123) == "2:03" && clockText(3661) == "1:01:01", "Long duration formatting")
    }
}
