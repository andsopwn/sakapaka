import Foundation

struct DiskProvider: MetricProvider {
    var providedKinds: [MetricKind] { [.disk] }

    mutating func sample() -> [MetricValue] {
        guard let percent = Self.readUsedPercent() else {
            return [.unavailable(.disk)]
        }
        return [MetricValue(kind: .disk, value: percent, unit: "%", state: .available, updatedAt: Date())]
    }

    private static func readUsedPercent() -> Double? {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage,
              total > 0 else {
            return nil
        }

        let used = max(0, Int64(total) - available)
        return min(100, max(0, Double(used) / Double(total) * 100))
    }
}
