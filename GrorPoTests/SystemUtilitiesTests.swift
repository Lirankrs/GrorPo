import Foundation
import XCTest

@testable import GrorPo

final class SystemUtilitiesTests: XCTestCase {
    func testCPUUsageUsesDeltaAndExcludesIdleTime() {
        let previous = CPUTickSnapshot(user: 100, system: 50, idle: 700, nice: 10)
        let current = CPUTickSnapshot(user: 140, system: 70, idle: 730, nice: 10)

        XCTAssertEqual(
            SystemMetricsMath.cpuUsage(previous: previous, current: current)!,
            66.666_666_666_7,
            accuracy: 0.000_1
        )
    }

    func testCPUUsageRejectsSnapshotsThatMoveBackwards() {
        let previous = CPUTickSnapshot(user: 100, system: 50, idle: 700, nice: 10)
        let current = CPUTickSnapshot(user: 10, system: 5, idle: 70, nice: 1)
        XCTAssertNil(SystemMetricsMath.cpuUsage(previous: previous, current: current))
    }

    func testSpeedConversionUsesDecimalMegabits() {
        XCTAssertEqual(
            SpeedTestMath.megabitsPerSecond(bytes: 10_000_000, duration: 2)!,
            40,
            accuracy: 0.000_1
        )
        XCTAssertNil(SpeedTestMath.megabitsPerSecond(bytes: 1_000, duration: 0))
    }

    func testKeepAwakeDurationsAreExplicit() {
        XCTAssertEqual(KeepAwakeDuration.thirtyMinutes.rawValue, 1_800)
        XCTAssertEqual(KeepAwakeDuration.twoHours.rawValue, 7_200)
        XCTAssertEqual(KeepAwakeDuration.custom.rawValue, -1)
        XCTAssertEqual(KeepAwakeDuration.indefinite.rawValue, 0)
    }

    @MainActor
    func testKeepAwakeAcceptsCustomMinutes() {
        let controller = KeepAwakeController()
        controller.duration = .custom
        controller.customMinutes = 17
        XCTAssertEqual(controller.configuredDurationSeconds, 1_020)

        controller.customMinutes = 0
        XCTAssertEqual(controller.configuredDurationSeconds, 60)
    }

    @MainActor
    func testKeepAwakeAssertionStartsAndReleases() {
        let controller = KeepAwakeController()
        controller.duration = .thirtyMinutes
        controller.start()
        XCTAssertTrue(controller.isActive)
        XCTAssertNil(controller.lastError)
        controller.stop()
        XCTAssertFalse(controller.isActive)
    }

    @MainActor
    func testSystemMetricsRefreshCompletes() {
        let monitor = SystemMetricsMonitor()
        monitor.refresh()
        XCTAssertNotNil(monitor.lastUpdatedAt)
    }

    func testBatteryStatusFormatsRemainingTime() {
        let battery = BatterySnapshot(
            percentage: 61,
            isCharging: false,
            isOnACPower: false,
            timeRemaining: 5_640
        )
        XCTAssertEqual(battery.statusText, "1h 34m remaining")
    }
}
