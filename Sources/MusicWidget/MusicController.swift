import AppKit
import ImageIO

/// Capa fina de AppleScript sobre Music.app. Todo se ejecuta en una cola serie en segundo
/// plano (nunca bloquea la interfaz) y las respuestas vuelven al hilo principal. Las lecturas
/// no se lanzan si Música está cerrada, para no abrirla por accidente.
enum MusicController {
    static let bundleID = "com.apple.Music"

    enum RepeatMode: String {
        case off, one, all
        var next: RepeatMode {
            switch self {
            case .off: return .all
            case .all: return .one
            case .one: return .off
            }
        }
    }

    struct Snapshot {
        var isPlaying = false
        var shuffle = false
        var repeatMode = RepeatMode.off
        var title = ""
        var artist = ""
        var album = ""
        var duration: Double = 0
        var position: Double = 0
        var trackID = ""
        var hasTrack = false
        /// Música está detenida (sin nada en curso), no en pausa.
        var isStopped = false
        /// Momento en que se midió `position`, para compensar la latencia de la consulta.
        var date = Date()
    }

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private static let queue = DispatchQueue(label: "musicwidget.applescript", qos: .userInitiated)

    // MARK: - Lectura

    // Ojo: dentro de `tell Music` hay nombres reservados (p. ej. `st`); de ahí los prefijos.
    private static let stateScript = compile("""
        set pState to player state as text
        set pShuffle to shuffle enabled
        set pRepeat to song repeat as text
        try
            set t to current track
            set pos to player position
            if pos is missing value then set pos to 0
            return {pState, pShuffle, pRepeat, name of t, artist of t, album of t, duration of t, pos, persistent ID of t}
        on error
            return {pState, pShuffle, pRepeat}
        end try
        """)

    // La carátula se lee junto con el ID de la pista: si entre medias ha cambiado la canción,
    // quien la pidió sabe que no es suya. Sin carátula dentro, solo vuelve el ID.
    private static let artworkScript = compile("""
        set t to current track
        set pid to persistent ID of t
        try
            return {pid, raw data of artwork 1 of t}
        on error
            return {pid}
        end try
        """)

    static func fetchSnapshot(_ completion: @escaping (Snapshot?) -> Void) {
        guard isRunning else { completion(nil); return }
        queue.async {
            let result = readSnapshot()
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func readSnapshot() -> Snapshot? {
        guard let d = execute(stateScript), d.numberOfItems >= 3 else { return nil }
        var s = Snapshot()
        s.isPlaying = d.atIndex(1)?.stringValue == "playing"
        s.isStopped = d.atIndex(1)?.stringValue == "stopped"
        s.shuffle = d.atIndex(2)?.booleanValue ?? false
        s.repeatMode = RepeatMode(rawValue: d.atIndex(3)?.stringValue ?? "off") ?? .off
        if d.numberOfItems >= 9 {
            s.hasTrack = true
            s.title = d.atIndex(4)?.stringValue ?? ""
            s.artist = d.atIndex(5)?.stringValue ?? ""
            s.album = d.atIndex(6)?.stringValue ?? ""
            s.duration = d.atIndex(7)?.doubleValue ?? 0
            s.position = d.atIndex(8)?.doubleValue ?? 0
            s.trackID = d.atIndex(9)?.stringValue ?? ""
        }
        return s
    }

    /// Devuelve el ID de la pista actual y su carátula ya decodificada y reducida, para que
    /// pintarla no cueste nada. `trackID` es `nil` si no se pudo leer nada.
    static func fetchArtwork(_ completion: @escaping (_ trackID: String?, _ image: NSImage?) -> Void) {
        guard isRunning else { completion(nil, nil); return }
        queue.async {
            var trackID: String?
            var image: NSImage?
            if let d = execute(artworkScript), d.numberOfItems >= 1 {
                trackID = d.atIndex(1)?.stringValue
                if d.numberOfItems >= 2, let data = d.atIndex(2)?.data, !data.isEmpty {
                    image = thumbnail(from: data, maxPixels: 208)
                }
            }
            DispatchQueue.main.async { completion(trackID, image) }
        }
    }

    static func thumbnail(from data: Data, maxPixels: Int) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return NSImage(data: data) }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    // MARK: - Control

    /// Reproducir sí puede abrir Música si está cerrada (es lo que uno espera del botón).
    static func play() { run("play") }
    static func pause() { guard isRunning else { return }; run("pause") }

    static func next() { guard isRunning else { return }; run("next track") }
    static func previous() { guard isRunning else { return }; run("previous track") }

    static func seek(to seconds: Double) {
        guard isRunning else { return }
        run("set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), seconds))")
    }

    static func setShuffle(_ on: Bool) {
        guard isRunning else { return }
        run("set shuffle enabled to \(on)")
    }

    static func setRepeat(_ mode: RepeatMode) {
        guard isRunning else { return }
        run("set song repeat to \(mode.rawValue)")
    }

    // MARK: - Internos

    private static func compile(_ body: String) -> NSAppleScript? {
        NSAppleScript(source: "tell application id \"\(bundleID)\"\n\(body)\nend tell")
    }

    private static func run(_ body: String) {
        queue.async { execute(compile(body)) }
    }

    @discardableResult
    private static func execute(_ script: NSAppleScript?) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
