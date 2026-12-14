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
    /// Tras una acción del usuario se ignoran lecturas que salieron antes de ella.
    private var lastUserAction = Date.distantPast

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
        if (info?["Player State"] as? String) == "Stopped" {
            withAnimation(Self.toggle) { isPlaying = false }
            updateTimer()
            return
        }
        refresh()
    }

    func refresh() {
        let requested = Date()
        MusicController.fetchSnapshot { [weak self] snapshot in
            guard let self else { return }
            guard let snapshot else { self.clear(); return }
            guard requested >= self.lastUserAction else { return }
            self.apply(snapshot)
        }
    }

    private func apply(_ s: MusicController.Snapshot) {
        let trackChanged = s.trackID != trackID

        withAnimation(trackChanged ? Self.change : Self.toggle) {
            if isPlaying != s.isPlaying { isPlaying = s.isPlaying }
            if shuffle != s.shuffle { shuffle = s.shuffle }
            if repeatMode != s.repeatMode { repeatMode = s.repeatMode }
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
            let lag = s.isPlaying ? Date().timeIntervalSince(s.date) : 0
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
                      date >= self.lastUserAction else { return }
                self.rebase(real + Date().timeIntervalSince(date))
            }
        }
        let p = basePosition + Date().timeIntervalSince(baseDate)
        position = duration > 0 ? min(p, duration) : p
    }

    // MARK: - Acciones (la interfaz cambia al instante; Música confirma después)

    func playPause() {
        lastUserAction = Date()
        withAnimation(Self.toggle) { isPlaying.toggle() }
        rebase(position)
        updateTimer()
        MusicController.playPause()
        confirmSoon()
    }

    func next() { MusicController.next() }
    func previous() { MusicController.previous() }

    func toggleShuffle() {
        lastUserAction = Date()
        withAnimation(Self.toggle) { shuffle.toggle() }
        MusicController.setShuffle(shuffle)
        confirmSoon()
    }

    func cycleRepeat() {
        lastUserAction = Date()
        withAnimation(Self.toggle) { repeatMode = repeatMode.next }
        MusicController.setRepeat(repeatMode)
        confirmSoon()
    }

    private func confirmSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
    }

    /// `fraction` en 0...1. Mientras se arrastra solo se previsualiza; al soltar se aplica.
    func scrub(to fraction: Double, commit: Bool) {
        guard duration > 0 else { return }
        let target = max(0, min(1, fraction)) * duration
        isScrubbing = !commit
        if commit {
            lastUserAction = Date()
            MusicController.seek(to: target)
            rebase(target)
        } else {
            position = target
        }
    }
}
