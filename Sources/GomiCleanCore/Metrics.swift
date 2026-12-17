import Darwin
import Foundation
import IOKit.ps

/// Percentages range from 0 to 100. Sizes are bytes. Missing readings stay nil.
public struct SystemMetrics: Sendable {
    public var cpuPercent: Double?
    public var memoryUsed: Int64?
    public var memoryTotal: Int64?
    public var diskAvailable: Int64?
    public var diskTotal: Int64?
    public var batteryPercent: Int?
    public var charging: Bool?

    public init(
        cpuPercent: Double? = nil, memoryUsed: Int64? = nil, memoryTotal: Int64? = nil,
        diskAvailable: Int64? = nil, diskTotal: Int64? = nil,
        batteryPercent: Int? = nil, charging: Bool? = nil
    ) {
        self.cpuPercent = cpuPercent
        self.memoryUsed = memoryUsed
        self.memoryTotal = memoryTotal
        self.diskAvailable = diskAvailable
        self.diskTotal = diskTotal
        self.batteryPercent = batteryPercent
        self.charging = charging
    }
}

/// Timer-free readings. A widget takes a single snapshot without a CPU baseline.
public actor MetricsSampler {
    private var previousCPU: (ticks: CPUTicks, time: ContinuousClock.Instant)?
    private var nextRefresh: ContinuousClock.Instant?
    private var metrics = SystemMetrics(memoryTotal: Int64(ProcessInfo.processInfo.physicalMemory))

    public init() {}

    public func sample(minimumInterval: Duration = .zero) -> SystemMetrics {
        if let previousCPU, ContinuousClock.now - previousCPU.time < minimumInterval { return metrics }
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let now = ContinuousClock.now
        let ticks = CPUTicks.read(host)
        // Avoid averaging over a long period spent away from the dashboard.
        if let previousCPU, now - previousCPU.time <= .seconds(10) {
            metrics.cpuPercent = ticks?.usage(since: previousCPU.ticks)
        } else {
            metrics.cpuPercent = nil
        }
        previousCPU = ticks.map { ($0, now) }
        metrics.memoryUsed = metrics.memoryTotal.flatMap { Self.readMemory(host, total: $0) }

        if now >= (nextRefresh ?? now) {
            Self.updateStorageAndPower(&metrics)
            nextRefresh = now + .seconds(15)
        }
        return metrics
    }

    public static func snapshot() -> SystemMetrics {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        var snapshot = SystemMetrics(memoryUsed: readMemory(host, total: total), memoryTotal: total)
        updateStorageAndPower(&snapshot)
        return snapshot
    }

    private static func updateStorageAndPower(_ metrics: inout SystemMetrics) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let volume = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        metrics.diskAvailable = volume?.volumeAvailableCapacity.map(Int64.init)
        metrics.diskTotal = volume?.volumeTotalCapacity.map(Int64.init)
        let battery = Battery.read()
        metrics.batteryPercent = battery?.percent
        metrics.charging = battery?.charging
    }

    private static func readMemory(_ host: host_t, total: Int64) -> Int64? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard status == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        return estimatedMemory(stats, pageSize: Int64(pageSize), total: total)
    }

    static func estimatedMemory(_ stats: vm_statistics64_data_t, pageSize: Int64, total: Int64) -> Int64 {
        // Approximate app memory with non-purgeable anonymous pages. Exclude file cache.
        let app = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        let used = app + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        return min(total, used * pageSize)
    }
}

struct CPUTicks {
    let user, system, idle, nice: UInt32

    static func read(_ host: host_t) -> CPUTicks? {
        var load = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(CPU_STATE_MAX)
        let status = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = load.cpu_ticks
        return CPUTicks(user: user, system: system, idle: idle, nice: nice)
    }

    func usage(since last: CPUTicks) -> Double? {
        // Each underlying 32-bit counter can wrap independently.
        let busy = Double(user &- last.user) + Double(system &- last.system) + Double(nice &- last.nice)
        let total = busy + Double(idle &- last.idle)
        return total > 0 ? 100 * busy / total : nil
    }
}

struct Battery {
    let percent: Int
    let charging: Bool?

    init?(_ info: NSDictionary) {
        guard info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              info[kIOPSIsPresentKey] as? Bool != false,
              let current = info[kIOPSCurrentCapacityKey] as? Int, current >= 0,
              let maximum = info[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { return nil }
        percent = Int((100 * Double(min(current, maximum)) / Double(maximum)).rounded())
        charging = info[kIOPSIsChargingKey] as? Bool
    }

    static func read() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() else { return nil }
        for source in sources as NSArray {
            guard let details = IOPSGetPowerSourceDescription(info, source as CFTypeRef)?.takeUnretainedValue()
            else { continue }
            if let battery = Battery(details as NSDictionary) { return battery }
        }
        return nil
    }
}
