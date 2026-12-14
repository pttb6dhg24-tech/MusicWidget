import AppKit

/// Lo que suena en cualquier otra app (un vídeo en el navegador, Spotify, un pódcast…).
///
/// macOS no ofrece una API pública para esto y, desde la versión 15.4, el framework privado
/// MediaRemote solo responde a procesos firmados por Apple. Por eso la lectura y las órdenes
/// se hacen a través de `osascript`, que sí lo está: un único proceso auxiliar que vive
/// mientras vive el widget e informa por su salida estándar solo cuando algo cambia.
/// Si Apple cerrase esta vía, el widget seguiría funcionando con Música como hasta ahora.
final class SystemNowPlaying {
    struct Info: Equatable {
        var bundleID: String
        var title: String
        var artist: String
        var album: String
        var duration: Double
        var elapsed: Double
        var timestamp: Date
        var rate: Double

        var isPlaying: Bool { rate > 0 }

        /// Posición estimada ahora mismo a partir del último dato publicado por la app.
        var currentElapsed: Double {
            let extra = isPlaying ? Date().timeIntervalSince(timestamp) * rate : 0
            let value = elapsed + max(0, extra)
            return duration > 0 ? min(value, duration) : value
        }
    }

    enum Command: Int {
        case play = 0, pause = 1, next = 4, previous = 5
    }

    /// Se llama en el hilo principal. `nil` = no hay nada sonando fuera de Música.
    var onChange: ((Info?) -> Void)?

    private var process: Process?
    private var buffer = Data()
    private var stopped = false

    private static let osascript = URL(fileURLWithPath: "/usr/bin/osascript")
    private static let preamble = """
        ObjC.import("Foundation");
        $.NSBundle.bundleWithPath("/System/Library/PrivateFrameworks/MediaRemote.framework").load;

        """

    // MARK: - Lectura

    /// Consulta cada segundo mientras suena algo y cada tres si no, y solo escribe una línea
    /// cuando el contenido cambia. Se cierra solo si el widget desaparece.
    private static let monitorScript = preamble + """
        ObjC.bindFunction("getppid", ["int", []]);
        const R = $.NSClassFromString("MRNowPlayingRequest");
        const out = $.NSFileHandle.fileHandleWithStandardOutput;
        const P = "kMRMediaRemoteNowPlayingInfo";
        function emit(o) { out.writeData($(JSON.stringify(o) + "\\n").dataUsingEncoding($.NSUTF8StringEncoding)); }
        function str(i, k) { try { const v = i.valueForKey(P + k); return v.isNil() ? "" : String(ObjC.unwrap(v)); } catch (e) { return ""; } }
        function num(i, k) { try { const v = ObjC.unwrap(i.valueForKey(P + k)); return typeof v === "number" ? v : 0; } catch (e) { return 0; } }
        let lastKey = null;
        while (true) {
          if ($.getppid() === 1) break;
          let o = { none: true };
          try {
            const client = R.localNowPlayingPlayerPath.client;
            let app = "";
            try { app = ObjC.unwrap(client.parentApplicationBundleIdentifier) || ""; } catch (e) {}
            if (!app) app = ObjC.unwrap(client.bundleIdentifier) || "";
            const i = R.localNowPlayingItem.nowPlayingInfo;
            const title = str(i, "Title");
            if (app && app !== "com.apple.Music" && title) {
              let ts = 0;
              try { ts = ObjC.unwrap(i.valueForKey(P + "Timestamp")).getTime() / 1000; } catch (e) {}
              o = { app: app, title: title, artist: str(i, "Artist"), album: str(i, "Album"),
                    dur: num(i, "Duration"), elapsed: num(i, "ElapsedTime"), ts: ts, rate: num(i, "PlaybackRate") };
            }
          } catch (e) {}
          const key = JSON.stringify(o);
          if (key !== lastKey) { lastKey = key; emit(o); }
          delay(o.rate > 0 ? 1 : 3);
        }
        """

