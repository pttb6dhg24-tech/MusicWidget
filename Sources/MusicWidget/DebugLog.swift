import Foundation

/// Registro de diagnóstico, apagado por defecto. Se activa con
///   defaults write local.musicwidget debugLog -bool true
/// y escribe en ~/Library/Logs/MusicWidget/debug.log con la hora al milisegundo.
/// No guarda nada más que lo que el widget ya muestra (estado, título, tiempos).
enum DebugLog {
    static let isEnabled = UserDefaults.standard.bool(forKey: "debugLog")

    private static let queue = DispatchQueue(label: "musicwidget.debuglog")
    private static let handle: FileHandle? = {
        guard isEnabled else { return nil }
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/MusicWidget", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("debug.log")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let h = try? FileHandle(forWritingTo: url)
        h?.seekToEndOfFile()
        return h
    }()
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func log(_ message: @autoclosure () -> String) {
        guard isEnabled else { return }
        let line = "\(formatter.string(from: Date())) \(message())\n"
        queue.async { handle?.write(Data(line.utf8)) }
    }
}
