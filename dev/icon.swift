// Draws the app icon: `swift dev/icon.swift assets/icon.png`. build-app.sh turns it into .icns.
import AppKit

let size = 1024.0
let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
    // The standard macOS icon shape: an 824 pt rounded square centered on the canvas.
    let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
    NSColor(srgbRed: 0.12, green: 0.125, blue: 0.14, alpha: 1).setFill()
    NSBezierPath(roundedRect: plate, xRadius: 185, yRadius: 185).fill()

    // Sidebar: three session cards, the first one selected.
    for (i, alpha) in [0.9, 0.28, 0.28].enumerated() {
        NSColor(white: 1, alpha: alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: 190, y: 307 + Double(i) * 150, width: 190, height: 110), xRadius: 26, yRadius: 26).fill()
    }
    // Terminal: a prompt chevron and a cursor.
    let blue = NSColor(srgbRed: 0.35, green: 0.62, blue: 1.0, alpha: 1)
    let chevron = NSBezierPath()
    chevron.move(to: NSPoint(x: 480, y: 400))
    chevron.line(to: NSPoint(x: 590, y: 512))
    chevron.line(to: NSPoint(x: 480, y: 624))
    chevron.lineWidth = 58
    chevron.lineCapStyle = .round
    chevron.lineJoinStyle = .round
    blue.setStroke()
    chevron.stroke()
    NSColor(white: 1, alpha: 0.9).setFill()
    NSBezierPath(roundedRect: NSRect(x: 660, y: 596, width: 170, height: 56), xRadius: 28, yRadius: 28).fill()
    return true
}
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
                              hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
