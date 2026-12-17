import AppKit

/// One-colour version of the app icon. As a template image, macOS colours it to suit the menu bar.
@MainActor
enum BroomIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            blocks.fill()
            let lean = NSAffineTransform()
            lean.translateX(by: 6.7, yBy: 8.1)
            lean.rotate(byDegrees: -32)
            lean.concat()
            broom.fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    /// Upright, with the origin where the handle meets the head.
    private static var broom: NSBezierPath {
        let path = NSBezierPath(roundedRect: NSRect(x: -1.25, y: -8, width: 2.5, height: 8), xRadius: 1.25, yRadius: 1.25)
        path.append(NSBezierPath(roundedRect: NSRect(x: -4.1, y: -1.2, width: 8.2, height: 2.5), xRadius: 0.8, yRadius: 0.8))
        // Three tufts, with gaps wide enough to survive at menu bar size.
        for (top, bottom) in [((-3.9, -1.6), (-5.3, -2.1)), ((-0.9, 0.9), (-1.25, 1.25)), ((1.6, 3.9), (2.1, 5.3))] {
            path.move(to: NSPoint(x: top.0, y: 2.1))
            path.line(to: NSPoint(x: top.1, y: 2.1))
            path.line(to: NSPoint(x: bottom.1, y: 7))
            path.line(to: NSPoint(x: bottom.0, y: 7))
            path.close()
        }
        return path
    }

    private static var blocks: NSBezierPath {
        let path = NSBezierPath()
        for origin in [NSPoint(x: 15.4, y: 12.4), NSPoint(x: 12.4, y: 15.2)] {
            path.append(NSBezierPath(roundedRect: NSRect(origin: origin, size: NSSize(width: 2.4, height: 2.4)), xRadius: 0.6, yRadius: 0.6))
        }
        return path
    }
}
