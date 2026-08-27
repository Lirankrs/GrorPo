import AppKit
import Carbon
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let environment = AppEnvironment.shared
    private var menuBarController: MenuBarController?
    private var onboardingController: OnboardingWindowController?
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        enableScreenshotTextPopupIfNeeded()
        menuBarController = MenuBarController(
            manager: environment.shelfManager,
            metrics: environment.systemMetrics,
            keepAwake: environment.keepAwake,
            secureWork: environment.secureWork,
            speedTest: environment.speedTest
        )

        environment.hotKeys.register(
            id: 1,
            keyCode: UInt32(kVK_Space),
            modifiers: UInt32(optionKey | shiftKey)
        ) { [weak environment] in environment?.shelfManager.createShelf(reason: .keyboard) }

        environment.hotKeys.register(
            id: 2,
            keyCode: UInt32(kVK_ANSI_A),
            modifiers: UInt32(optionKey | shiftKey)
        ) { [weak environment] in environment?.shelfManager.createShelfFromClipboard() }

        environment.hotKeys.register(
            id: 3,
            keyCode: UInt32(kVK_ANSI_S),
            modifiers: UInt32(optionKey | shiftKey)
        ) { [weak environment] in environment?.shelfManager.showAllShelves() }

        environment.hotKeys.register(
            id: 4,
            keyCode: UInt32(kVK_ANSI_P),
            modifiers: UInt32(optionKey | shiftKey)
        ) { [weak environment] in environment?.shelfManager.resumeLatestParked() }

        environment.hotKeys.register(
            id: 5,
            keyCode: UInt32(kVK_ANSI_H),
            modifiers: UInt32(optionKey | shiftKey)
        ) { [weak environment] in environment?.shelfManager.toggleGlobalPrivacyMode() }

        environment.hotKeys.register(
            id: 6,
            keyCode: UInt32(kVK_ANSI_L),
            modifiers: UInt32(optionKey | shiftKey)
        ) { [weak environment] in environment?.secureWork.activateAndLock() }

        environment.shakeMonitor.start()
        environment.notchDropController.start()
        Task {
            await environment.shelfManager.start()
            environment.folderMonitorCenter.reload()
            environment.screenshotMonitor.reload()
            environment.smartCollectionMonitorCenter.reload()
        }

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak environment] _ in
            Task { @MainActor in environment?.shelfManager.reconcileScreenLayout() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak environment] _ in
            Task { @MainActor in environment?.shelfManager.reconcileScreenLayout() }
        })

        if !UserDefaults.standard.bool(forKey: "GrorPo.CompletedOnboarding") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.showOnboarding() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment.shakeMonitor.stop()
        environment.systemMetrics.stop()
        environment.secureWork.stop()
        environment.keepAwake.stop()
        environment.speedTest.cancel()
        Task { await environment.shelfManager.saveNow() }
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func showOnboarding() {
        onboardingController = OnboardingWindowController(
            preferences: environment.preferences,
            shakeMonitor: environment.shakeMonitor
        )
        onboardingController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func enableScreenshotTextPopupIfNeeded() {
        let key = "GrorPo.ScreenshotTextPopupDefault.v2"
        guard UserDefaults.standard.object(forKey: key) == nil else { return }
        environment.preferences.value.screenshotTextNoteEnabled = true
        UserDefaults.standard.set(true, forKey: key)
    }
}
