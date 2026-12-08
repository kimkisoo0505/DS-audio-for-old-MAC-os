import Cocoa

// MARK: - Brushed Metal Bar (Mac OS X Lion / iTunes 10)
final class LionMetalBarView: NSView {
    var isBottomBar: Bool = false

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds
        let topColor = NSColor(calibratedWhite: 0.91, alpha: 1.0)
        let midColor = NSColor(calibratedWhite: 0.80, alpha: 1.0)
        let botColor = NSColor(calibratedWhite: 0.72, alpha: 1.0)
        let grad = NSGradient(colorsAndLocations:
            (topColor, 0.0),
            (midColor, 0.55),
            (botColor, 1.0)
        )
        grad?.draw(in: bounds, angle: -90)

        // Subtle brushed horizontal grain
        NSColor(calibratedWhite: 1.0, alpha: 0.06).setFill()
        var y: CGFloat = 2
        while y < bounds.height {
            NSRect(x: 0, y: y, width: bounds.width, height: 1).fill()
            y += 3
        }

        // Top specular highlight
        NSColor(calibratedWhite: 1.0, alpha: 0.65).setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()

        // Crisp dark bezel border
        NSColor(calibratedWhite: 0.50, alpha: 1.0).setFill()
        if isBottomBar {
            NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
            NSColor(calibratedWhite: 1.0, alpha: 0.55).setFill()
            NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 1).fill()
        } else {
            NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        }
    }
}

// MARK: - Classic Mac OS X Lion Blue-Gray Source List Sidebar
final class LionSidebarBackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let grad = NSGradient(
            starting: NSColor(calibratedRed: 0.90, green: 0.92, blue: 0.95, alpha: 1.0),
            ending: NSColor(calibratedRed: 0.82, green: 0.85, blue: 0.90, alpha: 1.0)
        )
        grad?.draw(in: bounds, angle: -90)

        // Right edge subtle inner shadow
        NSColor(calibratedWhite: 0.0, alpha: 0.08).setFill()
        NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill()
    }
}

// MARK: - Classic Aqua Blue Selection Row View
final class LionSidebarRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let rect = bounds.insetBy(dx: 0, dy: 1)
        let grad = NSGradient(
            starting: NSColor(calibratedRed: 0.43, green: 0.65, blue: 0.90, alpha: 1.0),
            ending: NSColor(calibratedRed: 0.20, green: 0.46, blue: 0.78, alpha: 1.0)
        )
        grad?.draw(in: rect, angle: -90)

        // Top highlight & bottom dark edge
        NSColor(calibratedRed: 0.35, green: 0.57, blue: 0.84, alpha: 1.0).setFill()
        NSRect(x: 0, y: rect.maxY - 1, width: rect.width, height: 1).fill()
        NSColor(calibratedRed: 0.16, green: 0.38, blue: 0.68, alpha: 1.0).setFill()
        NSRect(x: 0, y: rect.minY, width: rect.width, height: 1).fill()
    }
}

// MARK: - iTunes 10 Recessed Olive-Cream LCD Display
final class LionLCDView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)

        let grad = NSGradient(colorsAndLocations:
            (NSColor(calibratedRed: 0.85, green: 0.87, blue: 0.78, alpha: 1.0), 0.0),
            (NSColor(calibratedRed: 0.91, green: 0.92, blue: 0.85, alpha: 1.0), 0.45),
            (NSColor(calibratedRed: 0.88, green: 0.90, blue: 0.82, alpha: 1.0), 1.0)
        )
        grad?.draw(in: path, angle: -90)

        // Inner top shadow for recessed glass look
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        NSColor(calibratedWhite: 0.0, alpha: 0.18).setFill()
        NSRect(x: rect.minX, y: rect.maxY - 2.5, width: rect.width, height: 2.5).fill()
        NSGraphicsContext.restoreGraphicsState()

        // Outer border + bottom specular rim
        NSColor(calibratedRed: 0.48, green: 0.50, blue: 0.44, alpha: 1.0).setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

// MARK: - Glossy Circular Metallic Transport Button
final class LionTransportButton: NSButton {
    var isPrimaryPlay: Bool = false

    override var isHighlighted: Bool {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let inset: CGFloat = 1.5
        let circleRect = bounds.insetBy(dx: inset, dy: inset)
        let path = NSBezierPath(ovalIn: circleRect)

        // Drop shadow
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(calibratedWhite: 0.0, alpha: 0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 1.5
        shadow.set()
        NSColor(calibratedWhite: 0.6, alpha: 1.0).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        let top: NSColor
        let bot: NSColor
        if isHighlighted {
            top = NSColor(calibratedWhite: 0.68, alpha: 1.0)
            bot = NSColor(calibratedWhite: 0.86, alpha: 1.0)
        } else if isPrimaryPlay {
            top = NSColor(calibratedWhite: 0.99, alpha: 1.0)
            bot = NSColor(calibratedWhite: 0.74, alpha: 1.0)
        } else {
            top = NSColor(calibratedWhite: 0.96, alpha: 1.0)
            bot = NSColor(calibratedWhite: 0.78, alpha: 1.0)
        }

        let grad = NSGradient(starting: top, ending: bot)
        grad?.draw(in: path, angle: -90)

        // Inner top gloss arc
        let glossRect = NSRect(
            x: circleRect.minX + 3,
            y: circleRect.midY,
            width: circleRect.width - 6,
            height: circleRect.height * 0.42
        )
        let glossPath = NSBezierPath(ovalIn: glossRect)
        NSColor(calibratedWhite: 1.0, alpha: isHighlighted ? 0.15 : 0.45).setFill()
        glossPath.fill()

        // Metallic rim
        NSColor(calibratedWhite: 0.45, alpha: 1.0).setStroke()
        path.lineWidth = 1.0
        path.stroke()

        // Draw icon centered
        if let img = self.image {
            let iconSize = img.size
            let imgRect = NSRect(
                x: (bounds.width - iconSize.width) / 2 + (isPrimaryPlay ? 0.5 : 0),
                y: (bounds.height - iconSize.height) / 2,
                width: iconSize.width,
                height: iconSize.height
            )
            img.draw(in: imgRect, from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.65 : 0.88)
        }
    }
}

// MARK: - Warm Parchment Lined Paper for Lyrics (Mac OS X Notes / Liner Notes style)
final class LionLyricsPaperView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.99, green: 0.97, blue: 0.92, alpha: 1.0).setFill()
        bounds.fill()

        // Ruled notebook lines
        NSColor(calibratedRed: 0.86, green: 0.83, blue: 0.75, alpha: 0.55).setFill()
        var y: CGFloat = 24
        while y < bounds.height {
            NSRect(x: 0, y: y, width: bounds.width, height: 1).fill()
            y += 26
        }

        // Subtle left red/pink margin line
        NSColor(calibratedRed: 0.88, green: 0.62, blue: 0.60, alpha: 0.45).setFill()
        NSRect(x: 22, y: 0, width: 1, height: bounds.height).fill()
    }
}

// MARK: - Framed Album Art Case (Jewel-case shadow & glossy bevel)
final class LionArtworkFrameView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(calibratedWhite: 0.0, alpha: 0.35)
        shadow.shadowOffset = NSSize(width: 0, height: -1.5)
        shadow.shadowBlurRadius = 2.5
        shadow.set()
        NSColor.white.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSColor(calibratedWhite: 0.45, alpha: 1.0).setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}
