import AppKit
import AVFoundation

@MainActor
func verifyPlayback(_ audio: ResolvedAudio) async throws {
    let asset = audio.makeAsset()
    guard try await asset.load(.isPlayable) else {
        _ = try await asset.loadTracks(withMediaType: .audio)
        throw SoundzError.message("AVFoundation no puede reproducir este stream.")
    }
    let item = AVPlayerItem(asset: asset)
    let player = AVPlayer(playerItem: item)
    player.volume = 0
    player.play()
    defer { player.pause() }
    for _ in 0..<100 {
        try await Task.sleep(nanoseconds: 100_000_000)
        if item.status == .failed { throw item.error ?? SoundzError.message("AVPlayer rechazó el stream.") }
        if player.currentTime().seconds > 0.2 { return }
    }
    throw SoundzError.message("AVPlayer no pudo iniciar la reproducción en 10 segundos.")
}

if CommandLine.arguments.contains("--diagnostics") {
    print("Soundz · macOS nativo · AppKit + SwiftUI + AVFoundation")
    print("yt-dlp: \(YTDLP.extractorURL?.path ?? "no instalado")")
    print("Python: \(YTDLP.executable(named: "python3")?.path ?? "no instalado")")
    for sound in AmbientSound.allCases {
        print("\(sound.title): \(AmbientLibrary.url(for: sound)?.path ?? "no importado")")
    }
    print("JavaScript: \(YTDLP.executable(named: "deno")?.path ?? YTDLP.executable(named: "node")?.path ?? YTDLP.executable(named: "bun")?.path ?? "no instalado")")
    exit(0)
}

if let index = CommandLine.arguments.firstIndex(of: "--probe-radio"), CommandLine.arguments.count > index + 1 {
    let input = CommandLine.arguments[index + 1]
    Task { @MainActor in
        do {
            let source = YTDLP()
            let seed = try await source.search(input)[0]
            var queue = PlaybackQueue()
            queue.reset([seed], startingAt: seed)
            let first = try await source.radio(seed)
            let count = queue.appendRecommendations(first)
            guard count > 0, let next = queue.next else { throw SoundzError.message("La radio no devolvió pistas nuevas.") }
            print("Radio desde: \(seed.title)")
            for track in queue.upcoming.prefix(4) { print("  → \(track.title)") }
            while let next = queue.next { queue.select(next) }
            let extensionSeed = queue.current!
            var added = queue.appendRecommendations(try await source.radio(extensionSeed))
            if added == 0 { added = queue.appendRecommendations(try await source.radio(extensionSeed, count: 60)) }
            guard added > 0 else { throw SoundzError.message("No se pudo renovar la radio desde la última canción.") }
            let audio = try await source.resolve(next)
            try await verifyPlayback(audio)
            print("OK: \(count) canciones iniciales + \(added) nuevas; reproducción nativa verificada.")
            exit(0)
        } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
    }
    RunLoop.main.run()
}

if let index = CommandLine.arguments.firstIndex(of: "--probe"), CommandLine.arguments.count > index + 1 {
    let input = CommandLine.arguments[index + 1]
    Task { @MainActor in
        do {
            let tracks = try await YTDLP().search(input)
            let audio = try await YTDLP().resolve(tracks[0])
            print("Formato: \(audio.formatID ?? "desconocido") · \(audio.mimeType ?? "automático")")
            let nativeDuration = try await audio.makeAsset().load(.duration).seconds
            print("Duración de la canción: \(clockText(audio.track.duration ?? 0)) · Duración nativa: \(clockText(nativeDuration))")
            try await verifyPlayback(audio)
            print("OK: \(audio.track.title) — stream compatible con AVFoundation")
            exit(0)
        } catch {
            let nsError = error as NSError
            fputs("\(nsError.domain) (\(nsError.code)): \(error.localizedDescription)\n", stderr)
            var underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            while let value = underlying {
                fputs("  \(value.domain) (\(value.code))\n", stderr)
                underlying = value.userInfo[NSUnderlyingErrorKey] as? NSError
            }
            exit(1)
        }
    }
    RunLoop.main.run()
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
}
