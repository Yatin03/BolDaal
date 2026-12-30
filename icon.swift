// Usage: swift icon.swift && iconutil -c icns .build/AppIcon.iconset -o AppIcon.icns
import AppKit

let dir = URL(filePath: ".build/AppIcon.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

/// White waveform on a violet-to-teal tile, drawn on a 1024-point grid.
func png(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(size) / 1024
    let tile = NSBezierPath(
        roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
        xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(
        starting: NSColor(red: 0.36, green: 0.20, blue: 0.90, alpha: 1),
        ending: NSColor(red: 0.05, green: 0.70, blue: 0.75, alpha: 1))!.draw(in: tile, angle: -60)
    NSColor.white.setFill()
    for (i, height) in [180, 340, 520, 340, 180].enumerated() {
        let h = CGFloat(height)
        let bar = NSRect(x: (262 + CGFloat(i) * 110) * s, y: (512 - h / 2) * s, width: 60 * s, height: h * s)
        NSBezierPath(roundedRect: bar, xRadius: 30 * s, yRadius: 30 * s).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: dir.appending(path: "icon_\(size)x\(size).png"))
    try png(size * 2).write(to: dir.appending(path: "icon_\(size)x\(size)@2x.png"))
}
