import Foundation

// Keep navigation and recent deduplication bounded even during a long radio session.
struct PlaybackQueue {
    private(set) var tracks: [Track] = []
    private(set) var index: Int?
    private var recentKeys: [String] = []
    private var knownKeys = Set<String>()
    var current: Track? { index.flatMap { tracks.indices.contains($0) ? tracks[$0] : nil } }
    var upcoming: [Track] { index.map { Array(tracks.dropFirst($0 + 1)) } ?? [] }
    var next: Track? { upcoming.first }
    var previous: Track? { index.flatMap { $0 > 0 ? tracks[$0 - 1] : nil } }

    mutating func reset(_ list: [Track], startingAt seed: Track) {
        tracks = []
        index = nil
        recentKeys = []
        knownKeys = []
        for track in list where !knownKeys.contains(track.identity) {
            tracks.append(track)
            remember(track.identity)
        }
        select(seed)
    }

    mutating func select(_ track: Track) {
        if let found = tracks.firstIndex(where: { $0.identity == track.identity }) { index = found }
        else { tracks.append(track); index = tracks.count - 1; remember(track.identity) }
        // Preserve ten previous tracks for Back; discard older queue metadata.
        if let index, index > 10 {
            let removed = index - 10
            tracks.removeFirst(removed)
            self.index = 10
        }
    }

    @discardableResult
    mutating func appendRecommendations(_ candidates: [Track], limit: Int = 8) -> Int {
        let capacity = min(limit, max(0, 40 - tracks.count))
        guard capacity > 0 else { return 0 }
        var added = 0
        for track in candidates {
            guard !knownKeys.contains(track.identity), !tracks.contains(where: { $0.identity == track.identity }) else { continue }
            tracks.append(track)
            remember(track.identity)
            added += 1
            if added == capacity { break }
        }
        return added
    }

    private mutating func remember(_ key: String) {
        guard knownKeys.insert(key).inserted else { return }
        recentKeys.append(key)
        if recentKeys.count > 300 { knownKeys.remove(recentKeys.removeFirst()) }
    }
}
