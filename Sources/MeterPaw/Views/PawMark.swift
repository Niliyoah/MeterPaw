import AppKit

/// A paw whose toes double as dial marks. Coordinates run down from the top of a 1024-unit canvas.
enum PawMark {
    static func draw(in context: CGContext, monochrome: Bool) {
        // Isolate the cutout so the tile or menu bar behind it stays intact.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        let mint = NSColor(srgbRed: 0x87/255.0, green: 0xF0/255.0, blue: 0xD0/255.0, alpha: 1)
        let amber = NSColor(srgbRed: 1, green: 0xB2/255.0, blue: 0x65/255.0, alpha: 1)
        let primary: NSColor = monochrome ? .black : mint
        for degrees: CGFloat in [-56, -18, 18, 56] {
            let angle = degrees * .pi / 180
            let toe = NSBezierPath(roundedRect: CGRect(x: -59.5, y: -82, width: 119, height: 164),
                                   xRadius: 59.5, yRadius: 59.5)
            var transform = AffineTransform()
            transform.translate(x: 512 + 310 * sin(angle), y: 633 - 310 * cos(angle))
            transform.rotate(byDegrees: degrees)
            toe.transform(using: transform)
            (degrees == 18 && !monochrome ? amber : primary).setFill()
            toe.fill()
        }

        let pad = NSBezierPath()
        pad.move(to: CGPoint(x: 512, y: 478))
        pad.curve(to: CGPoint(x: 315, y: 627), controlPoint1: CGPoint(x: 405, y: 478), controlPoint2: CGPoint(x: 390, y: 534))
        pad.curve(to: CGPoint(x: 411, y: 796), controlPoint1: CGPoint(x: 239, y: 722), controlPoint2: CGPoint(x: 287, y: 825))
        pad.curve(to: CGPoint(x: 613, y: 796), controlPoint1: CGPoint(x: 483, y: 779), controlPoint2: CGPoint(x: 541, y: 779))
        pad.curve(to: CGPoint(x: 709, y: 627), controlPoint1: CGPoint(x: 737, y: 825), controlPoint2: CGPoint(x: 785, y: 722))
        pad.curve(to: CGPoint(x: 512, y: 478), controlPoint1: CGPoint(x: 634, y: 534), controlPoint2: CGPoint(x: 619, y: 478))
        primary.setFill()
        pad.fill()

        func hub(radius: CGFloat) -> NSBezierPath {
            NSBezierPath(ovalIn: CGRect(x: 512-radius, y: 655-radius, width: 2*radius, height: 2*radius))
        }
        let cut = NSBezierPath()
        cut.move(to: CGPoint(x: 459, y: 639))
        cut.line(to: CGPoint(x: 568, y: 433))
        cut.line(to: CGPoint(x: 600, y: 445))
        cut.line(to: CGPoint(x: 565, y: 670))
        cut.close()
        context.saveGState()
        context.setBlendMode(.clear)
        cut.fill()
        hub(radius: 70).fill()
        context.restoreGState()

        // At menu bar size the negative space alone forms the needle.
        guard !monochrome else { return }
        amber.setFill()
        let needle = NSBezierPath()
        needle.move(to: CGPoint(x: 483, y: 639))
        needle.line(to: CGPoint(x: 588, y: 442))
        needle.line(to: CGPoint(x: 543, y: 658))
        needle.close()
        needle.fill()
        hub(radius: 37).fill()
    }

    @MainActor static let template: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: bounds.minX, y: bounds.maxY)
            context.scaleBy(x: bounds.width / 720, y: -bounds.height / 720)
            context.translateBy(x: -152, y: -152)
            draw(in: context, monochrome: true)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "MeterPaw"
        return image
    }()
}
