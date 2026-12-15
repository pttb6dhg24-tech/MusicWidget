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
    /// Al entrar se vuelve a mirar Música, por si algo cambió sin avisar.
    @Published var isHovering = false {
        didSet { if isHovering, !oldValue { hoverRefresh() } }
    }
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
    /// Lectura de confirmación tras cualquier aviso de Música, aunque no venga del widget.
    private var pendingConfirm: DispatchWorkItem?
    private var pendingExternalVerify: DispatchWorkItem?
    /// Reintentos tras una lectura fallida con Música abierta (antes se borraba la canción).
    private var refreshRetries = 0
    private var lastHoverRefresh = Date.distantPast
    private var lastSystemRefresh = Date.distantPast
    /// De qué pista es la carátula que se ve ("" si ninguna), para no dejar la de otra canción.
    private var artworkOwner = ""
    private var remoteArtworkTried = ""
    /// Pista cuya cadena de intentos de carátula está en marcha ("" si ninguna).
    private var artworkChain = ""
    /// Lecturas seguidas sin «canción actual» estando Música en marcha o en pausa.
    private var missingTrackRetries = 0
    /// Cuándo avisó Música de que se detenía: unos segundos sin preguntarle, por si se cierra.
    private var stoppedAt = Date.distantPast
    /// Lo que el sistema dice que suena en Música: posición con su hora, estado y carátula.
    private var musicInfo: SystemNowPlaying.Info?
    private var announcedPlaying: Bool?
    /// Hasta esta fecha manda lo que el usuario acaba de pulsar: un aviso que diga lo
    /// contrario se considera atrasado y se descarta. La comprobación posterior decide.
    private var userIntentUntil = Date.distantPast
    private let system = SystemNowPlaying()
    private var external: SystemNowPlaying.Info?
    private var musicPlaying = false
    private var lastToggle = Date.distantPast

    /// Resumen del estado para el registro de diagnóstico.
    private var debugState: String {
        let hold = holdUntil.timeIntervalSinceNow
        let intent = userIntentUntil.timeIntervalSinceNow
        return "[isPlaying=\(isPlaying) ext=\(isExternal) musicPlaying=\(musicPlaying)"
            + (hold > 0 ? " hold=\(Int(hold * 1000))ms" : "")
            + (intent > 0 ? " intent=\(Int(intent * 1000))ms" : "")
            + " title=\"\(title)\"]"
    }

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
            self.pendingConfirm?.cancel()
            self.refreshRetries = 0
            self.musicPlaying = false
            if !self.isExternal { self.clear() }
            self.reevaluateSource()
        })
        observers.append(wnc.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() })

        system.onChange = { [weak self] info in
            DebugLog.log("helper " + (info.map { "\($0.bundleID) \"\($0.title)\" rate=\($0.rate) elapsed=\(Int($0.elapsed))" } ?? "none"))
            guard let self else { return }
            if let info, info.isMusic {
                self.external = nil
                self.musicInfo = info
                self.reevaluateSource()
                self.musicSystemReported(info)
            } else {
                self.external = info
                self.musicInfo = nil
                self.reevaluateSource()
            }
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
            DebugLog.log("source -> music \(debugState)")
            withAnimation(Self.change) {
                source = .music
                sourceName = ""
                sourceIcon = nil
            }
            trackID = "" // fuerza a recargar datos y carátula de Música
            // Al volver a Música manda lo último que ella ha dicho. La espera de una orden a la
            // otra app ya no aplica, y si el botón se quedara como estaba, la lectura que viene
            // detrás podía caer dentro de otra espera y no corregirlo nunca.
            holdUntil = .distantPast
            setPlaying(musicPlaying)
            refresh()
            scheduleConfirm()
        }
    }

    private func showExternal(_ info: SystemNowPlaying.Info) {
        let id = "ext:\(info.bundleID):\(info.title)"
        let changed = id != trackID
        let holding = Date() < holdUntil
        let playChanged = !holding && isPlaying != info.isPlaying
        if changed || playChanged || source != .other(bundleID: info.bundleID) {
            DebugLog.log("showExternal changed=\(changed) playChanged=\(playChanged) holding=\(holding) \(debugState)")
        }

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
                artworkOwner = ""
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
            DebugLog.log("externalArtwork \(image == nil ? "nil" : "ok") retries=\(retries) current=\(id == self?.trackID)")
            guard let self, id == self.trackID else { return }
            if let image {
                withAnimation(Self.change) {
                    self.artwork = image
                    self.artworkID += 1
                }
                self.artworkOwner = id
            } else if retries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.loadExternalArtwork(for: id, retries: retries - 1)
                }
            }
        }
    }

    // MARK: - Música vista por el sistema

    /// Posición mostrada ahora mismo.
    private var shownPosition: Double {
        basePosition + (isPlaying ? Date().timeIntervalSince(baseDate) : 0)
    }

    /// El sistema ha publicado algo nuevo de Música. Ella no avisa cuando se mueve la posición
    /// desde su ventana ni cuando «anterior» vuelve a empezar la misma canción; el sistema sí.
    private func musicSystemReported(_ info: SystemNowPlaying.Info) {
        guard !isExternal, hasTrack else { return }
        loadRemoteArtworkIfNeeded()
        guard !isScrubbing, Date() >= holdUntil else { return }
        if info.title != title || info.isPlaying != isPlaying {
            // Otra canción u otro estado sin aviso (o con uno perdido): que lo confirme Música.
            // Como mucho una lectura cada 2 s por esta vía, por si los dos datos no casaran.
            guard Date().timeIntervalSince(lastSystemRefresh) > 2 else { return }
            lastSystemRefresh = Date()
            DebugLog.log("sistema discrepa (\"\(info.title)\" sonando=\(info.isPlaying)) -> refresh \(debugState)")
            refresh()
            return
        }
        let real = info.currentElapsed
        if abs(real - shownPosition) > 1.5 {
            DebugLog.log("salto de posición \(Int(shownPosition)) -> \(Int(real)) s")
            rebase(real)
        }
    }

    /// Canciones sin carátula dentro (algunas de emisoras o de streaming): Música solo anuncia
    /// su dirección en los servidores de Apple. Se usa si el sistema da esta misma canción.
    private func loadRemoteArtworkIfNeeded() {
        guard !isExternal, hasTrack, !trackID.isEmpty, artworkOwner != trackID,
              remoteArtworkTried != trackID, let info = musicInfo,
              info.title == title, info.artist == artist, info.album == album,
              !info.artworkIdentifier.isEmpty else { return }
        let id = trackID
        let identifier = info.artworkIdentifier
        remoteArtworkTried = id
        SystemNowPlaying.downloadMusicArtwork(identifier: identifier) { [weak self] image in
            DebugLog.log("remoteArtwork \(image == nil ? "nil" : "ok")")
            guard let self, id == self.trackID, self.artworkOwner != id,
                  self.musicInfo?.artworkIdentifier == identifier else { return }
            guard let image else { self.remoteArtworkTried = ""; return }
            withAnimation(Self.change) {
                self.artwork = image
                self.artworkID += 1
            }
            self.artworkOwner = id
        }
    }

    // MARK: - Sincronización

    private func handlePlayerInfo(_ info: [AnyHashable: Any]?) {
        // Al cerrar Música llega un "Stopped": no hay que preguntarle nada o se relanzaría.
        let state = info?["Player State"] as? String
        DebugLog.log("notif state=\(state ?? "-") name=\"\(info?["Name"] as? String ?? "")\" pid=\(info?["PersistentID"] != nil) \(debugState)")
        if state == "Stopped" {
            pendingRefresh?.cancel()
            pendingConfirm?.cancel()
            stoppedAt = Date()
            announcedPlaying = nil
            musicReported(playing: false)
            return
        }
        stoppedAt = .distantPast
        // Desde que llega el primer aviso, ninguna lectura que no sea la de esta tanda toca el
        // botón: si no, una lectura nueva y después el primer aviso (atrasado) lo harían ir y
        // volver. La tanda se aplica igual (setPlaying no mira la espera) y luego se confirma.
        if state != nil, !isExternal {
            holdUntil = max(holdUntil, Date().addingTimeInterval(0.35))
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
                DebugLog.log("coalesced playing=\(playing) contradictsUser=\(contradictsUser) \(self.debugState)")
                // Un aviso que contradice lo que se acaba de pulsar es atrasado: no cuenta ni
                // alarga la espera, así la comprobación de la pulsación cae fuera de ella.
                if !contradictsUser {
                    self.musicReported(playing: playing)
                    if !self.isExternal {
                        self.holdUntil = max(self.holdUntil, Date().addingTimeInterval(0.3))
                    }
                }
            }
            self.refresh()
            // La lectura de arriba cae dentro de la espera y no toca el botón. Pasada la espera,
            // una más: si algo se quedó mal (un aviso perdido o atrasado), se corrige solo.
            self.scheduleConfirm()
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
        // Si acaba de volver a Música (venía de otra app), el botón también tiene que seguirla.
        if !isExternal { setPlaying(playing) }
    }

    /// Programa una lectura para justo después de la espera vigente. Solo hay una pendiente.
    private func scheduleConfirm(after delay: TimeInterval = 0.15) {
        pendingConfirm?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if Date() < self.holdUntil { self.scheduleConfirm(after: delay); return }
            DebugLog.log("confirm \(self.debugState)")
            self.refresh()
        }
        pendingConfirm = work
        let wait = max(0, holdUntil.timeIntervalSinceNow) + delay
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    /// Al pasar el ratón por encima se vuelve a mirar, como mucho una vez cada 2 s.
    private func hoverRefresh() {
        guard !isExternal, Date() >= holdUntil, Date().timeIntervalSince(lastHoverRefresh) > 2 else { return }
        lastHoverRefresh = Date()
        refresh()
    }

    private func setPlaying(_ playing: Bool) {
        guard isPlaying != playing else { return }
        DebugLog.log("setPlaying \(playing)")
        withAnimation(Self.toggle) { isPlaying = playing }
        rebase(position)
        updateTimer()
    }

    func refresh() {
        // Justo después de detenerse, Música puede estar cerrándose: una consulta la reabriría.
        guard Date().timeIntervalSince(stoppedAt) > 3 else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        DebugLog.log("refresh#\(generation) start")
        MusicController.fetchSnapshot { [weak self] snapshot in
            guard let self else { return }
            DebugLog.log("refresh#\(generation) " + (snapshot.map { "state=\($0.isPlaying ? "playing" : "paused") \"\($0.title)\" id=\($0.trackID) pos=\(String(format: "%.1f", $0.position))" } ?? "nil")
                + (generation == self.refreshGeneration ? "" : " DESCARTADO (hay otro más nuevo)") + " \(self.debugState)")
            guard generation == self.refreshGeneration else { return }
            guard let snapshot else {
                // Con Música abierta, un fallo suele ser pasajero (estaba ocupada): no se borra
                // la canción, se vuelve a intentar. Si se cierra, ya lo avisa el sistema.
                if self.refreshRetries < 2 {
                    self.refreshRetries += 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.refresh() }
                    return
                }
                self.refreshRetries = 0
                self.musicPlaying = false
                if !self.isExternal { self.clear() }
                self.reevaluateSource()
                return
            }
            self.refreshRetries = 0
            if Date() >= self.holdUntil || self.isExternal { self.musicPlaying = snapshot.isPlaying }
            if !self.isExternal { self.apply(snapshot) }
            self.reevaluateSource()
        }
    }

    private func apply(_ s: MusicController.Snapshot) {
        // Justo al cambiar de canción, Música puede no tener «canción actual» durante un instante.
        // Eso no es quedarse sin nada: no se borra lo que se ve y se vuelve a mirar enseguida.
        if !s.hasTrack, !s.isStopped, hasTrack, !trackID.isEmpty, missingTrackRetries < 3 {
            missingTrackRetries += 1
            DebugLog.log("apply: sin pista un instante, se reintenta (\(missingTrackRetries))")
            scheduleConfirm(after: 0.4)
            return
        }
        // Si sigue sin canción tras unos intentos, es que no la hay: se aplica tal cual.
        missingTrackRetries = 0
        let trackChanged = s.trackID != trackID

        let holding = Date() < holdUntil
        if holding, isPlaying != s.isPlaying {
            DebugLog.log("apply IGNORA isPlaying=\(s.isPlaying) por hold")
        }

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
            if !s.hasTrack, artwork != nil {
                artwork = nil
                artworkID += 1
                artworkOwner = ""
            }
        }
        duration = s.duration
        if !isScrubbing {
            // Compensa lo que tardó en volver la respuesta. Si la diferencia es mínima no se
            // toca, para que la barra no dé saltitos en cada lectura.
            let lag = isPlaying ? Date().timeIntervalSince(s.date) : 0
            let real = s.position + lag
            if trackChanged || !isPlaying || abs(real - shownPosition) > 0.75 { rebase(real) }
        }

        if trackChanged {
            trackID = s.trackID
            loadArtwork(for: s.trackID)
        } else if hasTrack, !trackID.isEmpty, artworkOwner != trackID, artworkChain.isEmpty {
            // Los intentos anteriores se agotaron sin imagen: cada lectura nueva lo vuelve a probar.
            loadArtwork(for: trackID)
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
        artworkOwner = ""
        duration = 0
        rebase(0)
        updateTimer()
    }

    /// Esperas entre intentos: en streaming la carátula puede tardar en estar disponible.
    private static let artworkRetryDelays: [TimeInterval] = [0.5, 1, 2, 4]

    private func loadArtwork(for id: String, attempt: Int = 0) {
        guard id == trackID, !id.isEmpty, !isExternal else {
            if artworkChain == id { artworkChain = "" }
            return
        }
        artworkChain = id
        MusicController.fetchArtwork { [weak self] readID, image in
            DebugLog.log("artwork \(image == nil ? "nil" : "ok") intento=\(attempt) pista=\(readID == id ? "la misma" : (readID ?? "?"))")
            guard let self else { return }
            guard id == self.trackID, !self.isExternal else {
                if self.artworkChain == id { self.artworkChain = "" }
                return
            }
            if let readID, readID != id {
                self.artworkChain = ""
                // Entre la lectura del estado y esta ha cambiado la canción: la imagen no es
                // de la que se muestra. Se lee todo de nuevo.
                self.refresh()
                return
            }
            if let image {
                withAnimation(Self.change) {
                    self.artwork = image
                    self.artworkID += 1
                }
                self.artworkOwner = id
                self.artworkChain = ""
                return
            }
            // Confirmado que esta canción no trae carátula y la que se ve es de otra: fuera, mejor
            // el hueco que una ajena. Si la lectura falló (canción cambiando), se espera al
            // siguiente intento sin quitar nada, para que no parpadee.
            if readID == id, self.artworkOwner != id, self.artwork != nil {
                withAnimation(Self.change) {
                    self.artwork = nil
                    self.artworkID += 1
                }
            }
            if readID != nil { self.loadRemoteArtworkIfNeeded() }
            guard attempt < Self.artworkRetryDelays.count else {
                self.artworkChain = ""
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.artworkRetryDelays[attempt]) { [weak self] in
                guard let self else { return }
                guard self.artworkOwner != id else {
                    if self.artworkChain == id { self.artworkChain = "" }
                    return
                }
                self.loadArtwork(for: id, attempt: attempt + 1)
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
        // Red de seguridad cada ~10 s: estado, canción y posición. Lo normal es que el sistema
        // avise antes (ver musicSystemReported), pero no depende de él.
        if ticks % 20 == 0, !isExternal, Date() >= holdUntil {
            refresh()
        }
        let p = basePosition + Date().timeIntervalSince(baseDate)
        position = duration > 0 ? min(p, duration) : p
    }

    // MARK: - Acciones (la interfaz cambia al instante; Música confirma después)

    func playPause() {
        guard !isWindowDragging else { return }
        // Protege de dobles pulsaciones accidentales: dos órdenes seguidas se anularían.
        let now = Date()
        // Música ignora «reproducir» si llega menos de ~0,3 s después de una pausa.
        guard now.timeIntervalSince(lastToggle) > 0.35 else { return }
        lastToggle = now

        let shouldPlay = !isPlaying
        DebugLog.log("user playPause -> \(shouldPlay) \(debugState)")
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
        if isExternal { SystemNowPlaying.send(.next) } else { MusicController.next(); scheduleConfirm(after: 0.6) }
    }

    /// «Anterior» con la canción avanzada la vuelve a empezar y Música no avisa: la lectura de
    /// confirmación es la que pone la barra a cero.
    func previous() {
        guard !isWindowDragging else { return }
        if isExternal { SystemNowPlaying.send(.previous) } else { MusicController.previous(); scheduleConfirm(after: 0.6) }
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
        pendingExternalVerify?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reevaluateSource() }
        pendingExternalVerify = work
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
        guard canSeek else { isScrubbing = false; return }
        let target = max(0, min(1, fraction)) * duration
        isScrubbing = !commit
        if commit {
            if isExternal {
                holdUntil = max(holdUntil, Date().addingTimeInterval(2.0))
                verifyExternalSoon()
                SystemNowPlaying.seek(to: target)
            } else {
                holdUntil = max(holdUntil, Date().addingTimeInterval(0.5))
                // Una lectura que ya estuviera en camino traería la posición de antes del salto.
                refreshGeneration += 1
                MusicController.seek(to: target)
                scheduleConfirm()
            }
            rebase(target)
        } else {
            position = target
        }
    }
}
