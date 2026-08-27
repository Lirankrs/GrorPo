import AppKit

final class ShelfPanel: NSPanel {
    var onSpace: (() -> Void)?
    var onCommandBar: (() -> Void)?
    var onDelete: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            onSpace?()
            return
        }
        if event.charactersIgnoringModifiers?.lowercased() == "k", event.modifierFlags.contains(.command) {
            onCommandBar?()
            return
        }
        if event.keyCode == 51 {
            onDelete?()
            return
        }
        super.keyDown(with: event)
    }
}
