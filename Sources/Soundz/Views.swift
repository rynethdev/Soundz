import SwiftUI

private enum Palette {
    static let background = Color(red: 0.075, green: 0.085, blue: 0.08)
    static let card = Color(red: 0.12, green: 0.135, blue: 0.125)
    static let accent = Color(red: 0.77, green: 0.91, blue: 0.54)
    static let text = Color(red: 0.94, green: 0.95, blue: 0.91)
    static let muted = Color(red: 0.57, green: 0.62, blue: 0.57)
    static let line = Color.white.opacity(0.075)
}

struct SoundzPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var ambient: AmbientEngine
    @ObservedObject var music: MusicPlayer
    @State private var showingHelp = false
    @State private var showingQueue = false
    @FocusState private var searchFocused: Bool

    init(model: AppModel) {
        self.model = model
        ambient = model.ambient
        music = model.music
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    ambientSection
                    Rectangle().fill(Palette.line).frame(height: 1)
                    musicSection
                }
                .padding(.horizontal, 22)
                .padding(.top, 4)
                .padding(.bottom, 18)
            }
            mixer
            footer
        }
        .frame(width: 370, height: 640)
        .background(Palette.background)
        .foregroundStyle(Palette.text)
        .font(.system(size: 12))
        .tint(Palette.accent)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "waveform").font(.system(size: 19, weight: .semibold)).foregroundStyle(Palette.accent)
            Text("soundz").font(.system(size: 24, weight: .semibold, design: .rounded)).tracking(-1.2)
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(ambient.isPlaying || music.isPlaying ? Palette.accent : Palette.muted).frame(width: 5, height: 5)
                Text(ambient.isPlaying || music.isPlaying ? "EN TU RITMO" : "A TU RITMO")
                    .font(.system(size: 8, weight: .semibold)).tracking(1.2)
            }.foregroundStyle(Palette.muted)
            Menu {
                Button("Pausar todo", action: model.pauseAll)
                Button("Acerca de Soundz") { showingHelp.toggle() }
                Divider()
                Button("Salir de Soundz") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15)).frame(width: 24, height: 26)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Opciones de Soundz")
        }.padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 18)
    }

    private var ambientSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("Tu ambiente", subtitle: "Un poco más de calma.")
                Spacer()
                Button(action: ambient.toggle) {
                    Image(systemName: ambient.isPlaying || ambient.isPreparing ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold)).frame(width: 34, height: 34)
                        .foregroundStyle(ambient.isPlaying ? Palette.background : Palette.accent)
                        .background(ambient.isPlaying ? Palette.accent : Palette.card, in: Circle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(ambient.isPlaying || ambient.isPreparing ? "Pausar ambiente" : "Reproducir ambiente")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(AmbientSound.allCases) { sound in
                    soundTile(sound)
                }
            }
            if let error = ambient.error { errorNote(error) }
        }
    }

    private func soundTile(_ sound: AmbientSound) -> some View {
        let selected = ambient.selected == sound
        let active = selected && (ambient.isPlaying || ambient.isPreparing)
        return Button {
            if active { ambient.stop() } else { ambient.select(sound) }
        } label: {
            VStack(spacing: 9) {
                Image(systemName: sound.symbol).font(.system(size: 23, weight: .light))
                Text(sound.title).font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(active ? Palette.accent : Palette.muted)
            .frame(maxWidth: .infinity).frame(height: 64)
            .background(active ? Palette.accent.opacity(0.085) : Palette.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? Palette.accent.opacity(0.45) : Color.clear, lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if active { Circle().fill(Palette.accent).frame(width: 4, height: 4).padding(9) }
            }
        }.buttonStyle(.plain)
            .accessibilityLabel("\(sound.title), \(active ? "activo" : "inactivo")")
            .help(active ? "Pausar \(sound.title.lowercased())" : "Escuchar \(sound.title.lowercased())")
    }

    private var musicSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("Tu música", subtitle: "Lo que te hace compañía.")
                Spacer()
                Text("STREAMING").font(.system(size: 8, weight: .medium)).tracking(1.2)
                    .foregroundStyle(Palette.muted).padding(.horizontal, 8).padding(.vertical, 5)
                    .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
            }
            searchField
            nowPlaying
            radioControls
            if showingQueue { queueList }
            if let error = music.error { errorNote(error) }
            if model.isSearching {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini)
                    Text("Buscando tu próximo sonido…").foregroundStyle(Palette.muted)
                    Spacer()
                    Button("Cancelar", action: model.clearSearch).buttonStyle(.plain).foregroundStyle(Palette.accent)
                }.font(.system(size: 10)).padding(.vertical, 3)
            } else if let error = model.searchError { errorNote(error) }
            else if model.hasSearched || !model.recent.isEmpty {
                trackList
            }
            if !model.hasYTDLP {
                errorNote("Para la música, instala yt-dlp y un motor JavaScript: brew install yt-dlp deno. Luego vuelve a abrir Soundz.")
            }
            if showingHelp {
                Text("Audio nativo. Sin navegador.\nLos ambientes usan las grabaciones originales de Sonidos de fondo de este Mac y funcionan sin internet. La música se reproduce con AVPlayer; yt-dlp solo se abre para buscar o resolver una pista.\n\nCerrar este panel mantiene el audio. Soundz abre en pausa y recuerda tus volúmenes.")
                    .font(.system(size: 10)).foregroundStyle(Palette.muted).lineSpacing(4)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Palette.muted)
            TextField("Buscar música o pegar enlace", text: $model.query)
                .textFieldStyle(.plain).font(.system(size: 11))
                .focused($searchFocused).onSubmit(model.search)
                .accessibilityLabel("Buscar música o pegar enlace")
            if !model.query.isEmpty {
                Button(action: model.clearSearch) { Image(systemName: "xmark").font(.system(size: 9)) }
                    .buttonStyle(.plain).foregroundStyle(Palette.muted).accessibilityLabel("Limpiar búsqueda")
                Button(action: model.search) {
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                }.buttonStyle(.plain).accessibilityLabel("Buscar")
            }
        }.padding(.horizontal, 12).frame(height: 37)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
    }

    private var nowPlaying: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Artwork(track: music.pending ?? music.current, size: 49)
                VStack(alignment: .leading, spacing: 5) {
                    Text(music.pending?.title ?? music.current?.title ?? "Dale play a tu espacio")
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(music.isLoading ? "Conectando…" : music.current?.artist ?? "Busca una canción para empezar")
                        .font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if music.current != nil {
                VStack(spacing: 3) {
                    Slider(value: Binding(get: { min(music.elapsed, max(music.duration, 1)) },
                                          set: { music.seek(to: $0) }), in: 0...max(music.duration, 1))
                        .controlSize(.mini).disabled(music.duration <= 0)
                        .accessibilityLabel("Posición de reproducción")
                    HStack {
                        Text(clockText(music.elapsed))
                        Spacer()
                        Text(music.duration > 0 ? clockText(music.duration) : "EN VIVO")
                    }.font(.system(size: 9, design: .monospaced)).foregroundStyle(Palette.muted)
                }
            }
            HStack(spacing: 26) {
                Button(action: music.previous) { Image(systemName: "backward.end.fill") }
                    .disabled(!music.canGoBack && music.elapsed <= 3).accessibilityLabel("Pista anterior")
                Button(action: music.toggle) {
                    ZStack {
                        Circle().fill(music.current != nil || music.isLoading ? Palette.accent : Palette.line)
                        Image(systemName: music.isPlaying || music.isLoading ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(music.current != nil || music.isLoading ? Palette.background : Palette.muted)
                    }.frame(width: 39, height: 39)
                }.disabled(music.current == nil && !music.isLoading)
                    .accessibilityLabel(music.isPlaying || music.isLoading ? "Pausar música" : "Reproducir música")
                Button(action: music.next) { Image(systemName: "forward.end.fill") }
                    .disabled(!music.canGoForward).accessibilityLabel("Pista siguiente")
            }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Palette.muted)
        }.padding(12).background(Palette.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 13))
    }

    private var trackList: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.hasSearched ? "RESULTADOS" : "ESCUCHADO RECIENTEMENTE")
                    .font(.system(size: 8, weight: .semibold)).tracking(1.2).foregroundStyle(Palette.muted)
                Spacer()
                Button("Reproducir todo", action: model.playAll)
                    .font(.system(size: 9)).foregroundStyle(Palette.accent).buttonStyle(.plain)
            }
            ForEach(model.hasSearched ? model.results : model.recent) { track in
                HStack(spacing: 6) {
                    Button { model.play(track); searchFocused = false } label: {
                        trackRow(track)
                    }.buttonStyle(.plain).accessibilityLabel("Reproducir \(track.title)")
                    if track.youtubeID != nil {
                        Button { music.startRadio(from: track); showingQueue = true; searchFocused = false } label: {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 12)).foregroundStyle(Palette.muted).frame(width: 26, height: 28)
                        }.buttonStyle(.plain).help("Crear radio desde esta canción")
                            .accessibilityLabel("Crear radio desde \(track.title)")
                    }
                }
            }
        }
    }

    private var radioControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Button { music.toggleRadio() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                        Text(music.isRadioEnabled ? "Radio activa" : "Radio")
                        if music.isRadioEnabled { Image(systemName: "infinity").font(.system(size: 9)) }
                    }.font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .foregroundStyle(music.isRadioEnabled ? Palette.accent : Palette.muted)
                        .background(music.isRadioEnabled ? Palette.accent.opacity(0.10) : Palette.card, in: Capsule())
                }.buttonStyle(.plain)
                    .disabled(!music.isRadioEnabled && (music.pending ?? music.current)?.youtubeID == nil)
                    .accessibilityLabel(music.isRadioEnabled ? "Desactivar radio" : "Activar radio de la canción actual")
                    .help("Continuar con canciones relacionadas a la que escuchas")
                Spacer()
                Button { showingQueue.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "list.bullet")
                        Text("Cola · \(music.upcoming.count)")
                        Image(systemName: showingQueue ? "chevron.up" : "chevron.down").font(.system(size: 8))
                    }.font(.system(size: 10)).foregroundStyle(Palette.muted)
                }.buttonStyle(.plain).accessibilityLabel(showingQueue ? "Ocultar cola" : "Ver cola de reproducción")
            }
            if music.isFetchingRadio {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini)
                    Text("Buscando canciones relacionadas…").font(.system(size: 10)).foregroundStyle(Palette.muted)
                }
            }
            if let message = music.radioError {
                errorNote(message)
                Button("Reintentar radio", action: music.retryRadio)
                    .font(.system(size: 10)).foregroundStyle(Palette.accent).buttonStyle(.plain)
            }
        }
    }

    private var queueList: some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            Text(music.isRadioEnabled ? "A CONTINUACIÓN · RADIO" : "A CONTINUACIÓN")
                .font(.system(size: 8, weight: .semibold)).tracking(1.1).foregroundStyle(Palette.muted)
            if music.upcoming.isEmpty && !music.isFetchingRadio {
                Text("La cola está vacía.").font(.system(size: 10)).foregroundStyle(Palette.muted).padding(.vertical, 5)
            }
            ForEach(music.upcoming) { track in
                Button { music.play(track); searchFocused = false } label: { trackRow(track) }
                    .buttonStyle(.plain).accessibilityLabel("Reproducir de la cola: \(track.title)")
            }
        }.padding(11).background(Palette.card.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private func trackRow(_ track: Track) -> some View {
        HStack(spacing: 9) {
            Artwork(track: track, size: 31)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title).font(.system(size: 10, weight: .medium)).lineLimit(1)
                Text(track.artist).font(.system(size: 9)).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer(minLength: 3)
            Image(systemName: music.current?.identity == track.identity && music.isPlaying ? "waveform" : "play.fill")
                .font(.system(size: 9)).foregroundStyle(Palette.accent)
        }.padding(.vertical, 4).contentShape(Rectangle())
    }

    private var mixer: some View {
        VStack(spacing: 10) {
            VolumeControl(title: "Ambiente", volume: $ambient.volume, symbol: "leaf")
            VolumeControl(title: "Música", volume: $music.volume, symbol: "music.note")
        }.padding(.horizontal, 22).padding(.vertical, 13)
            .background(Palette.background)
            .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private var footer: some View {
        HStack {
            Image(systemName: "circle.inset.filled").font(.system(size: 7)).foregroundStyle(Palette.accent.opacity(0.7))
            Text("Menos ruido. Más espacio.").font(.system(size: 9)).foregroundStyle(Palette.muted)
            Spacer()
            Button("Pausar todo", action: model.pauseAll)
                .font(.system(size: 9, weight: .medium)).foregroundStyle(Palette.muted).buttonStyle(.plain)
        }.padding(.horizontal, 22).frame(height: 39)
            .background(Palette.card.opacity(0.5)).overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 15, weight: .semibold)).tracking(-0.3)
            Text(subtitle).font(.system(size: 10)).foregroundStyle(Palette.muted)
        }
    }

    private func errorNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "info.circle").padding(.top, 1)
            Text(text).fixedSize(horizontal: false, vertical: true).lineSpacing(3)
        }.font(.system(size: 10)).foregroundStyle(Color(red: 0.9, green: 0.72, blue: 0.5))
    }
}

private struct VolumeControl: View {
    let title: String
    @Binding var volume: Double
    let symbol: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 11)).frame(width: 13)
            Text(title).font(.system(size: 9)).frame(width: 43, alignment: .leading)
            Slider(value: $volume, in: 0...1).controlSize(.mini).accessibilityLabel("Volumen de \(title.lowercased())")
            Text("\(Int((volume * 100).rounded()))%")
                .font(.system(size: 9, design: .monospaced)).frame(width: 30, alignment: .trailing)
        }.foregroundStyle(Palette.muted)
    }
}

private struct Artwork: View {
    let track: Track?
    let size: CGFloat
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.25, green: 0.32, blue: 0.23), Palette.card],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note").font(.system(size: size * 0.35, weight: .light))
                .foregroundStyle(Palette.accent.opacity(0.7))
            if let url = track?.thumbnail {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color.clear }
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.18))
            .accessibilityHidden(true)
    }
}
