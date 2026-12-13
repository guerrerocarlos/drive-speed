import AppKit

// Draw in a 1024-point, bottom-left-origin coordinate system.
func drawIcon() {
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                             xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 24
    shadow.set()
    NSColor.black.setFill()
    plate.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 0.24, green: 0.28, blue: 0.36, alpha: 1),
               ending: NSColor(srgbRed: 0.035, green: 0.055, blue: 0.105, alpha: 1))!
        .draw(in: plate, angle: -90)
    plate.lineWidth = 5
    NSColor.white.withAlphaComponent(0.22).setStroke()
    plate.stroke()

    let center = NSPoint(x: 512, y: 464)
    func point(_ degrees: Double, _ radius: Double) -> NSPoint {
        let angle = degrees * .pi / 180
        return NSPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }
    for i in 0...24 {
        let tick = NSBezierPath()
        let angle = Double(210 - i * 10)
        tick.move(to: point(angle, 276))
        tick.line(to: point(angle, i.isMultiple(of: 3) ? 208 : 246))
        tick.lineWidth = i.isMultiple(of: 3) ? 22 : 12
        tick.lineCapStyle = .round
        NSColor.white.withAlphaComponent(0.85).setStroke()
        tick.stroke()
    }
    for i in 0...240 {
        let f = Double(i) / 240
        let arc = NSBezierPath()
        arc.move(to: point(210 - 240 * f, 330))
        arc.line(to: point(209 - 240 * f, 330))
        arc.lineWidth = 57
        arc.lineCapStyle = .round
        let colors = [NSColor.systemBlue, .systemMint, .systemYellow, .systemOrange]
        let j = min(Int(f * 3), 2)
        colors[j].blended(withFraction: f * 3 - Double(j), of: colors[j + 1])!.setStroke()
        arc.stroke()
    }
    NSColor.white.setFill()
    let needle = NSBezierPath()
    needle.move(to: point(130, 46))
    needle.line(to: point(40, 262))
    needle.line(to: point(-50, 46))
    needle.fill()
    NSBezierPath(ovalIn: NSRect(x: 450, y: 402, width: 124, height: 124)).fill()
    NSColor(calibratedWhite: 0.16, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 485, y: 437, width: 54, height: 54)).fill()
}

for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let factor = CGFloat(pixels) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        drawIcon()
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(file))
    }
}
