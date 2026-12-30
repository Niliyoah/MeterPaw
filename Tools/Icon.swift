import AppKit

func render(_ size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(size)/1024
    context.cgContext.scaleBy(x: scale, y: scale)
    func color(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16)/255, green: CGFloat(rgb >> 8 & 255)/255,
                blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
    func paint(_ path: NSBezierPath, top: Int, bottom: Int) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
        shadow.shadowBlurRadius = 18 * scale
        shadow.shadowOffset = CGSize(width:0, height:-10 * scale)
        shadow.set()
        color(bottom).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting:color(bottom), ending:color(top))!.draw(in:path, angle:78)
        path.lineWidth = 4
        NSColor.white.withAlphaComponent(0.18).setStroke()
        path.stroke()
    }
    let base = NSBezierPath(roundedRect:CGRect(x:100, y:100, width:824, height:824),
                            xRadius:186, yRadius:186)
    paint(base, top:0x293F52, bottom:0x0A1324)

    let (toes, pad) = WolfPaw.paths()
    for part in toes { paint(part, top:0xA4FFDF, bottom:0x32D6BE) }
    paint(pad, top:0xA5FFDF, bottom:0x24CCB5)
    context.cgContext.translateBy(x:0, y:-40)

    let dial = NSBezierPath()
    let center = CGPoint(x:512, y:331)
    dial.appendArc(withCenter:center, radius:161, startAngle:180, endAngle:0, clockwise:true)
    dial.lineCapStyle = .round
    dial.lineWidth = size < 48 ? 48 : 36
    color(0x112237).setStroke()
    dial.stroke()
    if size >= 64 {
        for angle in [CGFloat(45),90,135] {
            func point(_ radius: CGFloat) -> CGPoint {
                CGPoint(x:512 + radius*cos(angle * .pi/180), y:331 + radius*sin(angle * .pi/180))
            }
            let tick = NSBezierPath()
            tick.move(to:point(127))
            tick.line(to:point(152))
            tick.lineWidth = 14
            tick.lineCapStyle = .round
            tick.stroke()
        }
    }
    let needle = NSBezierPath()
    needle.move(to:CGPoint(x:486,y:356))
    needle.line(to:CGPoint(x:636,y:446))
    needle.line(to:CGPoint(x:536,y:303))
    needle.close()
    needle.lineJoinStyle = .round
    needle.lineWidth = 16
    needle.stroke()
    color(0xFF872F).setFill()
    needle.fill()
    let hub = NSBezierPath(ovalIn:CGRect(x:463,y:282,width:98,height:98))
    color(0x112237).setFill()
    hub.fill()
    color(0xFFAD4C).setFill()
    NSBezierPath(ovalIn:CGRect(x:486,y:305,width:52,height:52)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

@main
enum IconGenerator {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for points in [16,32,128,256,512] {
            for scale in 1...2 {
                let filename = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
                try render(points*scale).write(to: folder.appendingPathComponent(filename))
            }
        }
    }
}
