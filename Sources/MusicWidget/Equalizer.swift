import AppKit
import SwiftUI

/// Las barritas de «está sonando». Cada barra es una capa con una animación de Core
/// Animation, que ejecuta el servidor de ventanas: la app no hace ningún trabajo por
/// fotograma. Solo se animan mientras suena algo y el widget está a la vista.
struct EqualizerBars: NSViewRepresentable {
    var isPlaying: Bool

    func makeNSView(context: Context) -> EqualizerView {
        let view = EqualizerView()
        view.isPlaying = isPlaying
        return view
    }

    func updateNSView(_ view: EqualizerView, context: Context) {
        view.isPlaying = isPlaying
    }
}

final class EqualizerView: NSView {
    var isPlaying = false {
        didSet { if isPlaying != oldValue { refresh() } }
    }

    /// Altura en reposo, límites del vaivén y duración de un ciclo, por barra.
    /// Duraciones distintas y sin múltiplos comunes para que el dibujo no se repita a la vista.
    private static let specs: [(rest: CGFloat, low: CGFloat, high: CGFloat, period: CFTimeInterval)] = [
        (0.35, 0.25, 0.70, 0.47),
        (0.70, 0.35, 1.00, 0.61),
        (1.00, 0.45, 1.00, 0.53),
        (0.55, 0.30, 0.90, 0.67),
        (0.80, 0.25, 0.95, 0.43),
        (0.40, 0.20, 0.65, 0.59),
    ]
    private static let barWidth: CGFloat = 2
    private static let gap: CGFloat = 1.6
    private static let key = "bounce"

    private let bars: [CALayer] = specs.map { _ in CALayer() }
    private var isAnimating = false
    private var observers: [NSObjectProtocol] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for (bar, spec) in zip(bars, Self.specs) {
            bar.backgroundColor = NSColor.white.cgColor
            bar.cornerRadius = Self.barWidth / 2
            bar.transform = CATransform3DMakeScale(1, spec.rest, 1)
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    override var mouseDownCanMoveWindow: Bool { true }
    override var intrinsicContentSize: NSSize {
        let count = CGFloat(bars.count)
        return NSSize(width: count * Self.barWidth + (count - 1) * Self.gap, height: 18)
    }

    override func layout() {
        super.layout()
        let count = CGFloat(bars.count)
        let total = count * Self.barWidth + (count - 1) * Self.gap
        var x = (bounds.width - total) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in bars {
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: bounds.height)
            bar.position = CGPoint(x: x + Self.barWidth / 2, y: bounds.midY)
            x += Self.barWidth + Self.gap
        }
        CATransaction.commit()
    }

    // Si el widget queda tapado por completo no tiene sentido seguir animando.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        guard let window else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in self?.refresh() })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() })
        refresh()
    }

    private func refresh() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let shouldAnimate = isPlaying && visible && !reduceMotion
        guard shouldAnimate != isAnimating else { return }
        isAnimating = shouldAnimate
        shouldAnimate ? start() : stop()
    }

    private func start() {
        for (index, (bar, spec)) in zip(bars, Self.specs).enumerated() {
            let bounce = CABasicAnimation(keyPath: "transform.scale.y")
            bounce.fromValue = spec.low
            bounce.toValue = spec.high
            bounce.duration = spec.period
            bounce.autoreverses = true
            bounce.repeatCount = .infinity
            bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bounce.timeOffset = spec.period * Double(index) * 0.37 // desfase entre barras
            bar.add(bounce, forKey: Self.key)
        }
    }

    /// Al parar, cada barra baja suavemente desde donde esté hasta su altura de reposo.
    private func stop() {
        for (bar, spec) in zip(bars, Self.specs) {
            let current = (bar.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat) ?? spec.rest
            bar.removeAnimation(forKey: Self.key)
            let settle = CABasicAnimation(keyPath: "transform.scale.y")
            settle.fromValue = current
            settle.toValue = spec.rest
            settle.duration = 0.25
            settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bar.add(settle, forKey: "settle")
        }
    }
}
