import AppKit
import Carbon
import Combine
import CoreGraphics
import Foundation

@MainActor
final class SecureWorkModeController: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isLocking = false
    @Published private(set) var lockPermissionGranted = CGPreflightPostEventAccess()
    @Published private(set) var lastError: String?

    private let keepAwake: KeepAwakeController
    private let preferences: PreferencesStore
    private var previousKeepAwake: KeepAwakeSnapshot?
    private var observedLockedSession = false
    private var observers: [NSObjectProtocol] = []
    private var keepAwakeCancellable: AnyCancellable?

    var statusText: String {
        if isLocking { return "Locking the Mac…" }
        if isActive { return "Locked-session work is being kept awake" }
        if !lockPermissionGranted { return "Permission is needed for one-click locking" }
        return "Ready to lock while long tasks continue"
    }

    var stopsOnUnlock: Bool {
        get { preferences.value.secureWorkStopsOnUnlock }
        set { preferences.value.secureWorkStopsOnUnlock = newValue }
    }

    init(keepAwake: KeepAwakeController, preferences: PreferencesStore) {
        self.keepAwake = keepAwake
        self.preferences = preferences
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sessionDidLock() }
        })
        observers.append(center.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sessionDidUnlock() }
        })
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sessionDidLock() }
        })
        observers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sessionDidUnlock() }
        })
        keepAwakeCancellable = keepAwake.$isActive
            .dropFirst()
            .sink { [weak self] awake in
                Task { @MainActor in self?.keepAwakeStateChanged(awake) }
            }
    }

    func refreshPermissionStatus() {
        lockPermissionGranted = CGPreflightPostEventAccess()
        if lockPermissionGranted { lastError = nil }
    }

    func requestLockPermission() {
        lockPermissionGranted = CGRequestPostEventAccess()
        if !lockPermissionGranted {
            lastError = "Allow GrorPo in System Settings → Privacy & Security → Accessibility, then click Check Again."
        } else {
            lastError = nil
        }
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func activateAndLock() {
        refreshPermissionStatus()
        guard lockPermissionGranted else {
            requestLockPermission()
            return
        }

        if !isActive {
            previousKeepAwake = KeepAwakeSnapshot(
                wasActive: keepAwake.isActive,
                duration: keepAwake.duration,
                customMinutes: keepAwake.customMinutes,
                keptDisplayAwake: keepAwake.keepDisplayAwake
            )
        }
        keepAwake.keepDisplayAwake = false
        keepAwake.start(replacingExisting: true)
        guard keepAwake.isActive else {
            lastError = keepAwake.lastError ?? "macOS could not keep this Mac awake."
            restorePreviousKeepAwakeState()
            return
        }

        isActive = true
        isLocking = true
        observedLockedSession = false
        lastError = nil

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            guard Self.postSystemLockShortcut() else {
                self.lastError = "The lock shortcut could not be sent. Check Accessibility permission and try again."
                self.stop()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.isLocking = false
            }
        }
    }

    func stop() {
        isActive = false
        isLocking = false
        observedLockedSession = false
        restorePreviousKeepAwakeState()
    }

    private func sessionDidLock() {
        guard isActive else { return }
        observedLockedSession = true
        isLocking = false
    }

    private func sessionDidUnlock() {
        guard isActive, observedLockedSession, stopsOnUnlock else { return }
        stop()
    }

    private func keepAwakeStateChanged(_ awake: Bool) {
        guard isActive, !awake else { return }
        isActive = false
        isLocking = false
        observedLockedSession = false
        if let snapshot = previousKeepAwake {
            keepAwake.duration = snapshot.duration
            keepAwake.customMinutes = snapshot.customMinutes
            keepAwake.keepDisplayAwake = snapshot.keptDisplayAwake
        }
        previousKeepAwake = nil
        lastError = "Secure Work ended because the Keep Awake duration finished."
    }

    private func restorePreviousKeepAwakeState() {
        guard let snapshot = previousKeepAwake else {
            keepAwake.stop()
            return
        }
        previousKeepAwake = nil
        keepAwake.duration = snapshot.duration
        keepAwake.customMinutes = snapshot.customMinutes
        keepAwake.keepDisplayAwake = snapshot.keptDisplayAwake
        if snapshot.wasActive { keepAwake.start(replacingExisting: true) }
        else { keepAwake.stop() }
    }

    private static func postSystemLockShortcut() -> Bool {
        guard CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(
                keyboardEventSource: source,
                virtualKey: CGKeyCode(kVK_ANSI_Q),
                keyDown: true
              ),
              let keyUp = CGEvent(
                keyboardEventSource: source,
                virtualKey: CGKeyCode(kVK_ANSI_Q),
                keyDown: false
              ) else { return false }
        keyDown.flags = [.maskCommand, .maskControl]
        keyUp.flags = [.maskCommand, .maskControl]
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }

    private struct KeepAwakeSnapshot {
        let wasActive: Bool
        let duration: KeepAwakeDuration
        let customMinutes: Int
        let keptDisplayAwake: Bool
    }
}
