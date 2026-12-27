import AppKit

// Draw every representation at its native pixel size.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
func ink(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
        let tile = NSBezierPath(roundedRect: NSRect(x: 99,y: 99,width: 826,height: 826), xRadius: 190,yRadius: 190)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0,height: -12), blur: 22,color: NSColor.black.withAlphaComponent(0.23).cgColor)
        ink(0x192F39).setFill()
        tile.fill()
        ctx.restoreGState()
        NSGradient(starting: ink(0x243F49),ending: ink(0x132832))!.draw(in: tile, angle: -90)
        ctx.translateBy(x: 512, y: 512)
        for color in [0xFAF7EC, 0x83D8BE] {
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x:-234,y:54))
            arrow.curve(to: NSPoint(x:-134,y:142),controlPoint1: NSPoint(x:-234,y:111),controlPoint2: NSPoint(x:-194,y:142))
            arrow.line(to: NSPoint(x:223,y:142))
            arrow.move(to: NSPoint(x:126,y:241))
            arrow.line(to: NSPoint(x:225,y:142))
            arrow.line(to: NSPoint(x:126,y:43))
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            arrow.lineWidth = n <= 32 ? 83 : 72
            ink(color).setStroke()
            arrow.stroke()
            ctx.rotate(by: .pi)
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png,properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
