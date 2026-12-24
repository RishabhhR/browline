// Draws the app icon: swift scripts/icon.swift <folder.iconset>
import AppKit
let out = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let px = points * scale, s = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s), xRadius: r * s, yRadius: r * s)
    }
    let tile = box(100, 100, 824, 824, 186)
    NSGradient(starting: NSColor(red: 0.98, green: 0.72, blue: 0.42, alpha: 1), ending: NSColor(red: 0.86, green: 0.33, blue: 0.29, alpha: 1))!.draw(in: tile, angle: -90)
    tile.addClip()
    NSColor.black.setFill()
    box(252, 560, 520, 420, 84).fill()
    NSColor.white.withAlphaComponent(0.92).setFill()
    box(324, 742, 376, 40, 20).fill()
    NSColor.white.withAlphaComponent(0.5).setFill()
    box(324, 654, 240, 40, 20).fill()
    try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
