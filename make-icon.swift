// Draws the app icon: a file in hand, with "trash" and "keep" fanned out behind it.
import AppKit
let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let cg = NSGraphicsContext.current!.cgContext
func rgb(_ h: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(deviceRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func shadow(_ y: CGFloat, _ blur: CGFloat, _ a: CGFloat) { cg.setShadow(offset: .init(width: 0, height: y), blur: blur, color: rgb(0, a).cgColor) }

// Tile, on Apple's 824-in-1024 grid
let tile = NSBezierPath(roundedRect: .init(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
cg.saveGState(); shadow(-12, 26, 0.35); rgb(0x1B2433).setFill(); tile.fill(); cg.restoreGState()
NSGradient(colors: [rgb(0x141B28), rgb(0x34435C)])!.draw(in: tile, angle: 90)
cg.saveGState(); tile.addClip()
NSGradient(colors: [rgb(0x8FB4E8, 0.30), rgb(0x8FB4E8, 0)])!.draw(fromCenter: .init(x: 512, y: 560), radius: 0, toCenter: .init(x: 512, y: 560), radius: 480, options: [])
rgb(0xFFFFFF, 0.16).setStroke(); tile.lineWidth = 5; tile.stroke()
cg.restoreGState()

/// Cards share one pivot below the tile's centre, like a hand of cards.
func card(_ degrees: CGFloat, _ draw: (NSRect) -> Void) {
    cg.saveGState(); cg.translateBy(x: 512, y: 228); cg.rotate(by: degrees * .pi / 180)
    draw(NSRect(x: -160, y: 65, width: 320, height: 440)); cg.restoreGState()
}
func side(_ degrees: CGFloat, _ top: Int, _ bottom: Int, mark: (CGPoint) -> NSBezierPath) {
    card(degrees) { r in
        let p = NSBezierPath(roundedRect: r, xRadius: 46, yRadius: 46)
        cg.saveGState(); shadow(-10, 28, 0.40); rgb(bottom).setFill(); p.fill(); cg.restoreGState()
        NSGradient(colors: [rgb(bottom), rgb(top)])!.draw(in: p, angle: 90)
        // The mark sits in the outer top corner, the part the file in front leaves visible.
        cg.translateBy(x: degrees > 0 ? r.minX + 84 : r.maxX - 84, y: r.maxY - 88)
        cg.rotate(by: -degrees * 0.75 * .pi / 180)   // nearly upright, so it reads at small sizes
        let m = mark(.zero)
        m.lineWidth = 34; m.lineCapStyle = .round; m.lineJoinStyle = .round; NSColor.white.setStroke(); m.stroke()
    }
}
side(27, 0xFF6B5E, 0xD93A32) { c in
    let p = NSBezierPath(), d: CGFloat = 35
    p.move(to: .init(x: c.x - d, y: c.y - d)); p.line(to: .init(x: c.x + d, y: c.y + d))
    p.move(to: .init(x: c.x - d, y: c.y + d)); p.line(to: .init(x: c.x + d, y: c.y - d)); return p
}
side(-27, 0x4AD28A, 0x1E9E5C) { c in
    let p = NSBezierPath()
    p.move(to: .init(x: c.x - 44, y: c.y - 2)); p.line(to: .init(x: c.x - 12, y: c.y - 36)); p.line(to: .init(x: c.x + 44, y: c.y + 34)); return p
}
card(0) { r in
    let k: CGFloat = 96, q: CGFloat = 46   // folded corner, corner radius
    let p = NSBezierPath()
    p.move(to: .init(x: r.minX + q, y: r.minY))
    p.appendArc(from: .init(x: r.maxX, y: r.minY), to: .init(x: r.maxX, y: r.maxY), radius: q)
    p.line(to: .init(x: r.maxX, y: r.maxY - k)); p.line(to: .init(x: r.maxX - k, y: r.maxY))
    p.appendArc(from: .init(x: r.minX, y: r.maxY), to: .init(x: r.minX, y: r.minY), radius: q)
    p.appendArc(from: .init(x: r.minX, y: r.minY), to: .init(x: r.maxX, y: r.minY), radius: q); p.close()
    cg.saveGState(); shadow(-12, 40, 0.50); NSColor.white.setFill(); p.fill(); cg.restoreGState()
    NSGradient(colors: [rgb(0xE4EAF3), rgb(0xFFFFFF)])!.draw(in: p, angle: 90)
    let f = NSBezierPath(), c = CGPoint(x: r.maxX - k, y: r.maxY - k)
    f.move(to: .init(x: r.maxX - k, y: r.maxY)); f.appendArc(from: c, to: .init(x: r.maxX, y: c.y), radius: 22)
    f.line(to: .init(x: r.maxX, y: c.y)); f.close(); rgb(0xB9C6DA).setFill(); f.fill()
    rgb(0xA9B8CF).setFill()
    for (n, w) in [CGFloat(224), 224, 140].enumerated() {
        NSBezierPath(roundedRect: .init(x: r.minX + 48, y: r.minY + 212 - CGFloat(n) * 68, width: w, height: 30), xRadius: 15, yRadius: 15).fill()
    }
}
NSGraphicsContext.current!.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
