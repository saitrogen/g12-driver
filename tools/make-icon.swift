// Draws Resources/AppIcon.icns. Run: swift tools/make-icon.swift
import AppKit
let dir = FileManager.default.temporaryDirectory.appending(path: "G12-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }

func draw() { // 1024 x 1024
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.16, green: 0.42, blue: 0.86, alpha: 1), ending: NSColor(srgbRed: 0.07, green: 0.16, blue: 0.42, alpha: 1))!.draw(in: plate, angle: -90)
    // Tablet with its row of buttons
    NSColor(white: 1, alpha: 0.95).setFill()
    NSBezierPath(roundedRect: NSRect(x: 200, y: 290, width: 624, height: 420), xRadius: 48, yRadius: 48).fill()
    NSColor(srgbRed: 0.10, green: 0.24, blue: 0.56, alpha: 1).setFill()
    for i in 0..<5 { NSBezierPath(roundedRect: NSRect(x: 236, y: 338 + i * 70, width: 40, height: 44), xRadius: 12, yRadius: 12).fill() }
    // Written line
    let line = NSBezierPath(); line.lineWidth = 24; line.lineCapStyle = .round
    line.move(to: NSPoint(x: 350, y: 420))
    line.curve(to: NSPoint(x: 480, y: 440), controlPoint1: NSPoint(x: 400, y: 600), controlPoint2: NSPoint(x: 430, y: 330))
    line.curve(to: NSPoint(x: 592, y: 412), controlPoint1: NSPoint(x: 530, y: 550), controlPoint2: NSPoint(x: 540, y: 380))
    NSColor(srgbRed: 0.16, green: 0.42, blue: 0.86, alpha: 1).setStroke(); line.stroke()
    // Pen, drawn upright with the tip at 0,0
    let t = NSAffineTransform(); t.translateX(by: 600, yBy: 408); t.rotate(byDegrees: -38); t.concat()
    NSColor(srgbRed: 0.10, green: 0.11, blue: 0.15, alpha: 1).setFill()
    let tip = NSBezierPath(); tip.move(to: .zero); tip.line(to: NSPoint(x: -36, y: 100)); tip.line(to: NSPoint(x: 36, y: 100)); tip.close(); tip.fill()
    NSColor(srgbRed: 1, green: 0.74, blue: 0.20, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: -36, y: 96, width: 72, height: 380), xRadius: 20, yRadius: 20).fill()
    NSColor(srgbRed: 0.10, green: 0.11, blue: 0.15, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: -14, y: 150, width: 28, height: 100), xRadius: 14, yRadius: 14).fill()
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
        draw()
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}
let p = Process(); p.executableURL = URL(filePath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", dir.path, "-o", "Resources/AppIcon.icns"]
try p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Resources/AppIcon.icns" : "iconutil failed")
