import Foundation
import Darwin

struct CPUTickSnapshot: Equatable, Sendable {
    let user: UInt64
    let system: UInt64
    let idle: UInt64
    let nice: UInt64
}

struct CPUUsageBreakdown: Equatable, Sendable {
    let totalPercent: Double
    let userPercent: Double
    let systemPercent: Double
    let idlePercent: Double
}

enum CPUUsageCalculator {
    static func usagePercent(previous: CPUTickSnapshot, current: CPUTickSnapshot) -> Double {
        breakdown(previous: previous, current: current).totalPercent
    }

    static func breakdown(previous: CPUTickSnapshot, current: CPUTickSnapshot) -> CPUUsageBreakdown {
        let user = current.user.saturatingSubtract(previous.user)
        let system = current.system.saturatingSubtract(previous.system)
        let idle = current.idle.saturatingSubtract(previous.idle)
        let nice = current.nice.saturatingSubtract(previous.nice)
        let total = user + system + idle + nice
        guard total > 0 else {
            return CPUUsageBreakdown(totalPercent: 0, userPercent: 0, systemPercent: 0, idlePercent: 100)
        }

        let totalDouble = Double(total)
        let idlePercent = Double(idle) / totalDouble * 100
        return CPUUsageBreakdown(
            totalPercent: Double(total - idle) / totalDouble * 100,
            userPercent: Double(user + nice) / totalDouble * 100,
            systemPercent: Double(system) / totalDouble * 100,
            idlePercent: idlePercent
        )
    }
}

struct CPUProvider: MetricProvider {
    var providedKinds: [MetricKind] { [.cpu] }

    private var previousSnapshot: CPUTickSnapshot?

    mutating func sample() -> [MetricValue] {
        guard let current = Self.readTicks() else {
            return [.unavailable(.cpu)]
        }

        let sampledAt = Date()
        let breakdown: CPUUsageBreakdown
        if let previousSnapshot {
            breakdown = CPUUsageCalculator.breakdown(previous: previousSnapshot, current: current)
        } else {
            breakdown = CPUUsageBreakdown(totalPercent: 0, userPercent: 0, systemPercent: 0, idlePercent: 100)
        }
        previousSnapshot = current

        return [Self.metricValue(
            breakdown: breakdown,
            loadAverages: Self.readLoadAverages(),
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            updatedAt: sampledAt
        )]
    }

    static func metricValue(
        breakdown: CPUUsageBreakdown,
        loadAverages: [Double],
        uptimeSeconds: TimeInterval,
        updatedAt: Date
    ) -> MetricValue {
        MetricValue(
            kind: .cpu,
            value: breakdown.totalPercent,
            unit: "%",
            state: .available,
            updatedAt: updatedAt,
            components: [
                "user": breakdown.userPercent,
                "system": breakdown.systemPercent,
                "idle": breakdown.idlePercent,
                "load1": loadAverages.indices.contains(0) ? loadAverages[0] : 0,
                "load5": loadAverages.indices.contains(1) ? loadAverages[1] : 0,
                "load15": loadAverages.indices.contains(2) ? loadAverages[2] : 0,
                "uptimeSeconds": uptimeSeconds
            ]
        )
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

    private static func readLoadAverages() -> [Double] {
        var loadAverages = [Double](repeating: 0, count: 3)
        let count = getloadavg(&loadAverages, Int32(loadAverages.count))
        guard count > 0 else {
            return [0, 0, 0]
        }
        return loadAverages
    }
}

private extension UInt64 {
    func saturatingSubtract(_ other: UInt64) -> UInt64 {
        self >= other ? self - other : 0
    }
}
