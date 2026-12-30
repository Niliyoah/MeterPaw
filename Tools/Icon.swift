import AppKit

func render(_ size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(size) / 1024
    let cg = context.cgContext
    cg.translateBy(x: 0, y: CGFloat(size))
    cg.scaleBy(x: scale, y: -scale)
    let tile = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 187, yRadius: 187)
    let top = NSColor(srgbRed: 0x20/255.0, green: 0x3F/255.0, blue: 0x49/255.0, alpha: 1)
    let bottom = NSColor(srgbRed: 0x11/255.0, green: 0x29/255.0, blue: 0x32/255.0, alpha: 1)
    let shadow = NSColor(srgbRed: 0x13/255.0, green: 0x21/255.0, blue: 0x34/255.0, alpha: 0.18)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -9 * scale), blur: 18 * scale, color: shadow.cgColor)
    bottom.setFill()
    tile.fill()
    cg.restoreGState()
    NSGradient(starting: top, ending: bottom)!.draw(in: tile, angle: 77)
    tile.lineWidth = 2
    NSColor.white.withAlphaComponent(0.19).setStroke()
    tile.stroke()
    PawMark.draw(in: cg, monochrome: false)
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
