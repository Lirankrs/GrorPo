import AppKit
import SwiftUI

@MainActor
final class ShelfPanelController: NSWindowController, NSWindowDelegate {
    let shelfID: UUID
    private weak var manager: ShelfManager?
    private var detailController: ShelfDetailWindowController?
    private var commandController: CommandBarWindowController?
    private var dockWorkItem: DispatchWorkItem?
    private var moveSnapWorkItem: DispatchWorkItem?
    private var dockEdge: ShelfDockEdge?

    init(shelfID: UUID, manager: ShelfManager) {
        self.shelfID = shelfID
        self.manager = manager
        let shelf = manager.shelf(withID: shelfID)!
        let origin = CGPoint(x: shelf.position.x, y: shelf.position.y)
        let initialSize = manager.initialPanelSize(for: shelfID)
        let panel = ShelfPanel(
            contentRect: CGRect(origin: origin, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: panel)

        panel.delegate = self
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        // Moving the window from every background pixel competes with dragging files out.
        // ShelfView exposes one explicit title-area handle instead.
        panel.isMovableByWindowBackground = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.minSize = CGSize(width: 190, height: 128)
        panel.maxSize = CGSize(width: 420, height: 360)
        panel.collectionBehavior = manager.preferences.value.shelvesAcrossSpaces
            ? [.canJoinAllSpaces, .fullScreenAuxiliary]
            : [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.animationBehavior = .none

        let material = ShelfMaterialView()
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 22
        material.layer?.cornerCurve = .continuous
        material.layer?.masksToBounds = true
        material.onMouseEntered = { [weak self] in self?.revealDockedShelf() }
        material.onMouseExited = { [weak self] in self?.scheduleRetraction() }

        let hosting = ShelfDropHostingView(shelfID: shelfID, manager: manager)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        material.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: material.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: material.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: material.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: material.bottomAnchor)
        ])
        panel.contentView = material

        panel.onSpace = { [weak manager] in manager?.previewShelf(shelfID) }
        panel.onCommandBar = { [weak self] in self?.showCommandBar() }
        panel.onDelete = { [weak manager] in manager?.clearShelf(shelfID) }
        dockEdge = shelf.dockEdge
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func show(animated: Bool) {
        guard let window else { return }
        clampToVisibleScreens()
        if animated, manager?.preferences.value.reduceAnimations != true,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            window.alphaValue = 0
            let finalFrame = window.frame
            let initialFrame = finalFrame.insetBy(dx: finalFrame.width * 0.03, dy: finalFrame.height * 0.03)
            window.setFrame(initialFrame, display: false)
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().alphaValue = 1
                window.animator().setFrame(finalFrame, display: true)
            }
        } else {
            window.alphaValue = 1
            window.orderFrontRegardless()
        }
        if dockEdge != nil { scheduleRetraction() }
    }

    func setDockEdge(_ edge: ShelfDockEdge?) {
        dockWorkItem?.cancel()
        dockEdge = edge
        guard let edge else { revealDockedShelf(); return }
        positionAtDock(edge)
        scheduleRetraction()
    }

    func setOrbitExpanded(_ expanded: Bool) {
        guard let window else { return }
        let targetSize = expanded ? ScreenGeometry.orbitSize : ScreenGeometry.defaultShelfSize
        window.minSize = expanded ? CGSize(width: 280, height: 248) : CGSize(width: 190, height: 128)
        window.maxSize = expanded ? CGSize(width: 380, height: 340) : CGSize(width: 420, height: 360)
        var frame = window.frame
        let center = CGPoint(x: frame.midX, y: frame.midY)
        frame.size = targetSize
        frame.origin = CGPoint(x: center.x - targetSize.width / 2, y: center.y - targetSize.height / 2)
        frame.origin = ScreenGeometry.clamp(
            origin: frame.origin,
            size: targetSize,
            to: window.screen ?? ScreenGeometry.screen(containing: center)
        )
        animate(frame: frame, duration: 0.24)
    }

    func clampToVisibleScreens() {
        guard let window else { return }
        let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(window.frame) }) ?? ScreenGeometry.screen(containing: center)
        let origin = ScreenGeometry.clamp(origin: window.frame.origin, size: window.frame.size, to: screen)
        if origin != window.frame.origin { window.setFrameOrigin(origin) }
    }

    func windowDidMove(_ notification: Notification) {
        guard let window, window.inLiveResize == false else { return }
        manager?.updatePosition(for: shelfID, origin: window.frame.origin, screen: window.screen)
        moveSnapWorkItem?.cancel()
        guard manager?.preferences.value.snapShelfPositions == true, dockEdge == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.snapWindowToEdges() }
        moveSnapWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    func windowWillClose(_ notification: Notification) {
        dockWorkItem?.cancel()
        moveSnapWorkItem?.cancel()
        detailController?.close()
        commandController?.close()
    }

    private func showCommandBar() {
        guard let manager else { return }
        if commandController == nil {
            commandController = CommandBarWindowController(shelfID: shelfID, manager: manager)
        }
        commandController?.show(relativeTo: window)
    }

    func showDetail() {
        guard let manager else { return }
        if detailController == nil {
            detailController = ShelfDetailWindowController(shelfID: shelfID, manager: manager)
        }
        detailController?.showWindow(nil)
        detailController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func positionAtDock(_ edge: ShelfDockEdge) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        var frame = window.frame
        frame.origin.x = edge == .left ? screen.visibleFrame.minX + 4 : screen.visibleFrame.maxX - frame.width - 4
        frame.origin.y = min(max(frame.origin.y, screen.visibleFrame.minY + 12), screen.visibleFrame.maxY - frame.height - 12)
        animate(frame: frame, duration: 0.22)
    }

    private func snapWindowToEdges() {
        guard let window, dockEdge == nil else { return }
        let screen = window.screen ?? ScreenGeometry.screen(containing: CGPoint(x: window.frame.midX, y: window.frame.midY))
        let origin = ScreenGeometry.snappedOrigin(window.frame.origin, size: window.frame.size, to: screen)
        guard origin != window.frame.origin else { return }
        var frame = window.frame
        frame.origin = origin
        animate(frame: frame, duration: 0.14)
        manager?.updatePosition(for: shelfID, origin: origin, screen: screen)
    }

    private func revealDockedShelf() {
        dockWorkItem?.cancel()
        guard let edge = dockEdge else { return }
        positionAtDock(edge)
    }

    private func scheduleRetraction() {
        guard let edge = dockEdge else { return }
        dockWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.retract(to: edge) }
        dockWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    private func retract(to edge: ShelfDockEdge) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        var frame = window.frame
        let handle: CGFloat = 12
        frame.origin.x = edge == .left ? screen.frame.minX - frame.width + handle : screen.frame.maxX - handle
        animate(frame: frame, duration: 0.24)
    }

    private func animate(frame: CGRect, duration: TimeInterval) {
        guard let window else { return }
        if manager?.preferences.value.reduceAnimations == true || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            window.setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        }
    }
}

private final class ShelfMaterialView: NSVisualEffectView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { onMouseEntered?() }
    override func mouseExited(with event: NSEvent) { onMouseExited?() }
}
