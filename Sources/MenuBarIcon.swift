import AppKit

enum MenuBarVisualState: Equatable {
    case active
    case paused
    case attention
}

enum MenuBarIcon {
    /// G1: Four-way Move Crosshair (18x18pt macOS vector template icon).
    static func image(for state: MenuBarVisualState) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setShouldAntialias(true)
            ctx.setAllowsAntialiasing(true)

            let baseAlpha: CGFloat = (state == .paused) ? 0.42 : 1.0
            let fg = NSColor.black.withAlphaComponent(baseAlpha)

            func drawArrowhead(tip: CGPoint, base1: CGPoint, base2: CGPoint) {
                let p = NSBezierPath()
                p.move(to: tip)
                p.line(to: base1)
                p.line(to: base2)
                p.close()
                p.lineJoinStyle = .round
                fg.setFill()
                p.fill()
            }

            ctx.beginTransparencyLayer(auxiliaryInfo: nil)

            // Crisp four-way crosshair shafts
            let shafts = NSBezierPath()
            shafts.lineWidth = 2.05
            shafts.lineCapStyle = .butt
            shafts.move(to: CGPoint(x: 9.0, y: 4.1))
            shafts.line(to: CGPoint(x: 9.0, y: 13.9))
            shafts.move(to: CGPoint(x: 4.1, y: 9.0))
            shafts.line(to: CGPoint(x: 13.9, y: 9.0))
            fg.setStroke()
            shafts.stroke()

            // Four solid directional arrowheads (N, S, W, E)
            drawArrowhead(tip: CGPoint(x: 9.0, y: 1.3), base1: CGPoint(x: 6.0, y: 4.8), base2: CGPoint(x: 12.0, y: 4.8))
            drawArrowhead(tip: CGPoint(x: 9.0, y: 16.7), base1: CGPoint(x: 6.0, y: 13.2), base2: CGPoint(x: 12.0, y: 13.2))
            drawArrowhead(tip: CGPoint(x: 1.3, y: 9.0), base1: CGPoint(x: 4.8, y: 6.0), base2: CGPoint(x: 4.8, y: 12.0))
            drawArrowhead(tip: CGPoint(x: 16.7, y: 9.0), base1: CGPoint(x: 13.2, y: 6.0), base2: CGPoint(x: 13.2, y: 12.0))

            // Refined hollow center hub
            fg.setFill()
            NSBezierPath(ovalIn: CGRect(x: 7.0, y: 7.0, width: 4.0, height: 4.0)).fill()
            ctx.saveGState()
            ctx.setBlendMode(.destinationOut)
            NSBezierPath(ovalIn: CGRect(x: 7.95, y: 7.95, width: 2.1, height: 2.1)).fill()
            ctx.restoreGState()

            // Carve clean halo around the top-right attention dot (natural open quadrant)
            if state == .attention {
                ctx.saveGState()
                ctx.setBlendMode(.destinationOut)
                NSBezierPath(ovalIn: CGRect(x: 12.1, y: 0.2, width: 5.8, height: 5.8)).fill()
                ctx.restoreGState()
            }

            ctx.endTransparencyLayer()

            if state == .paused {
                let slash = NSBezierPath()
                slash.move(to: NSPoint(x: 2.8, y: 15.2))
                slash.line(to: NSPoint(x: 15.2, y: 2.8))
                slash.lineWidth = 1.85
                slash.lineCapStyle = .round
                NSColor.black.setStroke()
                slash.stroke()
            } else if state == .attention {
                NSColor.black.setFill()
                NSBezierPath(ovalIn: CGRect(x: 13.0, y: 1.1, width: 4.0, height: 4.0)).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
