import AppKit
import SwiftUI

@MainActor
final class ShelfDropHostingView: NSHostingView<ShelfView> {
    private let shelfID: UUID
    private weak var manager: ShelfManager?
    private let importer: DropImporter

    init(shelfID: UUID, manager: ShelfManager) {
        self.shelfID = shelfID
        self.manager = manager
        importer = DropImporter(transientStore: manager.transientStore)
        super.init(rootView: ShelfView(shelfID: shelfID, manager: manager))
        registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff, .rtf])
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init(rootView: ShelfView) { fatalError("init(rootView:) is unavailable") }

    @available(*, unavailable)
    required dynamic init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override var mouseDownCanMoveWindow: Bool { false }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        updateDropState(sender)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        updateDropState(sender)
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        manager?.setDropTargeted(false, shelfID: shelfID)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        Task { @MainActor [weak self] in
            guard let self, let manager else { return }
            let items = await importer.importPasteboard(pasteboard)
            if items.isEmpty { NSSound.beep() }
            else { manager.addItems(items, to: shelfID, pinAfterDrop: true) }
        }
        return true
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        manager?.setDropTargeted(false, shelfID: shelfID)
    }

    private func updateDropState(_ sender: any NSDraggingInfo) {
        manager?.setDropTargeted(true, shelfID: shelfID)
    }
}
