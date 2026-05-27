import Foundation
import Darwin

struct CPUTickSnapshot: Equatable, Sendable {
    let user: UInt64
    let system: UInt64
    let idle: UInt64
    let nice: UInt64
}

enum CPUUsageCalculator {
    static func usagePercent(previous: CPUTickSnapshot, current: CPUTickSnapshot) -> Double {
        let user = current.user.saturatingSubtract(previous.user)
        let system = current.system.saturatingSubtract(previous.system)
        let idle = current.idle.saturatingSubtract(previous.idle)
        let nice = current.nice.saturatingSubtract(previous.nice)
        let total = user + system + idle + nice
        guard total > 0 else {
            return 0
        }
        return Double(total - idle) / Double(total) * 100
    }
}

struct CPUProvider: MetricProvider {
    var providedKinds: [MetricKind] { [.cpu] }

    private var previousSnapshot: CPUTickSnapshot?

    mutating func sample() -> [MetricValue] {
        guard let current = Self.readTicks() else {
            return [.unavailable(.cpu)]
        }

        let usage: Double
        if let previousSnapshot {
            usage = CPUUsageCalculator.usagePercent(previous: previousSnapshot, current: current)
        } else {
            usage = 0
        }
        previousSnapshot = current

        return [MetricValue(kind: .cpu, value: usage, unit: "%", state: .available, updatedAt: Date())]
    }

    private static func readTicks() -> CPUTickSnapshot? {
        var processorCount: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &processorCount,
            &cpuInfo,
            &cpuInfoCount
        )

        guard result == KERN_SUCCESS, let cpuInfo else {
            return nil
        }

        defer {
            let byteCount = vm_size_t(Int(cpuInfoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), byteCount)
        }

        var user: UInt64 = 0
        var system: UInt64 = 0
        var idle: UInt64 = 0
        var nice: UInt64 = 0
        let stride = Int(CPU_STATE_MAX)

        for index in 0..<Int(processorCount) {
            let base = index * stride
            user += UInt64(max(0, cpuInfo[base + Int(CPU_STATE_USER)]))
            system += UInt64(max(0, cpuInfo[base + Int(CPU_STATE_SYSTEM)]))
            idle += UInt64(max(0, cpuInfo[base + Int(CPU_STATE_IDLE)]))
            nice += UInt64(max(0, cpuInfo[base + Int(CPU_STATE_NICE)]))
        }

        return CPUTickSnapshot(user: user, system: system, idle: idle, nice: nice)
    }
}

private extension UInt64 {
    func saturatingSubtract(_ other: UInt64) -> UInt64 {
        self >= other ? self - other : 0
    }
}
