import AVFoundation
import Combine

enum AmbientLibrary {
    static func url(for sound: AmbientSound) -> URL? {
        if let bundled = Bundle.main.url(forResource: sound.rawValue, withExtension: "m4a", subdirectory: "Ambience") {
            return bundled
        }
        let imported = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".local-audio/\(sound.rawValue).m4a")
        if FileManager.default.fileExists(atPath: imported.path) { return imported }
        // Installed macOS clips can also be read directly, without private APIs.
        let assets = URL(fileURLWithPath: "/System/Library/AssetsV2/com_apple_MobileAsset_ComfortSoundsAssets")
        let packages = (try? FileManager.default.contentsOfDirectory(at: assets, includingPropertiesForKeys: nil)) ?? []
        for package in packages where package.pathExtension == "asset" {
            let data = package.appendingPathComponent("AssetData")
            let clips = (try? FileManager.default.contentsOfDirectory(at: data, includingPropertiesForKeys: nil)) ?? []
            if let clip = clips.filter({ $0.pathExtension == "m4a" && $0.lastPathComponent.hasPrefix(sound.appleName) })
                .sorted(by: { $0.lastPathComponent.count < $1.lastPathComponent.count }).first { return clip }
        }
        return nil
    }
}

@MainActor
final class AmbientEngine: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var isPlaying = false
    @Published private(set) var isPreparing = false
    @Published var error: String?
    @Published var selected: AmbientSound {
        didSet { UserDefaults.standard.set(selected.rawValue, forKey: "ambient.sound") }
    }
    @Published var volume: Double {
        didSet {
            player?.volume = Float(volume)
            UserDefaults.standard.set(volume, forKey: "ambient.volume")
        }
    }
    private var player: AVAudioPlayer?
    private var loaded: AmbientSound?
    private var generation = UUID()

    override init() {
        selected = AmbientSound(rawValue: UserDefaults.standard.string(forKey: "ambient.sound") ?? "rain") ?? .rain
        volume = UserDefaults.standard.object(forKey: "ambient.volume") as? Double ?? 0.35
        super.init()
    }

    func select(_ sound: AmbientSound) {
        selected = sound
        play()
    }

    func toggle() {
        if isPlaying || isPreparing { stop() } else { play() }
    }

    func play() {
        error = nil
        if loaded == selected, let player {
            player.volume = Float(volume)
            isPlaying = player.play()
            if !isPlaying { error = "No se pudo abrir la salida de audio. Vuelve a intentarlo." }
            return
        }
        let token = UUID()
        generation = token
        let sound = selected
        player?.stop()
        player = nil
        isPlaying = false
        isPreparing = true
        Task {
            do {
                let next = try await Task.detached(priority: .userInitiated) {
                    guard let url = AmbientLibrary.url(for: sound) else {
                        throw SoundzError.message("El audio original de \(sound.title.lowercased()) aún no está importado en Soundz.")
                    }
                    let audio = try AVAudioPlayer(contentsOf: url)
                    audio.numberOfLoops = -1
                    guard audio.prepareToPlay() else { throw SoundzError.message("No se pudo preparar el audio original.") }
                    return audio
                }.value
                guard generation == token else { return }
                next.delegate = self
                next.volume = Float(volume)
                player = next
                loaded = sound
                isPlaying = next.play()
                isPreparing = false
                if !isPlaying { error = "No se pudo abrir la salida de audio. Vuelve a intentarlo." }
            } catch {
                guard generation == token else { return }
                isPreparing = false
                self.error = error.localizedDescription
            }
        }
    }

    func stop() {
        generation = UUID()
        player?.pause()
        isPlaying = false
        isPreparing = false
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in
            guard self.player === player else { return }
            self.isPlaying = false
            self.error = "Se interrumpió el ambiente. Vuelve a seleccionarlo."
            self.loaded = nil
            self.player = nil
        }
    }
}
