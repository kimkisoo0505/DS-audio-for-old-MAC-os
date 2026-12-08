import Cocoa

enum IconHelper {
    static func playIcon(size: CGFloat = 18) -> NSImage {
        return drawTemplate(size: NSSize(width: size, height: size)) { rect in
            let p = NSBezierPath()
            let inset = rect.width * 0.22
            p.move(to: NSPoint(x: inset + 1, y: rect.height * 0.16))
            p.line(to: NSPoint(x: rect.width - inset + 1, y: rect.height * 0.5))
            p.line(to: NSPoint(x: inset + 1, y: rect.height * 0.84))
            p.close()
            p.fill()
        }
    }

    static func pauseIcon(size: CGFloat = 18) -> NSImage {
        return drawTemplate(size: NSSize(width: size, height: size)) { rect in
            let barW = rect.width * 0.22
            let barH = rect.height * 0.64
            let y = (rect.height - barH) / 2
            NSBezierPath(roundedRect: NSRect(x: rect.width * 0.22, y: y, width: barW, height: barH), xRadius: 1.5, yRadius: 1.5).fill()
            NSBezierPath(roundedRect: NSRect(x: rect.width * 0.56, y: y, width: barW, height: barH), xRadius: 1.5, yRadius: 1.5).fill()
        }
    }

    static func nextIcon(size: CGFloat = 16) -> NSImage {
        return drawTemplate(size: NSSize(width: size, height: size)) { rect in
            let p = NSBezierPath()
            p.move(to: NSPoint(x: rect.width * 0.18, y: rect.height * 0.2))
            p.line(to: NSPoint(x: rect.width * 0.66, y: rect.height * 0.5))
            p.line(to: NSPoint(x: rect.width * 0.18, y: rect.height * 0.8))
            p.close()
            p.fill()
            NSBezierPath(roundedRect: NSRect(x: rect.width * 0.72, y: rect.height * 0.2, width: rect.width * 0.12, height: rect.height * 0.6), xRadius: 1, yRadius: 1).fill()
        }
    }

    static func prevIcon(size: CGFloat = 16) -> NSImage {
        return drawTemplate(size: NSSize(width: size, height: size)) { rect in
            NSBezierPath(roundedRect: NSRect(x: rect.width * 0.16, y: rect.height * 0.2, width: rect.width * 0.12, height: rect.height * 0.6), xRadius: 1, yRadius: 1).fill()
            let p = NSBezierPath()
            p.move(to: NSPoint(x: rect.width * 0.82, y: rect.height * 0.2))
            p.line(to: NSPoint(x: rect.width * 0.34, y: rect.height * 0.5))
            p.line(to: NSPoint(x: rect.width * 0.82, y: rect.height * 0.8))
            p.close()
            p.fill()
        }
    }

    static func musicNoteIcon(size: CGFloat = 32) -> NSImage {
        return drawTemplate(size: NSSize(width: size, height: size)) { rect in
            let w = rect.width
            let h = rect.height
            let stemX1 = w * 0.36
            let stemX2 = w * 0.72
            let head1 = NSRect(x: w * 0.2, y: h * 0.16, width: w * 0.2, height: h * 0.16)
            let head2 = NSRect(x: w * 0.56, y: h * 0.22, width: w * 0.2, height: h * 0.16)
            NSBezierPath(ovalIn: head1).fill()
            NSBezierPath(ovalIn: head2).fill()

            let path = NSBezierPath()
            path.lineWidth = max(1.5, w * 0.07)
            path.move(to: NSPoint(x: stemX1, y: h * 0.24))
            path.line(to: NSPoint(x: stemX1, y: h * 0.74))
            path.line(to: NSPoint(x: stemX2, y: h * 0.82))
            path.line(to: NSPoint(x: stemX2, y: h * 0.30))
            path.stroke()

            let bar = NSBezierPath()
            bar.lineWidth = max(2.5, w * 0.1)
            bar.move(to: NSPoint(x: stemX1 - path.lineWidth * 0.3, y: h * 0.74))
            bar.line(to: NSPoint(x: stemX2 + path.lineWidth * 0.3, y: h * 0.82))
            bar.stroke()
        }
    }

    static func shuffleIcon(size: CGFloat = 15) -> NSImage {
        return drawTemplate(size: NSSize(width: size, height: size)) { rect in
            let w = rect.width
            let h = rect.height
            let p = NSBezierPath()
            p.lineWidth = 1.5
            p.lineCapStyle = .round
            p.move(to: NSPoint(x: w * 0.12, y: h * 0.7))
            p.line(to: NSPoint(x: w * 0.38, y: h * 0.7))
            p.line(to: NSPoint(x: w * 0.62, y: h * 0.3))
            p.line(to: NSPoint(x: w * 0.88, y: h * 0.3))

            p.move(to: NSPoint(x: w * 0.12, y: h * 0.3))
            p.line(to: NSPoint(x: w * 0.38, y: h * 0.3))
            p.line(to: NSPoint(x: w * 0.62, y: h * 0.7))
            p.line(to: NSPoint(x: w * 0.88, y: h * 0.7))
            p.stroke()
        }
    }

    static func repeatIcon(size: CGFloat = 15) -> NSImage {
        return drawTemplate(size: NSSize(width: size, height: size)) { rect in
            let w = rect.width
            let h = rect.height
            let p = NSBezierPath(roundedRect: NSRect(x: w * 0.15, y: h * 0.25, width: w * 0.7, height: h * 0.5), xRadius: 3, yRadius: 3)
            p.lineWidth = 1.5
            p.stroke()
        }
    }

    private static func drawTemplate(size: NSSize, drawing: @escaping (NSRect) -> Void) -> NSImage {
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.set()
            drawing(rect)
            return true
        }
        img.isTemplate = true
        return img
    }
}
