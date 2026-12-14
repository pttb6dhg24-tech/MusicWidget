import AppKit

/// Consulta qué tipo de espacio (escritorio normal o app a pantalla completa) se está
/// mostrando. macOS no lo expone de forma pública; se pregunta al servidor de ventanas.
/// Si esas funciones dejaran de existir, la respuesta es simplemente «no».
enum Spaces {
    private typealias ConnectionFn = @convention(c) () -> Int32
    private typealias ManagedSpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static let functions: (ConnectionFn, ManagedSpacesFn)? = {
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let conn = dlsym(handle, "CGSMainConnectionID"),
              let spaces = dlsym(handle, "CGSCopyManagedDisplaySpaces") else { return nil }
        return (unsafeBitCast(conn, to: ConnectionFn.self), unsafeBitCast(spaces, to: ManagedSpacesFn.self))
    }()

    private static let fullScreenType = 4

    /// Verdadero si la pantalla indicada está mostrando una app a pantalla completa.
    static func isFullScreenActive(on screen: NSScreen?) -> Bool {
        guard let (connection, managedSpaces) = functions,
              let displays = managedSpaces(connection())?.takeRetainedValue() as? [[String: Any]]
        else { return false }

        let wanted = screen.flatMap(uuid(of:))
        // Con «Las pantallas tienen espacios separados» desactivado solo hay una entrada, "Main".
        let entry = displays.first { ($0["Display Identifier"] as? String) == wanted } ?? displays.first
        let current = entry?["Current Space"] as? [String: Any]
        return (current?["type"] as? Int) == fullScreenType
    }

    private static func uuid(of screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
