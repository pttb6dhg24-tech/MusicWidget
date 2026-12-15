import AppKit
import SwiftUI

/// Barra de progreso en AppKit + Core Animation. El avance entre tics lo interpola el
/// servidor de ventanas (animación lineal), así se ve continuo sin gastar CPU en la app.
/// Además el arrastre sobre ella no mueve la ventana y funciona al primer clic.
struct ProgressBar: NSViewRepresentable {
    var fraction: Double
    var isEnabled = true
    var onScrub: (_ fraction: Double, _ commit: Bool) -> Void

    func makeNSView(context: Context) -> ProgressBarView {
        let view = ProgressBarView()
        view.onScrub = onScrub
        return view
    }

    func updateNSView(_ view: ProgressBarView, context: Context) {
        view.onScrub = onScrub
        view.isEnabled = isEnabled
        view.fraction = fraction
    }
}

final class ProgressBarView: NSView {
    var onScrub: ((Double, Bool) -> Void)?

    var fraction: Double = 0 {
        didSet {
            guard fraction != oldValue else { return }
            let delta = fraction - oldValue
            if isDragging {
                updateFill(duration: 0, linear: true)
            } else if delta > 0, delta < 0.05 {
                // Avance normal de reproducción: se desliza hasta el siguiente tic.
                updateFill(duration: PlayerModel.tickInterval, linear: true)
            } else {
                // Salto (cambio de canción, búsqueda, resincronización).
                updateFill(duration: 0.25, linear: false)
            }
        }
    }

    /// Desactivada no responde al ratón y se ve más apagada (contenido sin duración).
    var isEnabled = true {
        didSet {
            guard isEnabled != oldValue else { return }
            // Si se desactiva a mitad de un arrastre, el modelo tiene que saber que acabó.
            if !isEnabled, isDragging {
                isDragging = false
                onScrub?(fraction, true)
            }
            layer?.opacity = isEnabled ? 1 : 0.45
        }
    }

    private let track = CALayer()
    private let fill = CALayer()
    private var isDragging = false {
        didSet { if isDragging != oldValue { layoutTrack(animated: true) } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        track.backgroundColor = NSColor.white.withAlphaComponent(0.22).cgColor
        track.masksToBounds = true
        fill.backgroundColor = NSColor.white.withAlphaComponent(0.88).cgColor
        fill.anchorPoint = .zero
        track.addSublayer(fill)
        layer?.addSublayer(track)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        layoutTrack(animated: false)
    }

    private func layoutTrack(animated: Bool) {
        let h: CGFloat = isDragging ? 7 : 4
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.15 : 0)
        CATransaction.setDisableActions(!animated)
        track.frame = CGRect(x: 0, y: (bounds.height - h) / 2, width: bounds.width, height: h)
        track.cornerRadius = h / 2
        fill.position = .zero
        fill.bounds = CGRect(x: 0, y: 0, width: fillWidth, height: 8)
        fill.opacity = isDragging ? 1 : 0.9
        CATransaction.commit()
    }

    private var fillWidth: CGFloat {
        bounds.width * CGFloat(max(0, min(1, fraction)))
    }

    private func updateFill(duration: CFTimeInterval, linear: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(duration == 0)
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: linear ? .linear : .easeOut))
        fill.bounds.size.width = fillWidth
        CATransaction.commit()
    }

    // MARK: - Ratón

    private func value(for event: NSEvent) -> Double {
        guard bounds.width > 0 else { return 0 }
        let x = convert(event.locationInWindow, from: nil).x
        return Double(max(0, min(1, x / bounds.width)))
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isDragging = true
        onScrub?(value(for: event), false)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        onScrub?(value(for: event), false)
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        onScrub?(value(for: event), true)
        isDragging = false
    }
}
