import AppKit
import QuartzCore
import SwiftUI

/// Las barras de «está sonando», del color de la carátula. Mientras suena suben y bajan; en
/// pausa se quedan como puntos. Cada barra es una capa con una animación de Core Animation,
/// que ejecuta el servidor de ventanas: la app no hace ningún trabajo por fotograma. Solo se
/// animan si el widget está a la vista y no está activado «Reducir movimiento».
struct EqualizerBars: NSViewRepresentable {
    var isPlaying: Bool
    var color: NSColor

    func makeNSView(context: Context) -> EqualizerView { EqualizerView() }

    func updateNSView(_ view: EqualizerView, context: Context) {
        view.configure(playing: isPlaying, color: color)
    }
}

/// Alturas de cada barra, en fracción de la altura total.
private enum EqualizerShape {
    static let barWidth: CGFloat = 2
    static let gap: CGFloat = 1.6
    /// Quietas (tapado o «Reducir movimiento»): una silueta de onda reconocible.
    static let still: [CGFloat] = [0.35, 0.7, 1.0, 0.55, 0.8, 0.4]
    /// Recorrido de cada barra. Duraciones distintas y sin múltiplos comunes sencillos: nunca
    /// se sincronizan y el movimiento no parece un bucle.
    static let keyframes: [[CGFloat]] = [
        [0.35, 0.7, 0.3, 0.6, 0.25, 0.5, 0.35],
        [0.7, 0.4, 1.0, 0.55, 0.9, 0.35, 0.7],
        [1.0, 0.5, 0.85, 0.45, 1.0, 0.6, 1.0],
        [0.55, 0.9, 0.35, 0.8, 0.45, 0.95, 0.55],
        [0.8, 0.35, 0.65, 1.0, 0.4, 0.7, 0.8],
        [0.4, 0.65, 0.25, 0.55, 0.7, 0.3, 0.4],
    ]
    static let durations: [CFTimeInterval] = [1.31, 1.07, 1.53, 1.19, 1.43, 1.23]
    static var count: Int { still.count }
    static var width: CGFloat { CGFloat(count) * barWidth + CGFloat(count - 1) * gap }
}

