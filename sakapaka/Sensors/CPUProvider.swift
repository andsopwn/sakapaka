import Foundation
import Darwin

struct CPUTickSnapshot: Equatable, Sendable {
    let user: UInt32
    let system: UInt32
    let idle: UInt32
    let nice: UInt32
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
        let user = UInt64(current.user &- previous.user)
        let system = UInt64(current.system &- previous.system)
        let idle = UInt64(current.idle &- previous.idle)
        let nice = UInt64(current.nice &- previous.nice)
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

    private static let host = mach_host_self()
    private var previousSnapshot: CPUTickSnapshot?

    mutating func sample() -> [MetricValue] {
        guard let current = Self.readTicks() else {
            return [.unavailable(.cpu)]
        }

        defer { previousSnapshot = current }
        guard let previousSnapshot else { return [.unavailable(.cpu)] }

        return [Self.metricValue(
            breakdown: CPUUsageCalculator.breakdown(previous: previousSnapshot, current: current),
            loadAverages: Self.readLoadAverages(),
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            updatedAt: Date()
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
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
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
