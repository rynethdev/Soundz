import Foundation

enum AmbientSound: String, CaseIterable, Identifiable {
    case rain, ocean, fire, brown, pink, white
    var id: String { rawValue }
    var appleName: String {
        switch self {
        case .rain: return "Rain"
        case .ocean: return "Ocean"
        case .fire: return "Fire"
        case .brown: return "BrownNoise"
        case .pink: return "PinkNoise"
        case .white: return "WhiteNoise"
        }
    }
    var title: String {
        switch self {
        case .rain: return "Lluvia"
        case .ocean: return "Océano"
        case .fire: return "Chimenea"
        case .brown: return "Ruido marrón"
        case .pink: return "Ruido rosa"
        case .white: return "Ruido blanco"
        }
    }
    var symbol: String {
        switch self {
        case .rain: return "cloud.rain"
        case .ocean: return "water.waves"
        case .fire: return "flame"
        case .brown: return "waveform.path"
        case .pink: return "waveform"
        case .white: return "sparkles"
        }
    }
}

struct Track: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let artist: String
    let webpageURL: URL
    let thumbnail: URL?
    let duration: Double?
    var isLive: Bool? = nil

    var youtubeID: String? {
        let host = webpageURL.host?.lowercased() ?? ""
        let parts = webpageURL.pathComponents.filter { $0 != "/" }
        let value: String?
        if host == "youtu.be" { value = parts.first }
        else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            value = URLComponents(url: webpageURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "v" })?.value
                ?? (parts.first.map { ["shorts", "embed", "live"].contains($0) } == true ? parts.dropFirst().first : nil)
        } else { value = nil }
        guard let value, value.count == 11,
              value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
        return value
    }

    var identity: String { youtubeID.map { "youtube:\($0)" } ?? webpageURL.absoluteString }

    static func parse(_ object: [String: Any]) -> Track? {
        let id = object["id"] as? String ?? UUID().uuidString
        let candidate = object["webpage_url"] as? String
            ?? object["original_url"] as? String
            ?? object["url"] as? String
        let youtube = (object["ie_key"] as? String ?? object["extractor_key"] as? String ?? "")
            .lowercased().contains("youtube")
        let url = candidate.flatMap(httpURL) ?? (youtube ? httpURL("https://www.youtube.com/watch?v=\(id)") : nil)
        guard let url, let title = object["title"] as? String else { return nil }
        let thumbnails = object["thumbnails"] as? [[String: Any]]
        let image = object["thumbnail"] as? String ?? thumbnails?.last?["url"] as? String
        let duration = (object["duration"] as? NSNumber)?.doubleValue
        let live = (object["is_live"] as? Bool == true) || (object["live_status"] as? String == "is_live")
        return Track(id: id, title: title,
                     artist: object["artist"] as? String ?? object["uploader"] as? String
                        ?? object["channel"] as? String ?? "Audio en streaming",
                     webpageURL: url, thumbnail: image.flatMap(httpURL),
                     duration: live ? nil : duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }, isLive: live)
    }
}

func httpURL(_ text: String) -> URL? {
    guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
          ["http", "https"].contains(scheme), url.host != nil else { return nil }
    return url
}

func clockText(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let value = Int(min(seconds, 359_999))
    return value >= 3600
        ? String(format: "%d:%02d:%02d", value / 3600, (value / 60) % 60, value % 60)
        : String(format: "%d:%02d", value / 60, value % 60)
}

enum SoundzError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let value): return value }
    }
}
