import Foundation
import Darwin

struct MemoryProvider: MetricProvider {
    var providedKinds: [MetricKind] { [.memory] }

    mutating func sample() -> [MetricValue] {
        guard let percent = Self.readUsedPercent() else {
            return [.unavailable(.memory)]
        }
        return [MetricValue(kind: .memory, value: percent, unit: "%", state: .available, updatedAt: Date())]
    }

    private static func readUsedPercent() -> Double? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, reboundPointer, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return nil
        }

        var pageSize: vm_size_t = 0
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS, pageSize > 0 else {
            return nil
        }

        let usedPages = UInt64(stats.active_count)
            + UInt64(stats.wire_count)
            + UInt64(stats.compressor_page_count)
        let usedBytes = usedPages * UInt64(pageSize)
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        guard totalBytes > 0 else {
            return nil
        }

        return min(100, max(0, Double(usedBytes) / Double(totalBytes) * 100))
    }
}
