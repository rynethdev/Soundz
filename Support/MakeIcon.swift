import AppKit

let destination = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: destination, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSImage(size: NSSize(width: pixels, height: pixels))
        image.lockFocus()
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(pixels) / 1024)
        transform.concat()
        let path = NSBezierPath(roundedRect: NSRect(x: 38, y: 38, width: 948, height: 948), xRadius: 218, yRadius: 218)
        NSGradient(starting: NSColor(calibratedRed: 0.82, green: 0.94, blue: 0.62, alpha: 1),
                   ending: NSColor(calibratedRed: 0.57, green: 0.73, blue: 0.38, alpha: 1))!
            .draw(in: path, angle: -70)
        NSColor(calibratedRed: 0.12, green: 0.17, blue: 0.1, alpha: 1).setStroke()
        let bars: [(CGFloat, CGFloat)] = [(290, 160), (400, 320), (510, 460), (620, 290), (730, 130)]
        for (x, height) in bars {
            let line = NSBezierPath()
            line.lineCapStyle = .round
            line.lineWidth = 49
            line.move(to: NSPoint(x: x, y: 512 - height / 2))
            line.line(to: NSPoint(x: x, y: 512 + height / 2))
            line.stroke()
        }
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let data = bitmap.representation(using: .png, properties: [:])!
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try data.write(to: URL(fileURLWithPath: destination).appendingPathComponent(name))
    }
}
