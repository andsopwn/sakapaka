import AppKit
import Darwin

struct ProcessIdentity: Hashable, Sendable {
    let pid: pid_t
    let startedAtMicroseconds: Int64
}

struct TopProcess: Identifiable, Sendable {
    let id: ProcessIdentity
    let name: String
    let value: Double
}

struct ProcessSnapshot: Sendable {
    let sampledAtTicks: UInt64
    let counters: [ProcessIdentity: UInt64]

    func topProcesses(
        for kind: MetricKind,
        since previous: Self?,
        nameFor: (ProcessIdentity) -> String?
    ) -> [TopProcess]? {
        if kind == .cpu, !counters.isEmpty {
            guard let previous, !previous.counters.isEmpty else { return nil }
        }
        let ranked = counters.compactMap { id, counter -> (id: ProcessIdentity, value: Double)? in
            switch kind {
            case .cpu:
                guard let previous, sampledAtTicks > previous.sampledAtTicks,
                      let before = previous.counters[id], counter >= before else { return nil }
                let elapsedTicks = sampledAtTicks - previous.sampledAtTicks
                return (id, 100 * Double(counter - before) / Double(elapsedTicks))
            case .memory:
                return (id, Double(counter))
            default:
                return nil
            }
        }.sorted { lhs, rhs in
            lhs.value == rhs.value ? lhs.id.pid < rhs.id.pid : lhs.value > rhs.value
        }

        var rows: [TopProcess] = []
        for (id, value) in ranked {
            guard let name = nameFor(id) else { continue }
            rows.append(TopProcess(id: id, name: name, value: value))
            if rows.count == 3 { break }
        }
        return rows
    }
}

actor ProcessSampler {
    private var previousCPU: ProcessSnapshot?

    func sample(for kind: MetricKind) -> [TopProcess]? {
        guard kind == .cpu || kind == .memory else { return [] }
        let current = Self.snapshot(for: kind)
        guard !Task.isCancelled else { return [] }
        defer { previousCPU = kind == .cpu && !current.counters.isEmpty ? current : nil }
        return current.topProcesses(for: kind, since: previousCPU, nameFor: Self.currentName)
    }

    static func snapshot(for kind: MetricKind) -> ProcessSnapshot {
        let table = processTable()
        var counters: [ProcessIdentity: UInt64] = [:]
        counters.reserveCapacity(table.count)
        for entry in table {
            if Task.isCancelled { break }
            let process = entry.kp_proc
            guard process.p_pid > 0, process.p_stat != SZOMB,
                  let value = counter(for: process.p_pid, kind: kind) else { continue }
            counters[identity(of: process)] = value
        }
        return ProcessSnapshot(sampledAtTicks: mach_absolute_time(), counters: counters)
    }

    private static func processTable() -> [kinfo_proc] {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        let stride = MemoryLayout<kinfo_proc>.stride
        // A rapidly growing process table can outgrow the buffer between the two sysctl calls.
        for _ in 0..<3 {
            guard !Task.isCancelled else { break }
            var length = 0
            guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { break }
            var table = Array(repeating: kinfo_proc(), count: length / stride + 16)
            length = table.count * stride
            let result = table.withUnsafeMutableBytes {
                sysctl(&mib, u_int(mib.count), $0.baseAddress, &length, nil, 0)
            }
            if result == 0 {
                table.removeLast(table.count - length / stride)
                return table
            }
            if errno != ENOMEM { break }
        }
        return []
    }

    private static func identity(of process: extern_proc) -> ProcessIdentity {
        let start = process.p_un.__p_starttime
        return ProcessIdentity(pid: process.p_pid, startedAtMicroseconds: Int64(start.tv_sec) * 1_000_000 + Int64(start.tv_usec))
    }

    private static func counter(for pid: pid_t, kind: MetricKind) -> UInt64? {
        var port = mach_port_name_t()
        guard task_name_for_pid(mach_task_self_, pid, &port) == KERN_SUCCESS else { return nil }
        defer { mach_port_deallocate(mach_task_self_, port) }
        if kind == .cpu {
            var info = task_absolutetime_info_data_t()
            guard read(&info, flavor: TASK_ABSOLUTETIME_INFO, port: port) else { return nil }
            return info.total_user + info.total_system
        }
        var info = mach_task_basic_info_data_t()
        guard read(&info, flavor: MACH_TASK_BASIC_INFO, port: port) else { return nil }
        return info.resident_size
    }

    private static func read<Info>(_ info: inout Info, flavor: Int32, port: mach_port_t) -> Bool {
        var count = mach_msg_type_number_t(MemoryLayout<Info>.size / MemoryLayout<integer_t>.stride)
        return withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(port, task_flavor_t(flavor), $0, &count)
            }
        } == KERN_SUCCESS
    }

    private static func currentName(for id: ProcessIdentity) -> String? {
        // A PID can be recycled between the process table lookup and the Mach counter read.
        let appName = NSRunningApplication(processIdentifier: id.pid)?.localizedName
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, id.pid]
        var info = kinfo_proc()
        var length = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, u_int(mib.count), &info, &length, nil, 0) == 0,
              length == MemoryLayout<kinfo_proc>.stride, info.kp_proc.p_stat != SZOMB,
              identity(of: info.kp_proc) == id else { return nil }
        if let appName, !appName.isEmpty { return appName }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return name.isEmpty ? "Unnamed process" : name
    }
}
