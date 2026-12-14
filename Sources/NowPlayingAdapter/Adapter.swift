import Foundation

// Módulo mínimo que se carga dentro de /usr/bin/perl.
//
// La miniatura de «lo que suena» solo la entrega MediaRemote a través de una función con
// retrollamada, y solo a procesos firmados por Apple. El widget no lo es y osascript no sabe
// usar retrollamadas; perl sí está firmado por Apple y puede cargar esta biblioteca, así que
// el código de aquí se ejecuta dentro de él. Vuelca la imagen por la salida estándar y termina.

private typealias GetNowPlayingInfo =
    @convention(c) (DispatchQueue, @escaping ([String: Any]?) -> Void) -> Void

@_cdecl("mw_artwork")
public func mwArtwork() {
    let path = "/System/Library/PrivateFrameworks/MediaRemote.framework"
    guard let bundle = CFBundleCreate(kCFAllocatorDefault, NSURL(fileURLWithPath: path)),
          let pointer = CFBundleGetFunctionPointerForName(bundle, "MRMediaRemoteGetNowPlayingInfo" as CFString)
    else { exit(2) }

    let getInfo = unsafeBitCast(pointer, to: GetNowPlayingInfo.self)
    getInfo(DispatchQueue.main) { info in
        if let data = info?["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data, !data.isEmpty {
            FileHandle.standardOutput.write(data)
            exit(0)
        }
        exit(3) // no hay imagen (todavía)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exit(4) }
    CFRunLoopRun()
}
