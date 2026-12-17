import AppKit

enum MenuBarVisualState: Equatable {
    case active
    case paused
    case attention
}

enum MenuBarIcon {
    /// M1: Titlebar Grip Window (18x18pt macOS vector template icon).
    static func image(for state: MenuBarVisualState) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setShouldAntialias(true)
            ctx.setAllowsAntialiasing(true)

            let baseAlpha: CGFloat = (state == .paused) ? 0.42 : 1.0
            let strokeColor = NSColor.black.withAlphaComponent(baseAlpha)

            // Draw window + bold titlebar in a transparency layer so destinationOut punches cleanly
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)

            // Outer rounded window frame
            let frameRect = CGRect(x: 1.8, y: 2.8, width: 14.4, height: 12.4)
            let framePath = NSBezierPath(roundedRect: frameRect, xRadius: 3.0, yRadius: 3.0)
            framePath.lineWidth = 1.55
            strokeColor.setStroke()
            framePath.stroke()

            // Solid top titlebar fill (clipped to window rounded rect)
            ctx.saveGState()
            framePath.addClip()
            let barRect = CGRect(x: 1.4, y: 2.4, width: 15.2, height: 4.8)
            strokeColor.setFill()
            NSBezierPath(rect: barRect).fill()

            // Punched-out center tactile grip capsule inside titlebar
            ctx.setBlendMode(.destinationOut)
            let pillRect = CGRect(x: 6.5, y: 4.45, width: 5.0, height: 1.45)
            NSColor.black.setFill()
            NSBezierPath(roundedRect: pillRect, xRadius: 0.72, yRadius: 0.72).fill()
            ctx.restoreGState()

            // If attention needed, carve a subtle halo around the top-right corner dot
            if state == .attention {
                ctx.saveGState()
                ctx.setBlendMode(.destinationOut)
                let halo = CGRect(x: 12.1, y: 0.4, width: 5.8, height: 5.8)
                NSColor.black.setFill()
                NSBezierPath(ovalIn: halo).fill()
                ctx.restoreGState()
            }

            ctx.endTransparencyLayer()

            if state == .paused {
                // Crisp diagonal slash over dimmed icon
                let slash = NSBezierPath()
                slash.move(to: NSPoint(x: 3.0, y: 15.0))
                slash.line(to: NSPoint(x: 15.0, y: 3.0))
                slash.lineWidth = 1.75
                slash.lineCapStyle = .round
                NSColor.black.setStroke()
                slash.stroke()
            } else if state == .attention {
                // Crisp top-right indicator dot
                let dot = CGRect(x: 13.0, y: 1.3, width: 4.0, height: 4.0)
                NSColor.black.setFill()
                NSBezierPath(ovalIn: dot).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
