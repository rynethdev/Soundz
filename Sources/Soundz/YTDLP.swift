import Foundation
import AVFoundation

struct ResolvedAudio {
    let track: Track
    let url: URL
    let userAgent: String?
    let mimeType: String?
    let formatID: String?

    func makeAsset() -> AVURLAsset {
        var options: [String: Any] = [:]
        if let userAgent { options[AVURLAssetHTTPUserAgentKey] = userAgent }
        return AVURLAsset(url: url, options: options)
    }

}

struct YTDLP {
    static var extractorURL: URL? {
        Bundle.main.url(forResource: "yt-dlp", withExtension: "zip") ?? executable(named: "yt-dlp")
    }

    static func executable(named name: String) -> URL? {
        let paths = [Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers").path,
                     URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".tools").path,
                     "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin",
                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".bun/bin").path]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        return paths.filter { !$0.isEmpty }.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func target(for input: String, searchCount: Int = 6) throws -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 500 else {
            throw SoundzError.message("Escribe una búsqueda o un enlace de hasta 500 caracteres.")
        }
        if let url = httpURL(text) { return url.absoluteString }
        guard !text.contains("://") else {
            throw SoundzError.message("Usa un enlace http o https.")
        }
        return "ytsearch\(searchCount):\(text)"
    }

    private var baseArguments: [String] {
        var args = ["--ignore-config", "--no-plugin-dirs", "--no-colors", "--no-progress",
                    "--no-warnings", "--skip-download", "--socket-timeout", "12",
                    "--retries", "1", "--extractor-retries", "1"]
        if let node = Self.executable(named: "node") {
            args += ["--js-runtimes", "node:\(node.path)"]
        } else if let bun = Self.executable(named: "bun") {
            args += ["--js-runtimes", "bun:\(bun.path)"]
        }
        return args
    }

    func search(_ input: String) async throws -> [Track] {
        let target = try Self.target(for: input)
        let limit = httpURL(target) == nil ? "6" : "50"
        let data = try await invoke(baseArguments + ["--flat-playlist", "--playlist-end", limit,
                                                    "--dump-single-json", "--", target])
        let object = try Self.json(data)
        let entries = object["entries"] as? [[String: Any]] ?? [object]
        let tracks = entries.compactMap(Track.parse)
        guard !tracks.isEmpty else { throw SoundzError.message("No se encontraron pistas. Prueba otra búsqueda.") }
        return tracks
    }

    func resolve(_ track: Track) async throws -> ResolvedAudio {
        // AVFoundation can report doubled timing for YouTube's DASH M4A.
        // Its audio HLS formats have correct native timing and seeking.
        let audioFormats = "bestaudio[ext=m4a]/bestaudio[ext=mp3]/bestaudio[protocol=m3u8_native]/bestaudio[protocol=m3u8]/worst[ext=mp4]"
        let formats = track.youtubeID == nil ? audioFormats : "bestaudio[protocol^=m3u8]/" + audioFormats
        let data = try await invoke(baseArguments + ["--no-playlist", "--check-formats", "--dump-single-json",
            "-f", formats,
            "--", track.webpageURL.absoluteString])
        return try Self.decodeAudio(data, fallback: track)
    }

    static func radioURL(for track: Track) throws -> URL {
        guard let id = track.youtubeID else {
            throw SoundzError.message("La radio está disponible para canciones de YouTube. Busca una canción para comenzar.")
        }
        var parts = URLComponents(string: "https://www.youtube.com/watch")!
        parts.queryItems = [URLQueryItem(name: "v", value: id), URLQueryItem(name: "list", value: "RD\(id)"),
                            URLQueryItem(name: "start_radio", value: "1")]
        return parts.url!
    }

    func radio(_ seed: Track, count: Int = 24) async throws -> [Track] {
        let url = try Self.radioURL(for: seed)
        let data = try await invoke(baseArguments + ["--flat-playlist", "--yes-playlist", "--playlist-end",
            String(min(max(count, 1), 60)), "--dump-single-json", "--", url.absoluteString])
        let object = try Self.json(data)
        let entries = object["entries"] as? [[String: Any]] ?? []
        let tracks = entries.compactMap(Track.parse).filter { $0.youtubeID != nil }
        guard !tracks.isEmpty else { throw SoundzError.message("YouTube no devolvió una radio para esta canción. Prueba otra pista.") }
        return tracks
    }

    static func decodeAudio(_ data: Data, fallback: Track) throws -> ResolvedAudio {
        let object = try json(data)
        guard let value = object["url"] as? String, let url = httpURL(value) else {
            throw SoundzError.message("Esta pista no tiene un stream de audio compatible con macOS.")
        }
        let ext = object["ext"] as? String
        let hls = (object["protocol"] as? String ?? "").contains("m3u8")
        let mime: String? = hls ? nil : ext == "m4a" ? "audio/mp4" : ext == "mp3" ? "audio/mpeg" : nil
        let headers = object["http_headers"] as? [String: String]
        return ResolvedAudio(track: Track.parse(object) ?? fallback, url: url,
                             userAgent: headers?["User-Agent"], mimeType: mime,
                             formatID: object["format_id"] as? String)
    }

    private static func json(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SoundzError.message("yt-dlp devolvió una respuesta no válida.")
        }
        return object
    }

    private func invoke(_ arguments: [String]) async throws -> Data {
        guard let executable = Self.extractorURL else {
            throw SoundzError.message("Falta yt-dlp. Instálalo con: brew install yt-dlp deno")
        }
        if executable.pathExtension == "zip" {
            guard let python = Self.executable(named: "python3") else {
                throw SoundzError.message("El reproductor necesita Python 3.11 o posterior para abrir yt-dlp.")
            }
            return try await ProcessRunner.run(executable: python, arguments: [executable.path] + arguments)
        }
        return try await ProcessRunner.run(executable: executable, arguments: arguments)
    }
}

