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
    /// Aspecto atenuado, como los widgets del sistema cuando hay otra app en primer plano.
    @Published var isDimmed = false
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
            if app?.bundleIdentifier == MusicController.bundleID { self?.clear() }
        })
        observers.append(wnc.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() })

        refresh()
    }

    // MARK: - Sincronización

    private func handlePlayerInfo(_ info: [AnyHashable: Any]?) {
        // Al cerrar Música llega un "Stopped": no hay que preguntarle nada o se relanzaría.
        let state = info?["Player State"] as? String
        if state == "Stopped" {
            pendingRefresh?.cancel()
            setPlaying(false)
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
                self.setPlaying(playing)
                self.holdUntil = max(self.holdUntil, Date().addingTimeInterval(0.3))
            }
            self.refresh()
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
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
            guard let snapshot else { self.clear(); return }
            self.apply(snapshot)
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
        if ticks % 20 == 0 {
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

        beginUserAction()
        let shouldPlay = !isPlaying
        setPlaying(shouldPlay)
        // Órdenes explícitas en vez de alternar: el resultado no depende de lo que
        // Música crea que está haciendo en ese instante.
        if shouldPlay { MusicController.play() } else { MusicController.pause() }
    }

    func next() {
        guard !isWindowDragging else { return }
        MusicController.next()
    }

    func previous() {
        guard !isWindowDragging else { return }
        MusicController.previous()
    }

    func toggleShuffle() {
        guard !isWindowDragging else { return }
        beginUserAction()
        withAnimation(Self.toggle) { shuffle.toggle() }
        MusicController.setShuffle(shuffle)
    }

    func cycleRepeat() {
        guard !isWindowDragging else { return }
        beginUserAction()
        withAnimation(Self.toggle) { repeatMode = repeatMode.next }
        MusicController.setRepeat(repeatMode)
    }

    /// Congela un momento los valores recién cambiados y programa una única comprobación
    /// posterior, por si Música no hubiera obedecido.
    private func beginUserAction() {
        holdUntil = Date().addingTimeInterval(1.0)
        pendingVerify?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pendingVerify = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    /// `fraction` en 0...1. Mientras se arrastra solo se previsualiza; al soltar se aplica.
    func scrub(to fraction: Double, commit: Bool) {
        guard duration > 0 else { return }
        let target = max(0, min(1, fraction)) * duration
        isScrubbing = !commit
        if commit {
            holdUntil = max(holdUntil, Date().addingTimeInterval(0.5))
            MusicController.seek(to: target)
            rebase(target)
        } else {
            position = target
        }
    }
}
