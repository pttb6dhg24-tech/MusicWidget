import AppKit

/// Imán de posición al soltar el widget: se alinea con los widgets de escritorio de macOS
/// (ventanas del Centro de notificaciones) y con los márgenes de la pantalla, igual que
/// hacen los widgets nativos entre sí.
enum WidgetGrid {
    /// Separación entre widgets nativos (un mediano = dos pequeños + 24).
    static let gap: CGFloat = 24
    /// Cada ventana de widget nativo lleva este margen transparente alrededor (sombra).
    static let nativePadding: CGFloat = 57
    /// Distancia máxima a la que "tira" el imán.
    static let threshold: CGFloat = 28

    static func snappedOrigin(for frame: NSRect, on screen: NSScreen?) -> NSPoint {
        var xs: [CGFloat] = []
        var ys: [CGFloat] = []

        for n in nativeWidgetFrames() {
            // Solo cuentan los vecinos cercanos en el otro eje.
            let nearV = frame.maxY > n.minY - 2 * gap && frame.minY < n.maxY + 2 * gap
            let nearH = frame.maxX > n.minX - 2 * gap && frame.minX < n.maxX + 2 * gap
            if nearV || nearH {
                xs += [n.minX, n.maxX - frame.width, n.maxX + gap, n.minX - gap - frame.width]
                ys += [n.minY, n.maxY - frame.height, n.maxY + gap, n.minY - gap - frame.height]
            }
        }
        if let v = screen?.visibleFrame {
            xs += [v.minX + gap, v.maxX - gap - frame.width]
            ys += [v.minY + gap, v.maxY - gap - frame.height]
        }

        return NSPoint(x: nearest(frame.minX, in: xs), y: nearest(frame.minY, in: ys))
    }

    private static func nearest(_ value: CGFloat, in candidates: [CGFloat]) -> CGFloat {
        guard let best = candidates.min(by: { abs($0 - value) < abs($1 - value) }),
              abs(best - value) <= threshold else { return value }
        return best.rounded()
    }

    /// Marcos (en coordenadas Cocoa) de los widgets nativos visibles en el escritorio.
    /// Solo usa posición y proceso de cada ventana: no requiere permiso de grabación de pantalla.
    private static func nativeWidgetFrames() -> [NSRect] {
        let pids = Set(NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
            .map { $0.processIdentifier })
        guard !pids.isEmpty,
              let primaryHeight = NSScreen.screens.first?.frame.height,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return [] }

        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let layer = info[kCGWindowLayer as String] as? Int, layer < 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: dict)
            else { return nil }
            let r = cg.insetBy(dx: nativePadding, dy: nativePadding)
            guard r.width > 50, r.height > 50 else { return nil }
            // CoreGraphics mide desde arriba; Cocoa, desde abajo.
            return NSRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
        }
    }
}