final class EqualizerView: NSView {
    private var bars: [CALayer] = []
    private var playing = false
    private var color = NSColor.white
    private var configured = false
    /// Cada observador con su centro de avisos: se quitan del mismo en el que se pusieron.
    private var windowObserver: NSObjectProtocol?
    private var workspaceObserver: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in 0..<EqualizerShape.count {
            let bar = CALayer()
            bar.cornerRadius = EqualizerShape.barWidth / 2
            layer?.addSublayer(bar)
            bars.append(bar)
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.restart() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    deinit {
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
    }

    override var mouseDownCanMoveWindow: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: EqualizerShape.width, height: 18) }

    func configure(playing: Bool, color: NSColor) {
        let changed = !configured || playing != self.playing || color != self.color
        configured = true
        self.playing = playing
        self.color = color
        if changed { apply(animatedChange: true) }
    }

    override func layout() {
        super.layout()
        let originX = (bounds.width - EqualizerShape.width) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.position = CGPoint(
                x: originX + CGFloat(index) * (EqualizerShape.barWidth + EqualizerShape.gap) + EqualizerShape.barWidth / 2,
                y: bounds.midY
            )
        }
        CATransaction.commit()
        apply(animatedChange: false)
    }

    // Si el widget queda tapado por completo no tiene sentido seguir animando.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        windowObserver = nil
        guard let window else { return }
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in self?.apply(animatedChange: false) }
        apply(animatedChange: false)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        bars.forEach { $0.contentsScale = scale }
    }

    /// Vuelve a poner las animaciones desde cero (al cambiar «Reducir movimiento»).
    private func restart() {
        bars.forEach { $0.removeAnimation(forKey: "wave") }
        apply(animatedChange: false)
    }

    private func apply(animatedChange: Bool) {
        guard bounds.height > 0 else { return }
        let height = bounds.height
        let width = EqualizerShape.barWidth
        let visible = window?.occlusionState.contains(.visible) ?? false
        let animate = playing && visible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        CATransaction.begin()
        CATransaction.setAnimationDuration(animatedChange ? 0.25 : 0)
        CATransaction.setDisableActions(!animatedChange)
        for (index, bar) in bars.enumerated() {
            bar.backgroundColor = color.withAlphaComponent(playing ? 0.95 : 0.5).cgColor
            if animate {
                // Ya en marcha: no se toca (solo el color, arriba).
                guard bar.animation(forKey: "wave") == nil else { continue }
                let values = EqualizerShape.keyframes[index].map { max(width, $0 * height) }
                // Al reanudar, la barra sube desde donde estaba hasta el primer fotograma de la
                // onda y entonces arranca, sin saltos.
                var begin: CFTimeInterval = 0
                if animatedChange {
                    let current = bar.presentation()?.bounds.height ?? bar.bounds.height
                    CATransaction.setDisableActions(true)
                    bar.bounds = CGRect(x: 0, y: 0, width: width, height: current)
                    CATransaction.setDisableActions(false)
                    begin = bar.convertTime(CACurrentMediaTime(), from: nil) + 0.25
                }
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: values[0])
                let wave = CAKeyframeAnimation(keyPath: "bounds.size.height")
                wave.values = values
                wave.keyTimes = (0..<values.count).map { NSNumber(value: Double($0) / Double(values.count - 1)) }
                wave.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: values.count - 1)
                wave.duration = EqualizerShape.durations[index]
                wave.repeatCount = .infinity
                wave.isRemovedOnCompletion = false
                if begin > 0 { wave.beginTime = begin }
                // Barras de pocos píxeles: 30 fotogramas bastan y la pantalla puede bajar de 120 Hz.
                wave.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
                bar.add(wave, forKey: "wave")
            } else {
                // Quieta: desde donde estaba en pantalla hasta su sitio, con una transición corta.
                let current = bar.presentation()?.bounds.height ?? bar.bounds.height
                bar.removeAnimation(forKey: "wave")
                let target = playing ? height * EqualizerShape.still[index] : width
                if animatedChange {
                    CATransaction.setDisableActions(true)
                    bar.bounds = CGRect(x: 0, y: 0, width: width, height: current)
                    CATransaction.setDisableActions(false)
                }
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: target)
            }
        }
        CATransaction.commit()
    }
}

// MARK: - Color de la carátula

/// Color de las barras sacado de la carátula: el tono dominante, con brillo suficiente para
/// leerse sobre el fondo oscuro. Carátulas grises o sin carátula: blanco.
enum ArtworkTint {
    static let fallback = NSColor(white: 1, alpha: 0.85)

    /// Guarda la imagen, no solo su dirección: otra carátula nueva podría ocupar la misma
    /// dirección de memoria y heredar el color de la anterior.
    private static var cache: (image: NSImage, color: NSColor)?

    static func color(for image: NSImage?) -> NSColor {
        guard let image else { return fallback }
        if let cache, cache.image === image { return cache.color }
        let color = compute(image) ?? fallback
        cache = (image, color)
        return color
    }

    private static func compute(_ image: NSImage) -> NSColor? {
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                    bytesPerRow: side * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            var rect = CGRect(x: 0, y: 0, width: side, height: side)
            guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: rect)
            return true
        }
        guard drawn else { return nil }

        // Media ponderada por saturación: un fondo gris grande no apaga el color principal.
        var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.5 else { continue }
            let r = Double(pixels[index]) / 255 / alpha
            let g = Double(pixels[index + 1]) / 255 / alpha
            let b = Double(pixels[index + 2]) / 255 / alpha
            let maxC = max(r, g, b), minC = min(r, g, b)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
            let w = 0.05 + saturation * saturation * maxC
            red += r * w; green += g * w; blue += b * w; weight += w
        }
        guard weight > 0 else { return nil }
        let average = NSColor(srgbRed: red / weight, green: green / weight, blue: blue / weight, alpha: 1)

        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        guard saturation > 0.18 else { return nil }
        return NSColor(hue: hue, saturation: min(max(saturation, 0.45), 0.8), brightness: max(brightness, 0.9), alpha: 1)
    }
}
