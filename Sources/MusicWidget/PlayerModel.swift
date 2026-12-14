import AppKit
import Combine
import SwiftUI

/// Estado observable del widget. Se alimenta de la notificación distribuida
/// "com.apple.Music.playerInfo" (push, sin polling). El único temporizador es el
/// del progreso, y solo existe mientras hay reproducción: en pausa, 0 % de CPU.
final class PlayerModel: ObservableObject {
    @Published var title = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var artwork: NSImage?
    @Published var artworkID = 0
    @Published var isPlaying = false
    @Published var shuffle = false
    @Published var repeatMode = MusicController.RepeatMode.off
    @Published var duration: Double = 0
    @Published var position: Double = 0
    @Published var hasTrack = false
    /// De dónde viene lo que se muestra: Música o cualquier otra app.
    enum Source: Equatable {
        case music
        case other(bundleID: String)
    }

    @Published var source = Source.music
    @Published var sourceName = ""
    @Published var sourceIcon: NSImage?

    var isExternal: Bool { source != .music }
    /// Aleatorio y repetir solo existen en Música.
    var canShuffleAndRepeat: Bool { !isExternal }
    /// Sin duración conocida (directos, algunas webs) no hay por dónde moverse.
    var canSeek: Bool { hasTrack && duration > 0 }

    /// Aspecto atenuado, como los widgets del sistema cuando hay otra app en primer plano.
    @Published var isDimmed = false
    /// El ratón está encima del widget: los textos largos se deslizan para leerse enteros.
    @Published var isHovering = false
    /// Verdadero mientras se arrastra el widget; los botones se ignoran hasta soltarlo.
    var isWindowDragging = false

    static let tickInterval: TimeInterval = 0.5
    private static let change = Animation.easeInOut(duration: 0.28)
    private static let toggle = Animation.easeOut(duration: 0.18)

    private var trackID = ""
    private var basePosition: Double = 0
    private var baseDate = Date()
    private var isScrubbing = false
    private var timer: Timer?
    private var ticks = 0
    private var observers: [NSObjectProtocol] = []
    /// Música tarda unas décimas en reflejar una orden: si se le pregunta justo después,
    /// todavía contesta el estado anterior. Hasta esta fecha no se aceptan de las lecturas
    /// los valores que el usuario acaba de cambiar (reproducción, aleatorio, repetir).
    private var holdUntil = Date.distantPast
    /// Solo se aplica la respuesta de la consulta más reciente.
    private var refreshGeneration = 0
    private var pendingRefresh: DispatchWorkItem?
    private var pendingVerify: DispatchWorkItem?
    private var announcedPlaying: Bool?
    /// Hasta esta fecha manda lo que el usuario acaba de pulsar: un aviso que diga lo
    /// contrario se considera atrasado y se descarta. La comprobación posterior decide.
    private var userIntentUntil = Date.distantPast
    private let system = SystemNowPlaying()
    private var external: SystemNowPlaying.Info?
    private var musicPlaying = false
    private var lastToggle = Date.distantPast

