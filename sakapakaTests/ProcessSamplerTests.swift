import XCTest
@testable import sakapaka

final class ProcessSamplerTests: XCTestCase {
    private func process(_ pid: Int32, start: Int64 = 1) -> ProcessIdentity {
        ProcessIdentity(pid: pid, startedAtMicroseconds: start)
    }

    func testCPUUsesIntervalDeltasAndExcludesReusedPIDsAndResetCounters() {
        let old = ProcessSnapshot(sampledAtTicks: 100, counters: [
            process(1): 500, process(2): 100, process(3): 30, process(4): 80, process(5): 10
        ])
        let current = ProcessSnapshot(sampledAtTicks: 200, counters: [
            process(1): 510, process(2): 270, process(3): 50, process(4): 0,
            process(5, start: 2): 900, process(6): 500
        ])
        XCTAssertNil(old.topProcesses(for: .cpu, since: nil) { _ in "name" })
        let rows = current.topProcesses(for: .cpu, since: old) { _ in "name" }
        XCTAssertEqual(rows?.map(\.id.pid), [2, 3, 1])
        XCTAssertEqual(rows?.map(\.value), [170, 20, 10])
    }

    func testMemoryRanksCurrentBytesAndReplacesExitedCandidateInTopThree() {
        let snapshot = ProcessSnapshot(sampledAtTicks: 1, counters: [
            process(1): 100, process(2): 300, process(3): 200, process(4): 500, process(5): 200
        ])
        let rows = snapshot.topProcesses(for: .memory, since: nil) { id in
            id.pid == 4 ? nil : "Process \(id.pid)"
        }
        XCTAssertEqual(rows?.map(\.id.pid), [2, 3, 5])
        XCTAssertEqual(rows?.map(\.value), [300, 200, 200])
        XCTAssertEqual(rows?.map(\.name), ["Process 2", "Process 3", "Process 5"])
    }

    func testUnavailableOrZeroLengthSampleHasNoRanks() {
        let missing = ProcessSnapshot(sampledAtTicks: 20, counters: [:])
        let sample = ProcessSnapshot(sampledAtTicks: 20, counters: [process(1): 50])
        XCTAssertEqual(missing.topProcesses(for: .cpu, since: nil) { _ in "name" }?.count, 0)
        XCTAssertNil(sample.topProcesses(for: .cpu, since: missing) { _ in "name" })
        XCTAssertEqual(sample.topProcesses(for: .cpu, since: sample) { _ in "name" }?.count, 0)
        XCTAssertEqual(sample.topProcesses(for: .memory, since: nil) { _ in nil }?.count, 0)
    }

    func testCollectorReadsItsOwnResidentBytesAndCPUTicks() throws {
        let memory = ProcessSampler.snapshot(for: .memory)
        let id = try XCTUnwrap(memory.counters.keys.first { $0.pid == getpid() })
        XCTAssertGreaterThan(try XCTUnwrap(memory.counters[id]), 0)
        let cpu = ProcessSampler.snapshot(for: .cpu)
        XCTAssertGreaterThan(try XCTUnwrap(cpu.counters[id]), 0)
    }
}
