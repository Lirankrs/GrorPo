import XCTest
@testable import GrorPo

final class ShakeGestureDetectorTests: XCTestCase {
    func testOrdinarySlowHorizontalMovementDoesNotTrigger() {
        var detector = ShakeGestureDetector(thresholds: .preset(.medium))
        let samples = stride(from: 0, through: 8, by: 1).map {
            PointerSample(timestamp: Double($0) * 0.12, x: Double($0) * 12, y: 20)
        }
        XCTAssertFalse(samples.contains { detector.process($0) })
    }

    func testSingleDirectionChangeDoesNotTrigger() {
        var detector = ShakeGestureDetector(thresholds: .preset(.medium))
        let samples = [
            PointerSample(timestamp: 0.00, x: 0, y: 0),
            PointerSample(timestamp: 0.05, x: 55, y: 1),
            PointerSample(timestamp: 0.10, x: 10, y: 2),
            PointerSample(timestamp: 0.15, x: -20, y: 2)
        ]
        XCTAssertFalse(samples.contains { detector.process($0) })
    }

    func testVerySmallJitterDoesNotTrigger() {
        var detector = ShakeGestureDetector(thresholds: .preset(.high))
        let xs: [Double] = [0, 3, -2, 4, -3, 2, -1, 3, 0]
        let triggered = xs.enumerated().contains { index, x in
            detector.process(PointerSample(timestamp: Double(index) * 0.035, x: x, y: Double(index % 2)))
        }
        XCTAssertFalse(triggered)
    }

    func testFastLeftRightLeftRightTriggers() {
        var detector = ShakeGestureDetector(thresholds: .preset(.medium))
        XCTAssertTrue(processValidShake(&detector, startingAt: 0))
    }

    func testCooldownPreventsDuplicateTrigger() {
        var detector = ShakeGestureDetector(thresholds: .preset(.medium))
        XCTAssertTrue(processValidShake(&detector, startingAt: 0))
        XCTAssertFalse(processValidShake(&detector, startingAt: 0.30))
        XCTAssertTrue(processValidShake(&detector, startingAt: 1.30))
    }

    func testSensitivityThresholdsArePredictable() {
        var low = ShakeGestureDetector(thresholds: .preset(.low))
        var medium = ShakeGestureDetector(thresholds: .preset(.medium))
        let samples = shakeSamples(startingAt: 0)
        XCTAssertFalse(samples.contains { low.process($0) }, "Low sensitivity requires an additional reversal")
        XCTAssertTrue(samples.contains { medium.process($0) })
        XCTAssertGreaterThan(ShakeThresholds.preset(.low).minimumTotalDistance, ShakeThresholds.preset(.high).minimumTotalDistance)
        XCTAssertGreaterThan(ShakeThresholds.preset(.low).minimumPeakVelocity, ShakeThresholds.preset(.high).minimumPeakVelocity)
    }

    private func processValidShake(_ detector: inout ShakeGestureDetector, startingAt time: TimeInterval) -> Bool {
        shakeSamples(startingAt: time).contains { detector.process($0) }
    }

    private func shakeSamples(startingAt time: TimeInterval) -> [PointerSample] {
        [0, 52, -8, 56, -12].enumerated().map { index, x in
            PointerSample(timestamp: time + Double(index) * 0.05, x: Double(x), y: Double(index % 2))
        }
    }
}
