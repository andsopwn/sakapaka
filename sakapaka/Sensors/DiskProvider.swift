import Foundation

struct DiskProvider: MetricProvider {
    var providedKinds: [MetricKind] { [.disk] }

    mutating func sample() -> [MetricValue] {
        guard let readout = Self.readDiskReadout() else {
            return [.unavailable(.disk)]
        }
        return [Self.metricValue(
            usedBytes: readout.usedBytes,
            availableBytes: readout.availableBytes,
            totalBytes: readout.totalBytes,
            updatedAt: Date()
        )]
    }

    static func metricValue(
        usedBytes: Double,
        availableBytes: Double,
        totalBytes: Double,
        updatedAt: Date
    ) -> MetricValue {
        let percent = totalBytes > 0
            ? min(100, max(0, usedBytes / totalBytes * 100))
            : 0

        return MetricValue(
            kind: .disk,
            value: percent,
            unit: "%",
            state: .available,
            updatedAt: updatedAt,
            components: [
                "usedBytes": usedBytes,
                "availableBytes": availableBytes,
                "totalBytes": totalBytes
            ]
        )
    }

    private static func readDiskReadout() -> DiskReadout? {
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
        return DiskReadout(
            usedBytes: Double(used),
            availableBytes: Double(available),
            totalBytes: Double(total)
        )
    }
}

private struct DiskReadout {
    let usedBytes: Double
    let availableBytes: Double
    let totalBytes: Double
}
