import Foundation
import Darwin

struct MemoryProvider: MetricProvider {
    private static let host = mach_host_self()
    private static let pageSize = UInt64(getpagesize())
    private static let totalBytes = ProcessInfo.processInfo.physicalMemory

    var providedKinds: [MetricKind] { [.memory] }

    mutating func sample() -> [MetricValue] {
        guard let readout = Self.readMemoryReadout() else {
            return [.unavailable(.memory)]
        }
        return [Self.metricValue(
            usedBytes: readout.usedBytes,
            availableBytes: readout.availableBytes,
            totalBytes: readout.totalBytes,
            updatedAt: Date()
        )]
    }

    static func metricValue(
        usedBytes: UInt64,
        availableBytes: UInt64,
        totalBytes: UInt64,
        updatedAt: Date
    ) -> MetricValue {
        let percent = totalBytes > 0
            ? min(100, max(0, Double(usedBytes) / Double(totalBytes) * 100))
            : 0

        return MetricValue(
            kind: .memory,
            value: percent,
            unit: "%",
            state: .available,
            updatedAt: updatedAt,
            components: [
                "usedBytes": Double(usedBytes),
                "availableBytes": Double(availableBytes),
                "totalBytes": Double(totalBytes)
            ]
        )
    }

    private static func readMemoryReadout() -> MemoryReadout? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics64(host, HOST_VM_INFO64, reboundPointer, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return nil
        }

        let usedPages = UInt64(stats.active_count)
            + UInt64(stats.wire_count)
            + UInt64(stats.compressor_page_count)
        let usedBytes = usedPages * pageSize
        guard totalBytes > 0 else {
            return nil
        }

        let availableBytes = totalBytes > usedBytes ? totalBytes - usedBytes : 0
        return MemoryReadout(usedBytes: usedBytes, availableBytes: availableBytes, totalBytes: totalBytes)
    }
}

private struct MemoryReadout {
    let usedBytes: UInt64
    let availableBytes: UInt64
    let totalBytes: UInt64
}
