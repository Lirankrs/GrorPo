import AppKit
import SwiftUI

enum OutboundDragPayload {
    static func resolvedURLs(from items: [ShelfItem]) -> [URL] {
        items.compactMap { FileReferenceService.resolve($0).url?.standardizedFileURL }
    }

    static func pasteboardItem(for url: URL) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        return item
    }
}

struct ShelfDragSourceRepresentable: NSViewRepresentable {
    let shelfID: UUID
    let items: [ShelfItem]
    let manager: ShelfManager
    let closesShelfOnSuccess: Bool
    let previewsOnDoubleClick: Bool
    let dragToolTip: String

    init(
        shelfID: UUID,
        items: [ShelfItem],
        manager: ShelfManager,
        closesShelfOnSuccess: Bool = true,
        previewsOnDoubleClick: Bool = true,
        dragToolTip: String = "Drag all items out"
    ) {
        self.shelfID = shelfID
        self.items = items
        self.manager = manager
        self.closesShelfOnSuccess = closesShelfOnSuccess
        self.previewsOnDoubleClick = previewsOnDoubleClick
        self.dragToolTip = dragToolTip
    }

    func makeNSView(context: Context) -> ShelfDragSourceView {
        ShelfDragSourceView(
            shelfID: shelfID,
            items: items,
            manager: manager,
            closesShelfOnSuccess: closesShelfOnSuccess,
            previewsOnDoubleClick: previewsOnDoubleClick,
            dragToolTip: dragToolTip
        )
    }

    func updateNSView(_ nsView: ShelfDragSourceView, context: Context) {
        nsView.items = items
        nsView.closesShelfOnSuccess = closesShelfOnSuccess
        nsView.previewsOnDoubleClick = previewsOnDoubleClick
        nsView.toolTip = dragToolTip
    }
}

struct ShelfWindowDragHandleRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> ShelfWindowDragHandleView {
        ShelfWindowDragHandleView()
    }

    func updateNSView(_ nsView: ShelfWindowDragHandleView, context: Context) {}
}

@MainActor
final class ShelfWindowDragHandleView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

@MainActor
final class ShelfDragSourceView: NSView, NSDraggingSource {
    let shelfID: UUID
    var items: [ShelfItem]
    var closesShelfOnSuccess: Bool
    var previewsOnDoubleClick: Bool
    private weak var manager: ShelfManager?
    private var mouseDownPoint: CGPoint = .zero
    private var hasBegunDrag = false
    private var accessedSecurityScopedURLs: [URL] = []

    init(
        shelfID: UUID,
        items: [ShelfItem],
        manager: ShelfManager,
        closesShelfOnSuccess: Bool = true,
        previewsOnDoubleClick: Bool = true,
        dragToolTip: String = "Drag all items out"
    ) {
        self.shelfID = shelfID
        self.items = items
        self.manager = manager
        self.closesShelfOnSuccess = closesShelfOnSuccess
        self.previewsOnDoubleClick = previewsOnDoubleClick
        super.init(frame: .zero)
        toolTip = dragToolTip
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        hasBegunDrag = false
        window?.makeKey()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !hasBegunDrag else { return }
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - mouseDownPoint.x, current.y - mouseDownPoint.y) >= 4 else { return }

        let urls = OutboundDragPayload.resolvedURLs(from: items)
        guard !urls.isEmpty else { NSSound.beep(); return }
        hasBegunDrag = true
        accessedSecurityScopedURLs = urls.filter { $0.startAccessingSecurityScopedResource() }

        let draggingItems: [NSDraggingItem] = urls.enumerated().map { index, url in
            let draggingItem = NSDraggingItem(pasteboardWriter: OutboundDragPayload.pasteboardItem(for: url))
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = CGSize(width: 48, height: 48)
            let offset = CGFloat(index) * 4
            draggingItem.setDraggingFrame(
                CGRect(x: mouseDownPoint.x - 24 + offset, y: mouseDownPoint.y - 24 - offset, width: 48, height: 48),
                contents: icon
            )
            return draggingItem
        }
        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.draggingFormation = .stack
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        guard !hasBegunDrag else { return }
        if previewsOnDoubleClick, event.clickCount >= 2 { manager?.previewShelf(shelfID) }
        else { window?.makeKey() }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        manager?.preferences.value.alwaysCopyOutbound == true ? .copy : [.copy, .move, .link]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let shiftHeld = NSEvent.modifierFlags.contains(.shift)
        if closesShelfOnSuccess {
            manager?.handleOutboundDrag(from: shelfID, operation: operation, shiftHeld: shiftHeld)
        }
        for url in accessedSecurityScopedURLs { url.stopAccessingSecurityScopedResource() }
        accessedSecurityScopedURLs.removeAll()
        hasBegunDrag = false
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { false }
}
