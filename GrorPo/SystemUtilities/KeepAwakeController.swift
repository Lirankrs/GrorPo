import Combine
import Foundation
import IOKit.pwr_mgt

enum KeepAwakeDuration: Int, CaseIterable, Identifiable, Sendable {
    case thirtyMinutes = 1_800
    case oneHour = 3_600
    case twoHours = 7_200
    case custom = -1
    case indefinite = 0

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .thirtyMinutes: "30 Minutes"
        case .oneHour: "1 Hour"
        case .twoHours: "2 Hours"
        case .custom: "Custom Minutes"
        case .indefinite: "Indefinite"
        }
    }
}

@MainActor
final class KeepAwakeController: ObservableObject {
    @Published private(set) var isActive = false
    @Published var duration: KeepAwakeDuration = .indefinite
    @Published var customMinutes = 45
    @Published var keepDisplayAwake = false
    @Published private(set) var remainingSeconds: Int?
    @Published private(set) var lastError: String?

    private var assertionID = IOPMAssertionID(kIOPMNullAssertionID)
    private var expiresAt: Date?
    private var timer: Timer?

    var configuredDurationSeconds: Int? {
        switch duration {
        case .indefinite:
            nil
        case .custom:
            min(max(customMinutes, 1), 10_080) * 60
        default:
            duration.rawValue
        }
    }

    var statusText: String {
        guard isActive else { return "The Mac follows its normal energy settings" }
        guard let remainingSeconds else { return "Awake until you turn it off" }
        let minutes = max(1, Int(ceil(Double(remainingSeconds) / 60)))
        return "Awake for \(minutes) more minute\(minutes == 1 ? "" : "s")"
    }

    func setActive(_ active: Bool) {
        active ? start() : stop()
    }

    func applyConfigurationChange() {
        guard isActive else { return }
        start(replacingExisting: true)
    }

    func start(replacingExisting: Bool = false) {
        if replacingExisting { releaseAssertion() }
        guard assertionID == kIOPMNullAssertionID else { return }

        let type = keepDisplayAwake
            ? kIOPMAssertionTypePreventUserIdleDisplaySleep
            : kIOPMAssertionTypePreventUserIdleSystemSleep
        var newID = IOPMAssertionID(kIOPMNullAssertionID)
        let result = IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "GrorPo Keep Awake" as CFString,
            &newID
        )
        guard result == kIOReturnSuccess else {
            lastError = "macOS could not start Keep Awake (\(result))."
            isActive = false
            return
        }

        assertionID = newID
        isActive = true
        lastError = nil
        expiresAt = configuredDurationSeconds.map { .now.addingTimeInterval(Double($0)) }
        updateRemainingTime()
        startTimerIfNeeded()
    }

    func stop() {
        releaseAssertion()
        timer?.invalidate()
        timer = nil
        expiresAt = nil
        remainingSeconds = nil
        isActive = false
    }

    private func releaseAssertion() {
        guard assertionID != kIOPMNullAssertionID else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = IOPMAssertionID(kIOPMNullAssertionID)
    }

    private func startTimerIfNeeded() {
        timer?.invalidate()
        guard expiresAt != nil else {
            timer = nil
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateRemainingTime() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    private func updateRemainingTime() {
        guard let expiresAt else {
            remainingSeconds = nil
            return
        }
        let remaining = Int(expiresAt.timeIntervalSinceNow.rounded(.up))
        if remaining <= 0 { stop() }
        else { remainingSeconds = remaining }
    }
}
