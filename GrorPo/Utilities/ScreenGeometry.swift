import AppKit

enum ShelfCreationReason { case shake, keyboard, menuBar, clipboard, folderMonitor, screenshot, restored }

enum ScreenGeometry {
    static let defaultShelfSize = CGSize(width: 220, height: 145)
    static let orbitSize = CGSize(width: 310, height: 278)
    static let margin: CGFloat = 12

    static func screen(containing point: CGPoint) -> NSScreen {
        NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    static func identifier(for screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.stringValue
        }
        return screen.localizedName
    }

    static func origin(
        for location: DefaultShelfLocation,
        cursor: CGPoint,
        size: CGSize = defaultShelfSize,
        screen: NSScreen? = nil
    ) -> CGPoint {
        let targetScreen = screen ?? self.screen(containing: cursor)
        let frame = targetScreen.visibleFrame.insetBy(dx: margin, dy: margin)
        let offset: CGFloat = 22

        let proposed: CGPoint = switch location {
        case .nearCursor:
            if cursor.x + size.width + offset <= frame.maxX,
               cursor.y - size.height - offset >= frame.minY {
                CGPoint(x: cursor.x + offset, y: cursor.y - size.height - offset)
            } else if cursor.x - size.width - offset >= frame.minX,
                      cursor.y - size.height - offset >= frame.minY {
                CGPoint(x: cursor.x - size.width - offset, y: cursor.y - size.height - offset)
            } else if cursor.x + size.width + offset <= frame.maxX {
                CGPoint(x: cursor.x + offset, y: cursor.y + offset)
            } else {
                CGPoint(x: cursor.x - size.width - offset, y: cursor.y + offset)
            }
        case .topLeft: CGPoint(x: frame.minX, y: frame.maxY - size.height)
        case .topRight: CGPoint(x: frame.maxX - size.width, y: frame.maxY - size.height)
        case .bottomLeft: CGPoint(x: frame.minX, y: frame.minY)
        case .bottomRight: CGPoint(x: frame.maxX - size.width, y: frame.minY)
        case .screenCenter: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2)
        }
        return clamp(origin: proposed, size: size, to: targetScreen)
    }

    static func clamp(origin: CGPoint, size: CGSize, to screen: NSScreen) -> CGPoint {
        let frame = screen.visibleFrame.insetBy(dx: margin, dy: margin)
        return CGPoint(
            x: min(max(origin.x, frame.minX), max(frame.minX, frame.maxX - size.width)),
            y: min(max(origin.y, frame.minY), max(frame.minY, frame.maxY - size.height))
        )
    }

    static func snappedOrigin(_ origin: CGPoint, size: CGSize, to screen: NSScreen, threshold: CGFloat = 18) -> CGPoint {
        let frame = screen.visibleFrame.insetBy(dx: margin, dy: margin)
        var result = clamp(origin: origin, size: size, to: screen)
        if abs(result.x - frame.minX) <= threshold { result.x = frame.minX }
        if abs((result.x + size.width) - frame.maxX) <= threshold { result.x = frame.maxX - size.width }
        if abs(result.y - frame.minY) <= threshold { result.y = frame.minY }
        if abs((result.y + size.height) - frame.maxY) <= threshold { result.y = frame.maxY - size.height }
        return result
    }
}