// Pipes are drained concurrently so verbose failures cannot block the subprocess.
// Cancellation and deadlines terminate the helper; it never stays resident.
enum ProcessRunner {
    static func run(executable: URL, arguments: [String], timeout: TimeInterval = 50) async throws -> Data {
        let job = ProcessJob()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do { continuation.resume(returning: try job.run(executable, arguments, timeout: timeout)) }
                    catch { continuation.resume(throwing: error) }
                }
            }
        }, onCancel: { job.cancel() })
    }
}

private final class ProcessJob: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    private var timedOut = false

    func cancel(timeout: Bool = false) {
        lock.lock()
        cancelled = true
        timedOut = timedOut || timeout
        let running = process
        if running?.isRunning == true { running?.terminate() }
        lock.unlock()
        // Some network helpers ignore SIGTERM while blocked in I/O.
        if let running {
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                if running.isRunning { kill(running.processIdentifier, SIGKILL) }
            }
        }
    }

    func run(_ executable: URL, _ arguments: [String], timeout: TimeInterval) throws -> Data {
        let child = Process()
        let stdout = Pipe(), stderr = Pipe()
        child.executableURL = executable
        child.arguments = arguments
        child.standardOutput = stdout
        child.standardError = stderr
        child.standardInput = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (environment["PATH"] ?? "")
        child.environment = environment
        lock.lock()
        if cancelled { lock.unlock(); throw CancellationError() }
        do { try child.run(); process = child; lock.unlock() }
        catch { lock.unlock(); throw error }

        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler { [weak self] in self?.cancel(timeout: true) }
        timer.resume()
        defer { timer.cancel() }

        let errors = PipeData()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errors.set(stderr.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        child.waitUntilExit()
        group.wait()
        lock.lock()
        let expired = timedOut, stopped = cancelled
        process = nil
        lock.unlock()
        if expired { throw SoundzError.message("La conexión tardó demasiado. Vuelve a intentarlo.") }
        if stopped { throw CancellationError() }
        guard child.terminationStatus == 0 else {
            let details = String(data: errors.get(), encoding: .utf8) ?? ""
            let message: String
            if details.contains("Sign in") || details.contains("bot") {
                message = "YouTube pide verificación. Prueba otro enlace o actualiza yt-dlp."
            } else if details.contains("Requested format") {
                message = "No hay audio compatible disponible para esta pista. Prueba otra."
            } else if details.contains("Unsupported URL") {
                message = "yt-dlp no reconoce ese enlace. Prueba con un video o una canción."
            } else {
                message = "No se pudo obtener el audio. Revisa tu conexión y la versión de yt-dlp."
            }
            throw SoundzError.message(message)
        }
        return output
    }
}

private final class PipeData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func set(_ value: Data) { lock.lock(); data = value; lock.unlock() }
    func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
}
