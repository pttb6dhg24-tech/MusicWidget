import AppKit

/// Convivencia con los widgets de escritorio de macOS. Esos widgets los dibuja el Centro de
/// notificaciones en ventanas propias, una capa por encima de la del nuestro, y macOS solo los
/// reparte entre ellos: no sabe que este existe. Por eso aquí se hacen dos cosas:
///
/// - Imán al soltarlo: se alinea con ellos y con los márgenes de la pantalla.
/// - Apartarse: si un widget del sistema queda encima, se busca el hueco libre más cercano.
///
/// Solo se usa la posición y el proceso de cada ventana: no hace falta permiso de grabación.
enum WidgetGrid {
    /// Medidas de los widgets del sistema, tomadas de una captura de pantalla: ventanas de 180
    /// y 360 puntos que se tocan entre sí, con la tarjeta visible 8 puntos hacia dentro.
    struct Metrics {
        /// Margen transparente de cada ventana de widget alrededor de lo que se ve.
        let inset: CGFloat
        /// Separación entre dos widgets (los dos márgenes juntos).
        let gap: CGFloat
        /// Tamaño de un widget mediano, el de este: dos pequeños de 164 más la separación.
        let medium: CGSize
    }

    static let metrics = Metrics(inset: 8, gap: 16, medium: CGSize(width: 344, height: 164))

    /// Distancia máxima a la que «tira» el imán.
    static let threshold: CGFloat = 28

    // MARK: - Imán

    static func snappedOrigin(for frame: NSRect, on screen: NSScreen?) -> NSPoint {
        let gap = metrics.gap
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

    // MARK: - Huecos libres

    /// ¿Hay algún widget del sistema encima (o debajo) de este marco?
    static func isCovered(_ frame: NSRect, by natives: [NSRect]) -> Bool {
        natives.contains { $0.intersects(frame) }
    }

    /// Origen libre más cercano a `preferred` para un widget de `size` en `screen`: sin tocar
    /// ningún widget del sistema (dejando la separación habitual) y dentro de la pantalla.
    /// Primero prueba las posiciones alineadas con los vecinos; si ninguna sirve, recorre la
    /// pantalla. `nil` si no cabe en ningún sitio.
    static func freeOrigin(near preferred: NSPoint, size: CGSize, on screen: NSScreen, natives: [NSRect]) -> NSPoint? {
        let gap = metrics.gap
        let area = screen.visibleFrame.insetBy(dx: gap, dy: gap)
        let blocked = natives.map { $0.insetBy(dx: -(gap - 0.5), dy: -(gap - 0.5)) }
        func fits(_ p: NSPoint) -> Bool {
            let r = NSRect(origin: p, size: size)
            return area.contains(r) && !blocked.contains { $0.intersects(r) }
        }
        func distance(_ p: NSPoint) -> CGFloat { hypot(p.x - preferred.x, p.y - preferred.y) }

        // Junto a cada widget del sistema, alineado por un borde, como los coloca macOS.
        var aligned: [NSPoint] = []
        for n in natives {
            // También pegado al borde de la pantalla, por si alineado con el widget no cabe.
            let xs = [n.minX, n.maxX - size.width, preferred.x, area.minX, area.maxX - size.width]
            let ys = [n.minY, n.maxY - size.height, preferred.y, area.minY, area.maxY - size.height]
            for y in ys {
                aligned.append(NSPoint(x: n.maxX + gap, y: y))
                aligned.append(NSPoint(x: n.minX - gap - size.width, y: y))
            }
            for x in xs {
                aligned.append(NSPoint(x: x, y: n.maxY + gap))
                aligned.append(NSPoint(x: x, y: n.minY - gap - size.height))
            }
        }
        if let best = aligned.filter(fits).min(by: { distance($0) < distance($1) }) {
            // Y alineado con los bordes cercanos, como al soltarlo a mano, si sigue libre.
            let snapped = snappedOrigin(for: NSRect(origin: best, size: size), on: screen)
            return fits(snapped) ? snapped : NSPoint(x: best.x.rounded(), y: best.y.rounded())
        }

        // Sin hueco junto a ellos: cualquier sitio libre, de 8 en 8 puntos.
        var best: NSPoint?
        var y = area.minY
        while y + size.height <= area.maxY {
            var x = area.minX
            while x + size.width <= area.maxX {
                let p = NSPoint(x: x, y: y)
                if fits(p), best.map({ distance(p) < distance($0) }) ?? true { best = p }
                x += 8
            }
            y += 8
        }
        return best
    }

    // MARK: - Widgets del sistema

    /// Marcos (en coordenadas Cocoa) de lo que se ve de cada widget del sistema.
    static func nativeWidgetFrames() -> [NSRect] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        let inset = metrics.inset
        return nativeWindows().compactMap { cg in
            let r = cg.insetBy(dx: inset, dy: inset)
            guard r.width > 50, r.height > 50 else { return nil }
            // CoreGraphics mide desde arriba; Cocoa, desde abajo.
            return NSRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
        }
    }

    /// Ventanas visibles del Centro de notificaciones por debajo del nivel normal (los widgets
    /// del escritorio), en coordenadas de CoreGraphics. Hay alguna auxiliar con opacidad 0 que
    /// no corresponde a ningún widget: se descarta.
    private static func nativeWindows() -> [CGRect] {
        let pids = Set(NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
            .map { $0.processIdentifier })
        guard !pids.isEmpty,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return [] }

        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let layer = info[kCGWindowLayer as String] as? Int, layer < 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: dict)
            else { return nil }
            return cg
        }
    }
}
