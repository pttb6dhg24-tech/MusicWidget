import SwiftUI

struct PlayerView: View {
    @ObservedObject var model: PlayerModel

    /// Mismo tamaño que un widget mediano de macOS (dos pequeños de 170 + separación de 24).
    static let size = CGSize(width: 364, height: 170)

    var body: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: 0)
            progress
            Spacer(minLength: 0)
            controls
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .saturation(model.isDimmed ? 0 : 1)
        .opacity(model.isDimmed ? 0.6 : 1)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    // MARK: - Fila superior

    private var header: some View {
        HStack(spacing: 12) {
            artwork
            VStack(alignment: .leading, spacing: 2) {
                FadingText(text: model.hasTrack ? model.title : "Sin reproducción")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .id(model.title)
                    .transition(.opacity)
                FadingText(text: subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.6))
                    .id(subtitle)
                    .transition(.opacity)
            }
            sourceBadge
        }
    }

    /// Arriba a la derecha: la onda con Música, o el icono de la app que está sonando.
    @ViewBuilder private var sourceBadge: some View {
        if model.isExternal, let icon = model.sourceIcon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
                .opacity(model.isPlaying ? 1 : 0.6)
                .help(model.sourceName)
                .transition(.opacity)
        } else {
            Image(systemName: "waveform")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white.opacity(model.isPlaying ? 0.75 : 0.4))
                .transition(.opacity)
        }
    }

    private var subtitle: String {
        guard model.hasTrack else { return "Apple Music" }
        return [model.artist, model.album].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    private var artwork: some View {
        ZStack {
            if let image = model.artwork {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 52, height: 52)
                    .id(model.artworkID)
                    .transition(.opacity)
            } else if model.isExternal, let icon = model.sourceIcon {
                // Las demás apps no entregan miniatura por esta vía: se muestra su icono.
                ZStack {
                    Color.white.opacity(0.12)
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 40, height: 40)
                }
                .transition(.opacity)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .transition(.opacity)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Fila central

    private var progress: some View {
        VStack(spacing: 2) {
            ProgressBar(
                fraction: model.duration > 0 ? model.position / model.duration : 0,
                isEnabled: model.canSeek,
                onScrub: { model.scrub(to: $0, commit: $1) }
            )
            .frame(height: 14)
            .help(model.canSeek || !model.hasTrack ? "" : "Este contenido no permite moverse por la reproducción")

            HStack {
                Text(Self.format(model.position))
                Spacer()
                // Sin duración conocida (un directo, por ejemplo) no hay tiempo restante.
                Text(model.canSeek || !model.hasTrack
                     ? "-" + Self.format(max(0, model.duration - model.position))
                     : "--:--")
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(seconds.isFinite ? max(0, seconds) : 0)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    // MARK: - Fila inferior

    private var unavailableHelp: String {
        model.sourceName.isEmpty ? "No disponible con esta app" : "No disponible con \(model.sourceName)"
    }

    private var controls: some View {
        HStack(spacing: 0) {
            ControlButton(symbol: "shuffle", size: 14, active: model.shuffle,
                          unavailable: !model.canShuffleAndRepeat,
                          help: model.canShuffleAndRepeat ? "Aleatorio" : unavailableHelp) {
                model.toggleShuffle()
            }
            Spacer()
            HStack(spacing: 30) {
                ControlButton(symbol: "backward.fill", size: 19, help: "Anterior") { model.previous() }
                ControlButton(symbol: model.isPlaying ? "pause.fill" : "play.fill", size: 28, help: "Reproducir/Pausa") {
                    model.playPause()
                }
                .frame(width: 30)
                ControlButton(symbol: "forward.fill", size: 19, help: "Siguiente") { model.next() }
            }
            Spacer()
            ControlButton(
                symbol: model.repeatMode == .one ? "repeat.1" : "repeat",
                size: 14, active: model.repeatMode != .off,
                unavailable: !model.canShuffleAndRepeat,
                help: model.canShuffleAndRepeat ? "Repetir" : unavailableHelp
            ) {
                model.cycleRepeat()
            }
        }
        .frame(height: 34)
    }
}

// MARK: - Componentes

private struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    /// nil = botón de transporte (siempre blanco); true/false = conmutador (resaltado/atenuado).
    var active: Bool? = nil
    /// La app que suena no admite esta función: el botón se apaga, lleva una cruz y no responde.
    var unavailable = false
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolReplaceTransition()
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(unavailable ? Color.white.opacity(0.28) : color)
                .frame(minWidth: 26, minHeight: 30)
                .overlay(alignment: .bottomTrailing) {
                    if unavailable {
                        Image(systemName: "xmark")
                            .font(.system(size: 7, weight: .heavy))
                            .foregroundStyle(.white.opacity(0.75))
                            .offset(x: 1, y: -5)
                            .transition(.opacity)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .focusable(false)
        .disabled(unavailable)
        .help(help)
    }

    private var color: Color {
        switch active {
        case .none: return .white
        case .some(true): return Color(red: 1.0, green: 0.27, blue: 0.35) // rojo Apple Music
        case .some(false): return .white.opacity(0.55)
        }
    }
}

private extension View {
    /// Transición nativa entre símbolos (play ↔ pausa, repetir ↔ repetir una) en macOS 14+.
    @ViewBuilder func symbolReplaceTransition() -> some View {
        if #available(macOS 14.0, *) {
            contentTransition(.symbolEffect(.replace))
        } else {
            self
        }
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Una línea que, si no cabe, se desvanece por la derecha en vez de cortarse con "…".
private struct FadingText: View {
    let text: String

    var body: some View {
        Text(text)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .mask(
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 22)
                }
            )
    }
}
