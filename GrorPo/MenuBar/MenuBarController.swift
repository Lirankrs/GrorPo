import AppKit
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let manager: ShelfManager
    private let metrics: SystemMetricsMonitor
    private let popover = NSPopover()
    private var dropView: StatusItemDropView?
    private var settingsController: SettingsWindowController?

    init(
        manager: ShelfManager,
        metrics: SystemMetricsMonitor,
        keepAwake: KeepAwakeController,
        secureWork: SecureWorkModeController,
        speedTest: InternetSpeedTestService
    ) {
        self.manager = manager
        self.metrics = metrics
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.delegate = self
        popover.contentSize = CGSize(width: 420, height: 560)
        popover.contentViewController = NSHostingController(rootView: ControlCenterView(
            manager: manager,
            preferences: manager.preferences,
            metrics: metrics,
            keepAwake: keepAwake,
            secureWork: secureWork,
            speedTest: speedTest,
            openSettings: { [weak self] in self?.openSettings() },
            showAbout: { [weak self] in self?.showAbout() },
            quit: { NSApp.terminate(nil) }
        ))

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "shippingbox.fill", accessibilityDescription: "GrorPo")
            button.image?.isTemplate = true
            button.toolTip = "GrorPo — Pockets and Mac controls"

            let view = StatusItemDropView(
                manager: manager,
                statusItem: statusItem,
                onClick: { [weak self] in self?.togglePopover() }
            )
            view.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                view.topAnchor.constraint(equalTo: button.topAnchor),
                view.bottomAnchor.constraint(equalTo: button.bottomAnchor)
            ])
            dropView = view
        }
    }

    func popoverDidClose(_ notification: Notification) {
        metrics.stop()
        statusItem.button?.highlight(false)
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            metrics.start()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            button.highlight(true)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func dismissPopover() {
        if popover.isShown { popover.performClose(nil) }
    }

    private func openSettings() {
        dismissPopover()
        if settingsController == nil {
            settingsController = SettingsWindowController(
                manager: manager,
                preferences: manager.preferences
            )
        }
        settingsController?.present()
    }

    private func showAbout() {
        dismissPopover()
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "GrorPo",
            .applicationVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
            .credits: NSAttributedString(string: "Drop it. Keep it handy.\nA local-first macOS utility.")
        ])
    }
}

@MainActor
private final class StatusItemDropView: NSView {
    private weak var manager: ShelfManager?
    private weak var statusItem: NSStatusItem?
    private let importer: DropImporter
    private let onClick: @MainActor () -> Void

    init(
        manager: ShelfManager,
        statusItem: NSStatusItem,
        onClick: @escaping @MainActor () -> Void
    ) {
        self.manager = manager
        self.statusItem = statusItem
        self.onClick = onClick
        importer = DropImporter(transientStore: manager.transientStore)
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff, .rtf])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func mouseDown(with event: NSEvent) { onClick() }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        statusItem?.button?.highlight(true)
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        statusItem?.button?.highlight(false)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        statusItem?.button?.highlight(false)
        Task { @MainActor [weak self] in
            guard let self, let manager else { return }
            let items = await importer.importPasteboard(pasteboard)
            if items.isEmpty { NSSound.beep() }
            else {
                manager.createShelf(
                    near: NSEvent.mouseLocation,
                    reason: .menuBar,
                    items: items,
                    pinAfterDrop: true
                )
            }
        }
        return true
    }
}
