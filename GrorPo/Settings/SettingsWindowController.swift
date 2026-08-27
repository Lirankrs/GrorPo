import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController {
    init(manager: ShelfManager, preferences: PreferencesStore) {
        let rootView = SettingsView()
            .environmentObject(preferences)
            .environmentObject(manager)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 820, height: 590),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "GrorPo Settings"
        window.toolbarStyle = .unified
        window.minSize = CGSize(width: 720, height: 500)
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: rootView)
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
