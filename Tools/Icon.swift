import AppKit
import Foundation

func color(_ c: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((c >> 16) & 255) / 255, green: CGFloat((c >> 8) & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: a)
}
func draw(_ side: Int, _ path: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    let scale = CGFloat(side) / 1024
    g.cgContext.scaleBy(x: scale, y: scale)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 24 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -14 * scale)
    shadow.shadowColor = color(0x080c13, 0.4)
    shadow.set()
    color(0x101b2b).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0x304863), ending: color(0x091321))!.draw(in: tile, angle: -60)
    color(0xaccfee, 0.3).setStroke()
    tile.lineWidth = 6
    tile.stroke()
    for i in 0...4 {
        let grid = NSBezierPath()
        let p = CGFloat(252 + 130 * i)
        grid.move(to: NSPoint(x: 190, y: p))
        grid.line(to: NSPoint(x: 834, y: p))
        grid.move(to: NSPoint(x: p, y: 190))
        grid.line(to: NSPoint(x: p, y: 834))
        grid.lineWidth = 4
        color(0xb7dcff, 0.10).setStroke()
        grid.stroke()
    }
    let pulse = NSBezierPath()
    pulse.move(to: NSPoint(x: 206, y: 471))
    for p in [(327,471),(432,731),(563,295),(668,559),(808,559)] {
        pulse.line(to: NSPoint(x: p.0, y: p.1))
    }
    pulse.lineCapStyle = .round
    pulse.lineJoinStyle = .round
    pulse.lineWidth = 100
    color(0x54cfef, 0.13).setStroke()
    pulse.stroke()
    pulse.lineWidth = 63
    color(0x64ebd3).setStroke()
    pulse.stroke()
    color(0xe1fff7).setFill()
    NSBezierPath(ovalIn: NSRect(x: 755, y: 506, width: 106, height: 106)).fill()
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

for size in [16, 32, 128, 256, 512] {
    try draw(size, "build/Monitor.iconset/icon_\(size)x\(size).png")
    try draw(size * 2, "build/Monitor.iconset/icon_\(size)x\(size)@2x.png")
}
