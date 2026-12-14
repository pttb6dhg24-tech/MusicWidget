// Dibuja el icono de la app y lo guarda como PNG de 1024 px.
// Uso: swift Support/make-icon.swift salida.png   (lo llama Support/make-icon.sh)
import AppKit

let side: CGFloat = 1024
guard CommandLine.arguments.count > 1 else {
    FileHandle.standardError.write("Falta la ruta de salida\n".data(using: .utf8)!)
    exit(1)
}

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func rounded(_ rect: NSRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

// Base: la forma estándar de icono de macOS (824 px centrados en un lienzo de 1024).
let base = NSRect(x: 100, y: 100, width: 824, height: 824)
let basePath = rounded(base, 186)

NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
NSColor.black.setFill()
basePath.fill()
NSGraphicsContext.restoreGraphicsState()

NSGradient(colors: [
    NSColor(calibratedRed: 0.24, green: 0.24, blue: 0.27, alpha: 1),
    NSColor(calibratedRed: 0.09, green: 0.09, blue: 0.11, alpha: 1),
])!.draw(in: basePath, angle: -90)

// Carátula
let art = NSRect(x: 190, y: 574, width: 260, height: 260)
let artPath = rounded(art, 46)
NSGradient(colors: [
    NSColor(calibratedRed: 1.00, green: 0.36, blue: 0.42, alpha: 1),
    NSColor(calibratedRed: 0.93, green: 0.14, blue: 0.33, alpha: 1),
])!.draw(in: artPath, angle: -60)

let config = NSImage.SymbolConfiguration(pointSize: 150, weight: .bold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
if let note = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let s = note.size
    note.draw(in: NSRect(x: art.midX - s.width / 2, y: art.midY - s.height / 2, width: s.width, height: s.height))
}

// Título y subtítulo
NSColor.white.withAlphaComponent(0.95).setFill()
rounded(NSRect(x: 492, y: 730, width: 330, height: 46), 23).fill()
NSColor.white.withAlphaComponent(0.45).setFill()
rounded(NSRect(x: 492, y: 648, width: 230, height: 38), 19).fill()

// Barra de progreso
NSColor.white.withAlphaComponent(0.22).setFill()
rounded(NSRect(x: 190, y: 478, width: 644, height: 26), 13).fill()
NSColor.white.withAlphaComponent(0.92).setFill()
rounded(NSRect(x: 190, y: 478, width: 400, height: 26), 13).fill()

// Controles
func symbol(_ name: String, size: CGFloat, centerX: CGFloat, centerY: CGFloat) {
    let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(cfg) else { return }
    let s = img.size
    img.draw(in: NSRect(x: centerX - s.width / 2, y: centerY - s.height / 2, width: s.width, height: s.height))
}
symbol("backward.fill", size: 96, centerX: 322, centerY: 318)
symbol("play.fill", size: 150, centerX: 520, centerY: 318)
symbol("forward.fill", size: 96, centerX: 702, centerY: 318)

NSGraphicsContext.current?.flushGraphics()
try rep.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
