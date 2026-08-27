import AppKit
import Combine
import Foundation

@MainActor
final class ShakeGestureMonitor: ObservableObject {
    @Published private(set) var debugState = ShakeDebugState()
    var onShake: ((CGPoint) -> Void)?

    private let preferences: PreferencesStore
    private var detector: ShakeGestureDetector
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var cancellable: AnyCancellable?

    init(preferences: PreferencesStore) {
        self.preferences = preferences
        detector = ShakeGestureDetector(
            thresholds: .preset(preferences.value.shakeSensitivity, preferences: preferences.value)
        )
        cancellable = preferences.$value.sink { [weak self] value in
            guard let self else { return }
            detector.updateThresholds(.preset(value.shakeSensitivity, preferences: value))
        }
    }

    func start() {
        stop()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] event in
            self?.handle(event)
            return event
        }
        Log.gesture.info("Shake gesture monitor started")
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
    }

    private func handle(_ event: NSEvent) {
        guard preferences.value.shakeEnabled else { return }
        if let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           preferences.value.ignoredBundleIdentifiers.contains(bundleID) { return }

        let point = NSEvent.mouseLocation
        let sample = PointerSample(timestamp: event.timestamp, x: point.x, y: point.y)
        let triggered = detector.process(sample)
        debugState = detector.debugState
        if triggered {
            Log.gesture.info("Shake triggered with \(self.debugState.directionReversals) reversals")
            onShake?(point)
        }
    }
}
