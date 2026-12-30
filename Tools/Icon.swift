import AppKit
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

func render(_ size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(size)/1024
    context.cgContext.scaleBy(x: scale, y: scale)
    let base = NSBezierPath(roundedRect: CGRect(x: 100,y: 100,width: 824,height: 824), xRadius: 184, yRadius: 184)
    let top = NSColor(srgbRed: 0.18, green: 0.26, blue: 0.37, alpha: 1)
    let bottom = NSColor(srgbRed: 0.035, green: 0.06, blue: 0.13, alpha: 1)
    NSGradient(starting: bottom, ending: top)!.draw(in: base, angle: 75)
    NSColor.white.withAlphaComponent(0.17).setStroke()
    base.lineWidth = 5
    base.stroke()
    NSGraphicsContext.saveGraphicsState()
    base.addClip()
    NSGradient(starting: NSColor.systemTeal.withAlphaComponent(0.25),ending: NSColor.clear)!
        .draw(fromCenter:CGPoint(x:710,y:810),radius:0,toCenter:CGPoint(x:710,y:810),radius:510,options:[])
    NSGraphicsContext.restoreGraphicsState()
    for i in 0...4 {
        let tick = NSBezierPath()
        let y = 430 + CGFloat(i)*66
        tick.move(to:CGPoint(x:486,y:y)); tick.line(to:CGPoint(x:i%2 == 0 ? 539 : 518,y:y))
        tick.lineWidth = 12; tick.lineCapStyle = .round
        NSColor.white.withAlphaComponent(0.50).setStroke()
        tick.stroke()
    }
    func stem(_ x: CGFloat,_ y: CGFloat,_ width: CGFloat,_ color: NSColor) {
        let line = NSBezierPath()
        line.move(to: CGPoint(x: x, y: 360))
        line.line(to: CGPoint(x: x, y: y))
        line.lineCapStyle = .round
        line.lineWidth = width
        color.setStroke()
        line.stroke()
    }
    let amber = NSColor(srgbRed: 1, green: 0.63, blue: 0.16, alpha: 1)
    let ice = NSColor(srgbRed: 0.17, green: 0.9, blue: 0.91, alpha: 1)
    for (x, height, color) in [(CGFloat(372), CGFloat(707), amber),(CGFloat(652),CGFloat(598),ice)] {
        stem(x,height,162,.white)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: x-118,y: 240,width: 236,height: 236)).fill()
        stem(x,height-34,67,color)
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: x-72,y: 286,width: 144,height: 144)).fill()
        NSColor.white.withAlphaComponent(0.65).setFill()
        NSBezierPath(ovalIn:CGRect(x:x-42,y:378,width:23,height:23)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}
for points in [16,32,128,256,512] {
    for scale in 1...2 {
        let filename = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try render(points*scale).write(to: folder.appendingPathComponent(filename))
    }
}
