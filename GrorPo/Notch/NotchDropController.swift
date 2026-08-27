import AppKit
import Combine

enum NotchDetector {
    static func notchedBuiltInScreen() -> NSScreen? {
        NSScreen.screens.first { screen in
            screen.safeAreaInsets.top > 0 &&
            (screen.localizedName.localizedCaseInsensitiveContains("built-in") || screen == NSScreen.main)
        }
    }

    static func targetFrame(on screen: NSScreen) -> CGRect {
        let width: CGFloat = 250
        let height = max(42, screen.safeAreaInsets.top + 14)
        return CGRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height)
    }
}

@MainActor
final class NotchDropController {
    private weak var manager: ShelfManager?
    private let preferences: PreferencesStore
    private var panel: NSPanel?
    private var globalDragMonitor: Any?
    private var globalMouseUpMonitor: Any?
    private var localMonitor: Any?
    private var cancellable: AnyCancellable?

    init(manager: ShelfManager, preferences: PreferencesStore) {
        self.manager = manager
        self.preferences = preferences
        cancellable = preferences.$value.sink { [weak self] _ in self?.reload() }
    }

    func start() { reload() }

    func reload() {
        stopMonitoring()
        guard preferences.value.notchDropEnabled, NotchDetector.notchedBuiltInScreen() != nil else {
            panel?.orderOut(nil)
            return
        }
        globalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            Task { @MainActor in self?.showTarget() }
        }
        globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            Task { @MainActor in self?.hideTarget(after: 0.15) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            if event.type == .leftMouseDragged { self?.showTarget() }
            else { self?.hideTarget(after: 0.15) }
            return event
        }
    }

    private func stopMonitoring() {
        if let globalDragMonitor { NSEvent.removeMonitor(globalDragMonitor) }
        if let globalMouseUpMonitor { NSEvent.removeMonitor(globalMouseUpMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalDragMonitor = nil
        globalMouseUpMonitor = nil
        localMonitor = nil
    }

    private func showTarget() {
        guard let screen = NotchDetector.notchedBuiltInScreen(), let manager else { return }
        if panel == nil {
            let panel = NSPanel(
                contentRect: NotchDetector.targetFrame(on: screen),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.level = .statusBar
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            panel.contentView = NotchDropView(manager: manager) { [weak self] in self?.panel?.orderOut(nil) }
            self.panel = panel
        }
        panel?.setFrame(NotchDetector.targetFrame(on: screen), display: true)
        panel?.orderFrontRegardless()
    }

    private func hideTarget(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            if let frame = self?.panel?.frame, frame.contains(NSEvent.mouseLocation) { return }
            self?.panel?.orderOut(nil)
        }
    }
}

@MainActor
private final class NotchDropView: NSVisualEffectView {
    private weak var manager: ShelfManager?
    private let importer: DropImporter
    private let onDrop: () -> Void

    init(manager: ShelfManager, onDrop: @escaping () -> Void) {
        self.manager = manager
        self.onDrop = onDrop
        importer = DropImporter(transientStore: manager.transientStore)
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 18
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.5).cgColor
        registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff, .rtf])

        let label = NSTextField(labelWithString: "Drop to GrorPo")
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        layer?.borderWidth = 2
        layer?.borderColor = NSColor.systemBlue.cgColor
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        layer?.borderWidth = 1
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        Task { @MainActor [weak self] in
            guard let self, let manager else { return }
            let items = await importer.importPasteboard(pasteboard)
            guard !items.isEmpty else { NSSound.beep(); return }
            let windowFrame = window?.frame ?? .zero
            let cursor = CGPoint(x: windowFrame.midX, y: windowFrame.minY - 20)
            manager.createShelf(near: cursor, reason: .menuBar, items: items)
            onDrop()
        }
        return true
    }
}