    init() {
        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"),
            object: nil, queue: .main
        ) { [weak self] note in
            self?.handlePlayerInfo(note.userInfo)
        })

        let wnc = NSWorkspace.shared.notificationCenter
        observers.append(wnc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let self, app?.bundleIdentifier == MusicController.bundleID else { return }
            self.musicPlaying = false
            if !self.isExternal { self.clear() }
            self.reevaluateSource()
        })
        observers.append(wnc.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() })

        system.onChange = { [weak self] info in
            self?.external = info
            self?.reevaluateSource()
        }
        system.start()

        refresh()
    }

    /// Detiene el proceso auxiliar; se llama al salir de la app.
    func shutdown() { system.stop() }

    // MARK: - Fuente activa

    /// Decide qué se muestra. Manda la otra app cuando el sistema la da como «lo que suena»,
    /// salvo que esté en pausa y Música esté sonando.
    private func reevaluateSource() {
        if let info = external, !(musicPlaying && !info.isPlaying) {
            showExternal(info)
        } else if isExternal {
            withAnimation(Self.change) {
                source = .music
                sourceName = ""
                sourceIcon = nil
            }
            trackID = "" // fuerza a recargar datos y carátula de Música
            refresh()
        }
    }

    private func showExternal(_ info: SystemNowPlaying.Info) {
        let id = "ext:\(info.bundleID):\(info.title)"
        let changed = id != trackID
        let holding = Date() < holdUntil
        let playChanged = !holding && isPlaying != info.isPlaying

        withAnimation(changed ? Self.change : Self.toggle) {
            if source != .other(bundleID: info.bundleID) {
                source = .other(bundleID: info.bundleID)
                sourceName = SystemNowPlaying.appName(for: info.bundleID)
                sourceIcon = SystemNowPlaying.appIcon(for: info.bundleID)
            }
            if changed {
                hasTrack = true
                title = info.title
                artist = info.artist.isEmpty ? sourceName : info.artist
                album = info.album
                shuffle = false
                repeatMode = .off
                if artwork != nil { artwork = nil; artworkID += 1 }
            }
            if playChanged { isPlaying = info.isPlaying }
        }
        trackID = id
        duration = info.duration
        if changed { loadExternalArtwork(for: id, retries: 4) }

        // Solo se recoloca el progreso si de verdad ha habido un salto; si no, tiembla.
        let real = info.currentElapsed
        let shown = basePosition + (isPlaying ? Date().timeIntervalSince(baseDate) : 0)
        if !isScrubbing, !holding, changed || playChanged || abs(real - shown) > 1.5 {
            rebase(real)
        }
        updateTimer()
    }

    /// La miniatura suele publicarse un poco después que el título: se reintenta unas veces.
    private func loadExternalArtwork(for id: String, retries: Int) {
        guard id == trackID else { return }
        SystemNowPlaying.fetchArtwork { [weak self] image in
            guard let self, id == self.trackID else { return }
            if let image {
                withAnimation(Self.change) {
                    self.artwork = image
                    self.artworkID += 1
                }
            } else if retries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.loadExternalArtwork(for: id, retries: retries - 1)
                }
            }
        }
    }

    // MARK: - Sincronización

    private func handlePlayerInfo(_ info: [AnyHashable: Any]?) {
        // Al cerrar Música llega un "Stopped": no hay que preguntarle nada o se relanzaría.
        let state = info?["Player State"] as? String
        if state == "Stopped" {
            pendingRefresh?.cancel()
            musicReported(playing: false)
            return
        }
        // Música emite DOS avisos por cada cambio, separados por centésimas: el primero aún
        // lleva el estado anterior y el segundo, el nuevo. Se espera un instante y solo se
        // aplica el último; obedecer al primero hacía parpadear el botón.
        if let state { announcedPlaying = (state == "Playing") }
        pendingRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if let playing = self.announcedPlaying {
                self.announcedPlaying = nil
                let contradictsUser = Date() < self.userIntentUntil && !self.isExternal && playing != self.isPlaying
                if !contradictsUser { self.musicReported(playing: playing) }
                if !self.isExternal {
                    self.holdUntil = max(self.holdUntil, Date().addingTimeInterval(0.3))
                }
            }
            self.refresh()
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// Música ha anunciado su estado. Si lo que se muestra es otra app, solo cuenta para
    /// decidir la fuente.
    private func musicReported(playing: Bool) {
        musicPlaying = playing
        if !isExternal { setPlaying(playing) }
        reevaluateSource()
    }

    private func setPlaying(_ playing: Bool) {
        guard isPlaying != playing else { return }
        withAnimation(Self.toggle) { isPlaying = playing }
        rebase(position)
        updateTimer()
    }

    func refresh() {
        refreshGeneration += 1
        let generation = refreshGeneration
        MusicController.fetchSnapshot { [weak self] snapshot in
            guard let self, generation == self.refreshGeneration else { return }
            guard let snapshot else {
                self.musicPlaying = false
                if !self.isExternal { self.clear() }
                self.reevaluateSource()
                return
            }
            if Date() >= self.holdUntil || self.isExternal { self.musicPlaying = snapshot.isPlaying }
            if !self.isExternal { self.apply(snapshot) }
            self.reevaluateSource()
        }
    }

    private func apply(_ s: MusicController.Snapshot) {
        let trackChanged = s.trackID != trackID

        let holding = Date() < holdUntil

        withAnimation(trackChanged ? Self.change : Self.toggle) {
            if !holding {
                if isPlaying != s.isPlaying { isPlaying = s.isPlaying }
                if shuffle != s.shuffle { shuffle = s.shuffle }
                if repeatMode != s.repeatMode { repeatMode = s.repeatMode }
            }
            if trackChanged || title != s.title {
                hasTrack = s.hasTrack
                title = s.title
                artist = s.artist
                album = s.album
            }
        }
        duration = s.duration
        if !isScrubbing {
            // Compensa lo que tardó en volver la respuesta.
            let lag = isPlaying ? Date().timeIntervalSince(s.date) : 0
            rebase(s.position + lag)
        }

        if trackChanged {
            trackID = s.trackID
            loadArtwork(for: s.trackID, retries: 2)
        }
        updateTimer()
    }

    private func clear() {
        withAnimation(Self.change) {
            title = ""; artist = ""; album = ""
            artwork = nil
            artworkID += 1
            isPlaying = false
            hasTrack = false
        }
        trackID = ""
        duration = 0
        rebase(0)
        updateTimer()
    }

    /// En pistas en streaming la carátula puede tardar un instante en estar disponible.
    private func loadArtwork(for id: String, retries: Int) {
        guard id == trackID, !id.isEmpty else { return }
        MusicController.fetchArtwork { [weak self] image in
            guard let self, id == self.trackID else { return }
            if image != nil || self.artwork != nil {
                withAnimation(Self.change) {
                    self.artwork = image
                    self.artworkID += 1
                }
            }
            guard image == nil, retries > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.loadArtwork(for: id, retries: retries - 1)
            }
        }
    }

    // MARK: - Progreso

    private func rebase(_ pos: Double) {
        basePosition = pos
        baseDate = Date()
        position = duration > 0 ? min(pos, duration) : pos
    }

    private func updateTimer() {
        if isPlaying, timer == nil {
            ticks = 0
            let t = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.05
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !isPlaying, let t = timer {
            t.invalidate()
            timer = nil
        }
    }

    private func tick() {
        guard !isScrubbing else { return }
        ticks += 1
        // Resincroniza cada ~10 s por si se movió la posición desde Música (no emite notificación).
        if ticks % 20 == 0, !isExternal {
            MusicController.fetchPosition { [weak self] real, date in
                guard let self, let real, self.isPlaying, !self.isScrubbing,
                      Date() >= self.holdUntil else { return }
                self.rebase(real + Date().timeIntervalSince(date))
            }
        }
        let p = basePosition + Date().timeIntervalSince(baseDate)
        position = duration > 0 ? min(p, duration) : p
    }

    // MARK: - Acciones (la interfaz cambia al instante; Música confirma después)

    func playPause() {
        guard !isWindowDragging else { return }
        // Protege de dobles pulsaciones accidentales: dos órdenes seguidas se anularían.
        let now = Date()
        guard now.timeIntervalSince(lastToggle) > 0.25 else { return }
        lastToggle = now

        let shouldPlay = !isPlaying
        // Órdenes explícitas en vez de alternar: el resultado no depende de lo que
        // el reproductor crea que está haciendo en ese instante.
        if isExternal {
            holdUntil = Date().addingTimeInterval(2.5)
            setPlaying(shouldPlay)
            verifyExternalSoon()
            SystemNowPlaying.send(shouldPlay ? .play : .pause)
        } else {
            beginUserAction()
            musicPlaying = shouldPlay
            setPlaying(shouldPlay)
            if shouldPlay { MusicController.play() } else { MusicController.pause() }
        }
    }

    func next() {
        guard !isWindowDragging else { return }
        if isExternal { SystemNowPlaying.send(.next) } else { MusicController.next() }
    }

    func previous() {
        guard !isWindowDragging else { return }
        if isExternal { SystemNowPlaying.send(.previous) } else { MusicController.previous() }
    }

    func toggleShuffle() {
        guard !isWindowDragging, canShuffleAndRepeat else { return }
        beginUserAction()
        withAnimation(Self.toggle) { shuffle.toggle() }
        MusicController.setShuffle(shuffle)
    }

    func cycleRepeat() {
        guard !isWindowDragging, canShuffleAndRepeat else { return }
        beginUserAction()
        withAnimation(Self.toggle) { repeatMode = repeatMode.next }
        MusicController.setRepeat(repeatMode)
    }

    /// Con otras apps solo llegan datos cuando algo cambia. Si la orden no surtió efecto no
    /// llegaría nada, así que pasado el margen se vuelve a aplicar lo último que se sabe.
    private func verifyExternalSoon() {
        pendingVerify?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reevaluateSource() }
        pendingVerify = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.7, execute: work)
    }

    /// Congela un momento los valores recién cambiados y programa una única comprobación
    /// posterior, por si Música no hubiera obedecido.
    private func beginUserAction() {
        holdUntil = Date().addingTimeInterval(1.0)
        userIntentUntil = holdUntil
        pendingVerify?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pendingVerify = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    /// `fraction` en 0...1. Mientras se arrastra solo se previsualiza; al soltar se aplica.
    func scrub(to fraction: Double, commit: Bool) {
        guard canSeek else { return }
        let target = max(0, min(1, fraction)) * duration
        isScrubbing = !commit
        if commit {
            if isExternal {
                holdUntil = max(holdUntil, Date().addingTimeInterval(2.0))
                SystemNowPlaying.seek(to: target)
            } else {
                holdUntil = max(holdUntil, Date().addingTimeInterval(0.5))
                MusicController.seek(to: target)
            }
            rebase(target)
        } else {
            position = target
        }
    }
}
