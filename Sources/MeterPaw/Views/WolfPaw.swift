import AppKit

/// Shared outline for the full-color app icon and the template menu bar item.
enum WolfPaw {
    static func paths() -> (toes: [NSBezierPath], pad: NSBezierPath) {
        var toes = [NSBezierPath]()
        // Paired, tapered toes and distinct claw marks form the wolf track.
        for sign: CGFloat in [-1, 1] {
            for inner in [false, true] {
                let toe = NSBezierPath()
                toe.move(to:CGPoint(x:0,y:90))
                toe.curve(to:CGPoint(x:0,y:-90),controlPoint1:CGPoint(x:60,y:90),controlPoint2:CGPoint(x:103,y:-90))
                toe.curve(to:CGPoint(x:0,y:90),controlPoint1:CGPoint(x:-98,y:-90),controlPoint2:CGPoint(x:-62,y:90))
                let claw = NSBezierPath()
                claw.move(to:CGPoint(x:-32,y:115))
                claw.curve(to:CGPoint(x:0,y:202),controlPoint1:CGPoint(x:-33,y:146),controlPoint2:CGPoint(x:-20,y:181))
                claw.curve(to:CGPoint(x:32,y:115),controlPoint1:CGPoint(x:20,y:180),controlPoint2:CGPoint(x:34,y:143))
                claw.curve(to:CGPoint(x:-32,y:115),controlPoint1:CGPoint(x:10,y:123),controlPoint2:CGPoint(x:-8,y:123))
                var transform = AffineTransform()
                transform.translate(x:512 + sign * (inner ? 84 : 239), y:inner ? 679 : 550)
                transform.rotate(byDegrees:sign * (inner ? 5 : 13))
                if !inner { transform.scale(0.9) }
                for part in [toe, claw] {
                    part.transform(using:transform)
                    toes.append(part)
                }
            }
        }
        let pad = NSBezierPath()
        pad.move(to:CGPoint(x:512,y:600))
        pad.curve(to:CGPoint(x:309,y:404),controlPoint1:CGPoint(x:391,y:600),controlPoint2:CGPoint(x:383,y:496))
        pad.curve(to:CGPoint(x:397,y:217),controlPoint1:CGPoint(x:189,y:323),controlPoint2:CGPoint(x:254,y:177))
        pad.curve(to:CGPoint(x:627,y:217),controlPoint1:CGPoint(x:493,y:246),controlPoint2:CGPoint(x:531,y:246))
        pad.curve(to:CGPoint(x:715,y:404),controlPoint1:CGPoint(x:770,y:177),controlPoint2:CGPoint(x:835,y:323))
        pad.curve(to:CGPoint(x:512,y:600),controlPoint1:CGPoint(x:641,y:496),controlPoint2:CGPoint(x:633,y:600))
        pad.close()
        pad.transform(using:AffineTransform(translationByX:0, byY:-40))
        return (toes, pad)
    }

    @MainActor static let template: NSImage = {
        let image = NSImage(size:NSSize(width:18,height:18), flipped:false) { bounds in
            let context = NSGraphicsContext.current!.cgContext
            context.saveGState()
            defer { context.restoreGState() }
            context.scaleBy(x:bounds.width/800,y:bounds.height/800)
            context.translateBy(x:-112,y:-124)
            NSColor.black.setFill()
            let (toes, pad) = paths()
            for part in toes { part.fill() }
            pad.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "MeterPaw"
        return image
    }()
}
