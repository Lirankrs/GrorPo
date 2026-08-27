import Combine
import Foundation
import IOKit
import IOKit.ps
import MachO

struct CPUTickSnapshot: Equatable, Sendable {
    let user: UInt64
    let system: UInt64
    let idle: UInt64
    let nice: UInt64

    var total: UInt64 { user + system + idle + nice }
}

struct BatterySnapshot: Equatable, Sendable {
    let percentage: Double
    let isCharging: Bool
    let isOnACPower: Bool
    let timeRemaining: TimeInterval?

    var statusText: String {
        if isCharging { return "Charging" }
        if isOnACPower { return "Power Adapter" }
        guard let timeRemaining else { return "On Battery" }
        let totalMinutes = max(0, Int(timeRemaining / 60))
        return "\(totalMinutes / 60)h \(totalMinutes % 60)m remaining"
    }
}

enum SystemMetricsMath {
    static func cpuUsage(previous: CPUTickSnapshot, current: CPUTickSnapshot) -> Double? {
        guard current.total >= previous.total, current.idle >= previous.idle else { return nil }
        let totalDelta = current.total - previous.total
        guard totalDelta > 0 else { return nil }
        let idleDelta = current.idle - previous.idle
        return min(100, max(0, Double(totalDelta - idleDelta) / Double(totalDelta) * 100))
    }
}

@MainActor
final class SystemMetricsMonitor: ObservableObject {
    @Published private(set) var cpuUsage: Double?
    @Published private(set) var gpuUsage: Double?
    @Published private(set) var battery: BatterySnapshot?
    @Published private(set) var lastUpdatedAt: Date?

    private var timer: Timer?
    private var previousCPUTicks: CPUTickSnapshot?

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        previousCPUTicks = nil
    }

    func refresh() {
        if let current = Self.readCPUTicks() {
            if let previousCPUTicks {
                cpuUsage = SystemMetricsMath.cpuUsage(previous: previousCPUTicks, current: current)
            }
            previousCPUTicks = current
        }
        gpuUsage = Self.readGPUUsage()
        battery = Self.readBattery()
        lastUpdatedAt = .now
    }

    private static func readCPUTicks() -> CPUTickSnapshot? {
        var load = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = withUnsafeBytes(of: load.cpu_ticks) { rawBuffer in
            Array(rawBuffer.bindMemory(to: UInt32.self))
        }
        guard ticks.count >= 4 else { return nil }
        return CPUTickSnapshot(
            user: UInt64(ticks[Int(CPU_STATE_USER)]),
            system: UInt64(ticks[Int(CPU_STATE_SYSTEM)]),
            idle: UInt64(ticks[Int(CPU_STATE_IDLE)]),
            nice: UInt64(ticks[Int(CPU_STATE_NICE)])
        )
    }

    private static func readGPUUsage() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var values: [Double] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let value = IORegistryEntryCreateCFProperty(
                service,
                "PerformanceStatistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] {
                for key in ["Device Utilization %", "GPU Activity(%)", "Renderer Utilization %"] {
                    if let number = value[key] as? NSNumber {
                        values.append(number.doubleValue)
                        break
                    }
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return values.max().map { min(100, max(0, $0)) }
    }

    private static func readBattery() -> BatterySnapshot? {
        guard let sourceInfo = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(sourceInfo)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(sourceInfo, source)?
                .takeUnretainedValue() as? [String: Any],
                  let current = description[kIOPSCurrentCapacityKey as String] as? NSNumber,
                  let maximum = description[kIOPSMaxCapacityKey as String] as? NSNumber,
                  maximum.doubleValue > 0
            else { continue }

            let state = description[kIOPSPowerSourceStateKey as String] as? String
            let charging = (description[kIOPSIsChargingKey as String] as? NSNumber)?.boolValue ?? false
            let estimate = IOPSGetTimeRemainingEstimate()
            let remaining = estimate > 0 && estimate != kIOPSTimeRemainingUnlimited
                ? estimate
                : nil
            return BatterySnapshot(
                percentage: min(100, max(0, current.doubleValue / maximum.doubleValue * 100)),
                isCharging: charging,
                isOnACPower: state == (kIOPSACPowerValue as String),
                timeRemaining: remaining
            )
        }
        return nil
    }
}