    func start() {
        stopped = false
        launch()
    }

    func stop() {
        stopped = true
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
    }

    private func launch() {
        guard !stopped, FileManager.default.isExecutableFile(atPath: Self.osascript.path) else { return }
        let p = Process()
        p.executableURL = Self.osascript
        p.arguments = ["-l", "JavaScript", "-e", Self.monitorScript]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.consume(data) }
        }
        p.terminationHandler = { [weak self] _ in
            // Si se cae, se reintenta con calma; si la vía ya no existe, no se insiste en bucle.
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                guard let self, !self.stopped else { return }
                self.onChange?(nil)
                self.launch()
            }
        }
        do {
            try p.run()
            process = p
        } catch {
            process = nil
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            onChange?(Self.parse(json))
        }
    }

    private static func parse(_ json: [String: Any]) -> Info? {
        guard json["none"] == nil,
              let app = json["app"] as? String,
              let title = json["title"] as? String else { return nil }
        let ts = (json["ts"] as? Double) ?? 0
        return Info(
            bundleID: app,
            title: title,
            artist: (json["artist"] as? String) ?? "",
            album: (json["album"] as? String) ?? "",
            duration: (json["dur"] as? Double) ?? 0,
            elapsed: (json["elapsed"] as? Double) ?? 0,
            timestamp: ts > 0 ? Date(timeIntervalSince1970: ts) : Date(),
            rate: (json["rate"] as? Double) ?? 0
        )
    }

    // MARK: - Órdenes

    static func send(_ command: Command) {
        runOnce("""
            ObjC.bindFunction("MRMediaRemoteSendCommand", ["bool", ["int", "id"]]);
            $.MRMediaRemoteSendCommand(\(command.rawValue), $());
            delay(1);
            """)
    }

    static func seek(to seconds: Double) {
        let value = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), max(0, seconds))
        runOnce("""
            ObjC.bindFunction("MRMediaRemoteSetElapsedTime", ["void", ["double"]]);
            $.MRMediaRemoteSetElapsedTime(\(value));
            delay(1);
            """)
    }

    /// La orden viaja de forma asíncrona: si el proceso termina nada más pedirla, se pierde
    /// por el camino. Por eso cada guion espera un segundo antes de salir.
    private static func runOnce(_ body: String) {
        let p = Process()
        p.executableURL = osascript
        p.arguments = ["-l", "JavaScript", "-e", preamble + body]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    // MARK: - Miniatura

    private static let perl = URL(fileURLWithPath: "/usr/bin/perl")
    private static let perlLoader = """
        use DynaLoader;
        my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or exit 5;
        my $sym = DynaLoader::dl_find_symbol($lib, "mw_artwork") or exit 6;
        DynaLoader::dl_install_xsub("main::mw_artwork", $sym);
        &main::mw_artwork();
        """

    /// Pide la miniatura de lo que suena (la del vídeo, la del disco…). Devuelve `nil` si la
    /// app no ha publicado ninguna o si esta vía no está disponible. Ver `NowPlayingAdapter`.
    static func fetchArtwork(_ completion: @escaping (NSImage?) -> Void) {
        guard let adapter = Bundle.main.privateFrameworksURL?
                .appendingPathComponent("libNowPlayingAdapter.dylib"),
              FileManager.default.fileExists(atPath: adapter.path),
              FileManager.default.isExecutableFile(atPath: perl.path)
        else { completion(nil); return }

        let p = Process()
        p.executableURL = perl
        p.arguments = ["-e", perlLoader, adapter.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        DispatchQueue.global(qos: .userInitiated).async {
            var image: NSImage?
            do {
                try p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if p.terminationStatus == 0, !data.isEmpty { image = NSImage(data: data) }
            } catch {}
            DispatchQueue.main.async { completion(image) }
        }
    }

    // MARK: - Datos de la app de origen

    static func appName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return "" }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func appIcon(for bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
