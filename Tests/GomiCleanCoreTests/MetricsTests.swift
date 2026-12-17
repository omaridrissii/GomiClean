import Darwin
import Foundation
import IOKit.ps
import Testing
@testable import GomiCleanCore

struct MetricsTests {
    @Test func cpuUsesOnlyIntervalAndIncludesNiceTime() {
        let last = CPUTicks(user: 100, system: 12, idle: 5, nice: 0)
        let current = CPUTicks(user: 102, system: 13, idle: 11, nice: 1)
        #expect(current.usage(since: last) == 40)
        #expect(current.usage(since: current) == nil)
    }

    @Test func cpuHandlesCounterWrap() {
        let last = CPUTicks(user: .max, system: 0, idle: .max - 1, nice: 0)
        let current = CPUTicks(user: 0, system: 0, idle: 1, nice: 0)
        #expect(current.usage(since: last) == 25)
    }

    @Test func memoryCountsPhysicalCompressorPagesAndExcludesCache() {
        var stats = vm_statistics64_data_t()
        stats.internal_page_count = 20
        stats.purgeable_count = 2
        stats.wire_count = 3
        stats.external_page_count = 42
        stats.compressor_page_count = 4
        stats.total_uncompressed_pages_in_compressor = 8
        let used = MetricsSampler.estimatedMemory(stats, pageSize: 16384, total: 1_000_000)
        #expect(used == 25 * 16384)
        #expect(MetricsSampler.estimatedMemory(stats, pageSize: 4096, total: 4096) == 4096)
    }

    @Test func incompleteOrExternalPowerSourceIsNotALaptopBattery() {
        let source: NSMutableDictionary = [
            kIOPSTypeKey: kIOPSUPSType, kIOPSCurrentCapacityKey: 2, kIOPSMaxCapacityKey: 3
        ]
        #expect(Battery(source) == nil)
        source[kIOPSTypeKey] = kIOPSInternalBatteryType
        #expect(Battery(source)?.percent == 67)
        #expect(Battery(source)?.charging == nil)
        source[kIOPSIsChargingKey] = true
        #expect(Battery(source)?.charging == true)
        source[kIOPSIsPresentKey] = false
        #expect(Battery(source) == nil)
        source[kIOPSIsPresentKey] = true
        source[kIOPSMaxCapacityKey] = 0
        #expect(Battery(source) == nil)
    }
}
