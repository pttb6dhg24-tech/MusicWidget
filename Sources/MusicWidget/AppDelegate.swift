import AppKit
import ServiceManagement
import SwiftUI

/// Ventana sin bordes que recibe clics pero nunca se queda con el teclado, de modo que
/// ninguna tecla puede accionar sus botones. Es una ventana normal y no un panel flotante
/// a propósito: los paneles no activables se cuelan en los espacios a pantalla completa.
final class WidgetWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Deja pasar el primer clic aunque la app no esté activa (si no, haría falta doble clic).
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    /// Avisa cuando el ratón entra o sale, también con la app en segundo plano.
    var onHover: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHover?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(false)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private enum Keys {
        static let origin = "widgetOrigin"
        static let locked = "widgetLocked"
    }

    /// Nivel de la ventana. `desktopWindow + 1` (lo más pegado al fondo) queda POR DEBAJO de la
    /// ventana transparente a pantalla completa con la que Finder pinta los iconos del escritorio,
    /// que se traga todos los clics: el widget se vería pero no se podría pulsar ni arrastrar.
    /// Un escalón por encima de los iconos sigue estando detrás de cualquier ventana de app.
    private static let widgetLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
    )

    private var window: WidgetWindow!
    private var statusItem: NSStatusItem!
    private var lockItem: NSMenuItem!
    private var loginItem: NSMenuItem!
    private var snapWork: DispatchWorkItem?
    /// Mientras el widget se aparta solo, sus movimientos no cuentan como elección del usuario.
    private var isMovingAside = false
    /// Comprobación periódica de widgets del sistema encima; solo con el escritorio delante.
    private var clearanceTimer: Timer?
    private let model = PlayerModel()
    private let defaults = UserDefaults.standard

    private var isLocked: Bool {
        get { defaults.bool(forKey: Keys.locked) }
        set { defaults.set(newValue, forKey: Keys.locked) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildWindow()
        buildStatusItem()
        applyLock()
        observeDesktopFocus()
    }

    // MARK: - Ventana

    private func buildWindow() {
        let size = PlayerView.size
        window = WidgetWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.level = Self.widgetLevel
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.appearance = NSAppearance(named: .darkAqua)

        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active // que no se apague al no ser la ventana activa
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 22
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true

        let host = FirstMouseHostingView(rootView: PlayerView(model: model))
        host.onHover = { [weak self] inside in self?.model.isHovering = inside }
        host.frame = blur.bounds
        host.autoresizingMask = [.width, .height]
        blur.addSubview(host)
        window.contentView = blur

        window.setFrameOrigin(restoredOrigin(for: size))
        window.orderFront(nil)

        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidMove),
            name: NSWindow.didMoveNotification, object: window
        )
        // Al cambiar pantallas o al despertar, los widgets del sistema pueden haberse recolocado.
        // Justo después, la lista de ventanas puede venir vacía o con posiciones viejas: se
        // espera a que el Centro de notificaciones vuelva a colocar sus widgets.
        NotificationCenter.default.addObserver(
            self, selector: #selector(keepClearSoon),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(keepClearSoon),
            name: NSWorkspace.didWakeNotification, object: nil
        )
        // Al arrancar con la sesión, los widgets del sistema tardan un poco en aparecer.
        keepClearSoon()
    }

    /// Sitio que eligió el usuario (al soltarlo o al restablecer la posición), si sigue cayendo
    /// en alguna pantalla conectada.
    private var chosenOrigin: NSPoint? {
        guard let saved = defaults.string(forKey: Keys.origin) else { return nil }
        let origin = NSPointFromString(saved)
        let frame = NSRect(origin: origin, size: window.frame.size)
        return NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) ? origin : nil
    }

    private func restoredOrigin(for size: CGSize) -> NSPoint {
        if let saved = defaults.string(forKey: Keys.origin) {
            let origin = NSPointFromString(saved)
            let frame = NSRect(origin: origin, size: size)
            // Solo se respeta si sigue cayendo en alguna pantalla conectada.
            if NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) { return origin }
        }
        return defaultOrigin(for: size)
    }

    private func defaultOrigin(for size: CGSize) -> NSPoint {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin = WidgetGrid.metrics.gap // el mismo margen que deja el imán con los bordes
        return NSPoint(x: visible.maxX - size.width - margin, y: visible.minY + margin)
    }

    @objc private func windowDidMove() {
        // Apartarse de otro widget no cambia el sitio elegido: se vuelve a él cuando quede libre.
        guard !isMovingAside else { return }
        defaults.set(NSStringFromPoint(window.frame.origin), forKey: Keys.origin)
        // Mientras dura el arrastre los botones no deben actuar: si se agarra el widget
        // por encima de uno, al soltar contaría como una pulsación.
        if NSEvent.pressedMouseButtons != 0 { model.isWindowDragging = true }
        // didMove llega en continuo durante el arrastre: se espera a que pare y se suelte el ratón.
        snapWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.snapIfDragEnded() }
        snapWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func snapIfDragEnded() {
        // Mientras snapWork no es nil hay un ajuste en curso (los didMove de su propia animación
        // lo vuelven a armar): keepClearOfSystemWidgets espera a que termine.
        snapWork = nil
        guard NSEvent.pressedMouseButtons == 0 else { windowDidMove(); return }
        model.isWindowDragging = false
        // Si el widget se está apartando solo, no se le cruza otra animación.
        guard !isMovingAside else { return }
        let screen = window.screen ?? NSScreen.main
        var target = WidgetGrid.snappedOrigin(for: window.frame, on: screen)
        // Soltado encima de un widget del sistema: al hueco libre más cercano.
        if let screen {
            let natives = WidgetGrid.nativeWidgetFrames()
            if WidgetGrid.isCovered(NSRect(origin: target, size: window.frame.size), by: natives),
               let free = WidgetGrid.freeOrigin(near: target, size: window.frame.size, on: screen, natives: natives) {
                target = free
            }
        }
        guard target != window.frame.origin else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(NSRect(origin: target, size: window.frame.size), display: true)
        }
    }

    // MARK: - Convivencia con los widgets del sistema

    /// Si un widget del sistema ha quedado encima, el nuestro se aparta al hueco libre más
    /// cercano a su sitio, y vuelve a ese sitio en cuanto queda libre. Funciona también con la
    /// posición bloqueada: el bloqueo solo impide arrastrarlo.
    private func keepClearOfSystemWidgets(trustEmptyList: Bool = true) {
        guard !model.isWindowDragging, NSEvent.pressedMouseButtons == 0, !isMovingAside,
              snapWork == nil else { return }
        let size = window.frame.size
        let natives = WidgetGrid.nativeWidgetFrames()
        // Sin ningún widget a la vista tras despertar, cambiar de pantalla o salir del escritorio,
        // lo probable es que la lista aún no esté al día: no se mueve nada hasta la próxima.
        if natives.isEmpty && !trustEmptyList { return }
        let chosen = chosenOrigin ?? window.frame.origin
        let chosenFrame = NSRect(origin: chosen, size: size)
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: chosenFrame.midX, y: chosenFrame.midY)) }
            ?? window.screen ?? NSScreen.main
        guard let screen else { return }

        let target: NSPoint?
        if !WidgetGrid.isCovered(chosenFrame, by: natives) {
            target = chosen
        } else if WidgetGrid.isCovered(window.frame, by: natives) || window.frame.origin == chosen {
            target = WidgetGrid.freeOrigin(near: chosen, size: size, on: screen, natives: natives)
        } else {
            target = nil // ya está apartado en un hueco libre
        }
        guard let target, target != window.frame.origin else { return }

        isMovingAside = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(NSRect(origin: target, size: size), display: true)
        }, completionHandler: { [weak self] in
            self?.isMovingAside = false
        })
    }

    @objc private func keepClearSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.keepClearOfSystemWidgets(trustEmptyList: false)
        }
    }

    /// Los widgets del sistema solo se recolocan con el escritorio delante (al editarlos o
    /// arrastrarlos), así que solo entonces se mira cada 2 s. Con otra app delante, nada.
    private func updateClearanceWatch() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let desktop = front == "com.apple.finder" || front == "com.apple.notificationcenterui"
            || front == Bundle.main.bundleIdentifier
        if desktop, clearanceTimer == nil {
            let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.keepClearOfSystemWidgets() }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common)
            clearanceTimer = timer
            keepClearOfSystemWidgets()
        } else if !desktop, let timer = clearanceTimer {
            timer.invalidate()
            clearanceTimer = nil
            // Una última vez, por si se acaba de colocar alguno. Si la app nueva ocupa otro
            // escritorio a pantalla completa, los widgets no salen en la lista.
            keepClearOfSystemWidgets(trustEmptyList: false)
        }
    }

    private func applyLock() {
        window.isMovable = !isLocked
        window.isMovableByWindowBackground = !isLocked
        lockItem.state = isLocked ? .on : .off
    }

    // MARK: - Atenuado

    /// Los widgets del sistema pierden color y contraste cuando se trabaja en otra app y lo
    /// recuperan al volver al escritorio. Se imita ese comportamiento para no desentonar.
    private func observeDesktopFocus() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(updateDimming),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(updateDimming),
            name: Notification.Name("com.apple.widgets.appearanceChanged"), object: nil)
        updateDimming()
    }

    @objc private func updateDimming() {
        updateClearanceWatch()
        let dimmed: Bool
        // Ajustes del Sistema → Escritorio y Dock → Widgets → Estilo de los widgets.
        switch UserDefaults(suiteName: "com.apple.widgets")?.object(forKey: "widgetAppearance") as? Int {
        case 0: dimmed = true            // siempre monocromo
        case 1: dimmed = false           // siempre a todo color
        default:                         // automático
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            dimmed = !(front == "com.apple.finder" || front == Bundle.main.bundleIdentifier)
        }
        guard dimmed != model.isDimmed else { return }
        withAnimation(.easeInOut(duration: 0.35)) { model.isDimmed = dimmed }
    }

    // MARK: - Barra de menús

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "MusicWidget")

        let menu = NSMenu()
        lockItem = NSMenuItem(title: "Bloquear posición", action: #selector(toggleLock), keyEquivalent: "l")
        lockItem.target = self
        menu.addItem(lockItem)

        let reset = NSMenuItem(title: "Restablecer posición", action: #selector(resetPosition), keyEquivalent: "")
        reset.target = self
        menu.addItem(reset)

        menu.addItem(.separator())
        loginItem = NSMenuItem(title: "Abrir al iniciar sesión", action: #selector(toggleLoginItem), keyEquivalent: "")
        loginItem.target = self
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Salir de MusicWidget", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        statusItem.menu = menu
    }

    // MARK: - Inicio de sesión

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "No se pudo cambiar el inicio automático"
            alert.informativeText = "Comprueba que MusicWidget está en la carpeta Aplicaciones. "
                + "También puedes gestionarlo en Ajustes del Sistema → General → Ítems de inicio.\n\n"
                + error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func toggleLock() {
        isLocked.toggle()
        applyLock()
    }

    @objc private func resetPosition() {
        let origin = defaultOrigin(for: window.frame.size)
        window.setFrameOrigin(origin)
        defaults.set(NSStringFromPoint(origin), forKey: Keys.origin)
        // La esquina por defecto ya está alineada: sin imán, y apartándose si está ocupada.
        snapWork?.cancel()
        snapWork = nil
        model.isWindowDragging = false
        keepClearOfSystemWidgets()
    }
}

extension AppDelegate: NSMenuDelegate {
    /// El usuario puede cambiarlo también desde Ajustes del Sistema: se relee al abrir el menú.
    func menuNeedsUpdate(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}
