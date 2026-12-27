import AppKit
// Draws the app icon, an own design with nothing from the game: icon.swift <out.iconset>
let out = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
let night = color(0.075, 0.035, 0.135), pink = color(1, 0.42, 0.66), orange = color(1, 0.72, 0.36)
for (size, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = size * scale, s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let box = NSRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.1, dy: s * 0.1), w = box.width
    NSBezierPath(roundedRect: box, xRadius: w * 0.225, yRadius: w * 0.225).addClip()
    NSGradient(colors: [night, color(0.33, 0.10, 0.42)])!.draw(in: box, angle: 90)
    // The sun, cut into stripes towards the horizon.
    let d = w * 0.74, sun = NSRect(x: box.midX - d / 2, y: box.midY - d / 2, width: d, height: d)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(ovalIn: sun).addClip()
    NSGradient(colors: [pink, orange])!.draw(in: sun, angle: 90)
    color(0.17, 0.06, 0.25).setFill()
    for (y, h) in [(0.08, 0.055), (0.19, 0.042), (0.29, 0.03)] { NSRect(x: sun.minX, y: sun.minY + d * y, width: d, height: d * h).fill() }
    NSGraphicsContext.restoreGraphicsState()
    // V and I as plain strokes.
    let ink = NSBezierPath()
    func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: box.minX + w * x, y: box.minY + w * y) }
    ink.move(to: at(0.27, 0.68)); ink.line(to: at(0.42, 0.36)); ink.line(to: at(0.57, 0.68))
    ink.move(to: at(0.71, 0.68)); ink.line(to: at(0.71, 0.36))
    ink.lineWidth = w * 0.095; ink.lineJoinStyle = .round; ink.lineCapStyle = .round
    night.setStroke(); ink.stroke()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
}
