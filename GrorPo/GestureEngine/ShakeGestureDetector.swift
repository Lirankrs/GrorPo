import Foundation

struct PointerSample: Equatable, Sendable {
    var timestamp: TimeInterval
    var x: Double
    var y: Double
}

struct ShakeThresholds: Equatable, Sendable {
    var requiredReversals: Int
    var maximumDuration: TimeInterval
    var minimumSegmentDistance: Double
    var minimumTotalDistance: Double
    var minimumPeakVelocity: Double
    var maximumVerticalRatio: Double
    var cooldown: TimeInterval

    static func preset(_ sensitivity: ShakeSensitivity, preferences: AppPreferences? = nil) -> ShakeThresholds {
        switch sensitivity {
        case .low:
            return ShakeThresholds(requiredReversals: 4, maximumDuration: 0.44, minimumSegmentDistance: 22, minimumTotalDistance: 175, minimumPeakVelocity: 520, maximumVerticalRatio: 0.75, cooldown: 1.0)
        case .medium:
            return ShakeThresholds(requiredReversals: 3, maximumDuration: 0.50, minimumSegmentDistance: 17, minimumTotalDistance: 130, minimumPeakVelocity: 380, maximumVerticalRatio: 0.9, cooldown: 1.0)
        case .high:
            return ShakeThresholds(requiredReversals: 3, maximumDuration: 0.58, minimumSegmentDistance: 11, minimumTotalDistance: 88, minimumPeakVelocity: 240, maximumVerticalRatio: 1.1, cooldown: 0.85)
        case .custom:
            let value = preferences ?? AppPreferences()
            return ShakeThresholds(
                requiredReversals: max(2, value.customShakeReversals),
                maximumDuration: max(0.25, min(1.0, value.customShakeWindow)),
                minimumSegmentDistance: max(6, value.customShakeDistance / Double(max(3, value.customShakeReversals + 1))),
                minimumTotalDistance: max(40, value.customShakeDistance),
                minimumPeakVelocity: 260,
                maximumVerticalRatio: 1.0,
                cooldown: 1.0
            )
        }
    }
}

struct ShakeDebugState: Equatable, Sendable {
    var sampleCount = 0
    var directionReversals = 0
    var horizontalDistance = 0.0
    var verticalDistance = 0.0
    var peakVelocity = 0.0
    var score = 0.0
    var lastTriggeredAt: TimeInterval?
}

struct ShakeGestureDetector: Sendable {
    var thresholds: ShakeThresholds
    private(set) var debugState = ShakeDebugState()

    private var samples: [PointerSample] = []
    private var currentDirection = 0
    private var currentSegmentDistance = 0.0
    private var lastTriggerTimestamp: TimeInterval = -.infinity

    init(thresholds: ShakeThresholds) {
        self.thresholds = thresholds
    }

    mutating func process(_ sample: PointerSample) -> Bool {
        guard sample.timestamp - lastTriggerTimestamp >= thresholds.cooldown else {
            debugState.lastTriggeredAt = lastTriggerTimestamp.isFinite ? lastTriggerTimestamp : nil
            return false
        }

        prune(before: sample.timestamp - thresholds.maximumDuration)

        guard let previous = samples.last else {
            samples.append(sample)
            updateDebug()
            return false
        }

        let elapsed = sample.timestamp - previous.timestamp
        guard elapsed > 0, elapsed < 0.2 else {
            reset(keepingLastTrigger: true)
            samples = [sample]
            updateDebug()
            return false
        }

        let deltaX = sample.x - previous.x
        let deltaY = sample.y - previous.y
        let absoluteX = abs(deltaX)
        let absoluteY = abs(deltaY)
        samples.append(sample)

        guard absoluteX >= 1.5 else {
            updateDebug(addX: absoluteX, addY: absoluteY, velocity: absoluteX / elapsed)
            return false
        }

        let direction = deltaX > 0 ? 1 : -1
        if currentDirection == 0 {
            currentDirection = direction
            currentSegmentDistance = absoluteX
        } else if direction == currentDirection {
            currentSegmentDistance += absoluteX
        } else if currentSegmentDistance >= thresholds.minimumSegmentDistance {
            debugState.directionReversals += 1
            currentDirection = direction
            currentSegmentDistance = absoluteX
        } else {
            // Tiny counter-movements are jitter; fold them into the active segment.
            currentSegmentDistance = max(0, currentSegmentDistance - absoluteX)
        }

        updateDebug(addX: absoluteX, addY: absoluteY, velocity: absoluteX / elapsed)

        let duration = (samples.last?.timestamp ?? sample.timestamp) - (samples.first?.timestamp ?? sample.timestamp)
        let horizontalEnough = debugState.horizontalDistance >= thresholds.minimumTotalDistance
        let verticalRatio = debugState.verticalDistance / max(1, debugState.horizontalDistance)
        let horizontalIntent = verticalRatio <= thresholds.maximumVerticalRatio
        let fastEnough = debugState.peakVelocity >= thresholds.minimumPeakVelocity
        let reversedEnough = debugState.directionReversals >= thresholds.requiredReversals

        debugState.score = min(1, min(
            Double(debugState.directionReversals) / Double(thresholds.requiredReversals),
            min(debugState.horizontalDistance / thresholds.minimumTotalDistance,
                debugState.peakVelocity / thresholds.minimumPeakVelocity)
        ))

        guard duration <= thresholds.maximumDuration,
              horizontalEnough, horizontalIntent, fastEnough, reversedEnough else { return false }

        lastTriggerTimestamp = sample.timestamp
        let triggeredAt = sample.timestamp
        reset(keepingLastTrigger: true)
        debugState.lastTriggeredAt = triggeredAt
        debugState.score = 1
        return true
    }

    mutating func updateThresholds(_ newValue: ShakeThresholds) {
        thresholds = newValue
        reset(keepingLastTrigger: true)
    }

    mutating func reset(keepingLastTrigger: Bool = false) {
        samples.removeAll(keepingCapacity: true)
        currentDirection = 0
        currentSegmentDistance = 0
        debugState = ShakeDebugState(lastTriggeredAt: keepingLastTrigger && lastTriggerTimestamp.isFinite ? lastTriggerTimestamp : nil)
        if !keepingLastTrigger { lastTriggerTimestamp = -.infinity }
    }

    private mutating func prune(before cutoff: TimeInterval) {
        guard let firstIndex = samples.firstIndex(where: { $0.timestamp >= cutoff }) else {
            if !samples.isEmpty { reset(keepingLastTrigger: true) }
            return
        }
        guard firstIndex > 0 else { return }
        samples.removeFirst(firstIndex)
        rebuildMetrics()
    }

    private mutating func rebuildMetrics() {
        let existing = samples
        samples.removeAll(keepingCapacity: true)
        currentDirection = 0
        currentSegmentDistance = 0
        debugState = ShakeDebugState(lastTriggeredAt: lastTriggerTimestamp.isFinite ? lastTriggerTimestamp : nil)
        for sample in existing {
            if let previous = samples.last {
                let dx = sample.x - previous.x
                let dy = sample.y - previous.y
                let dt = max(0.001, sample.timestamp - previous.timestamp)
                let direction = dx > 0 ? 1 : -1
                if abs(dx) >= 1.5 {
                    if currentDirection == 0 {
                        currentDirection = direction
                        currentSegmentDistance = abs(dx)
                    } else if direction == currentDirection {
                        currentSegmentDistance += abs(dx)
                    } else if currentSegmentDistance >= thresholds.minimumSegmentDistance {
                        debugState.directionReversals += 1
                        currentDirection = direction
                        currentSegmentDistance = abs(dx)
                    }
                }
                updateDebug(addX: abs(dx), addY: abs(dy), velocity: abs(dx) / dt)
            }
            samples.append(sample)
        }
    }

    private mutating func updateDebug(addX: Double = 0, addY: Double = 0, velocity: Double = 0) {
        debugState.sampleCount = samples.count
        debugState.horizontalDistance += addX
        debugState.verticalDistance += addY
        debugState.peakVelocity = max(debugState.peakVelocity, velocity)
    }
}
