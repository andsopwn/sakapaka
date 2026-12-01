import XCTest
@testable import sakapaka

final class MetricHistoryTests: XCTestCase {
    func testCachedReadingsAreRecordedOnlyOnceAndExpireEvenWhenKindIsAbsent() {
        let start = Date(timeIntervalSince1970: 100)
        var history = MetricHistory(retentionSeconds: 60)
        let first = snapshot(kind: .disk, value: 40, sampledAt: start)
        history.record(snapshot: first)
        history.record(snapshot: MetricSnapshot(values: first.values, sampledAt: start.addingTimeInterval(15)))
        history.record(snapshot: snapshot(kind: .disk, value: 60, sampledAt: start.addingTimeInterval(30)))
        XCTAssertEqual(history.samples(for: .disk).count, 2)
        XCTAssertEqual(history.statistics(for: .disk, windowSeconds: 60, now: start.addingTimeInterval(30))?.averageValue, 50)
        history.record(snapshot: MetricSnapshot(values: [:], sampledAt: start.addingTimeInterval(100)))
        XCTAssertTrue(history.samples(for: .disk).isEmpty)
    }

    func testWindowIncludesBoundaryAndIgnoresFutureReadingsAfterCompaction() {
        var history = MetricHistory(retentionSeconds: 10)
        for tick in 0...300 {
            history.record(snapshot: snapshot(kind: .cpu, value: Double(tick), sampledAt: Date(timeIntervalSince1970: Double(tick))))
        }
        let now = Date(timeIntervalSince1970: 298)
        history.record(snapshot: snapshot(kind: .cpu, value: 42, sampledAt: now))
        XCTAssertEqual(history.samples(for: .cpu, windowSeconds: 2, now: now).map(\.value), [296, 297, 42])
    }

    func testRecordingSnapshotTrimsSamplesToRetentionWindow() {
        var history = MetricHistory(retentionSeconds: 60)
        history.record(snapshot: snapshot(kind: .cpu, value: 10, sampledAt: Date(timeIntervalSince1970: 0)))
        history.record(snapshot: snapshot(kind: .cpu, value: 20, sampledAt: Date(timeIntervalSince1970: 50)))
        history.record(snapshot: snapshot(kind: .cpu, value: 30, sampledAt: Date(timeIntervalSince1970: 70)))

        XCTAssertEqual(history.samples(for: .cpu).map(\.value), [20, 30])
    }

    func testStatisticsIgnoreUnavailableReadings() throws {
        var history = MetricHistory(retentionSeconds: 900)
        history.record(snapshot: snapshot(kind: .temperature, value: 70, sampledAt: Date(timeIntervalSince1970: 0)))
        history.record(snapshot: MetricSnapshot(values: [
            .temperature: MetricValue.unavailable(.temperature, state: .notAuthorized)
        ], sampledAt: Date(timeIntervalSince1970: 10)))
        history.record(snapshot: snapshot(kind: .temperature, value: 80, sampledAt: Date(timeIntervalSince1970: 20)))

        let stats = try XCTUnwrap(history.statistics(
            for: .temperature,
            windowSeconds: 60,
            now: Date(timeIntervalSince1970: 20)
        ))

        XCTAssertEqual(stats.latestValue, 80)
        XCTAssertEqual(stats.averageValue, 75)
        XCTAssertEqual(stats.maximumValue, 80)
        XCTAssertEqual(stats.lastAvailableAt, Date(timeIntervalSince1970: 20))
    }

    func testComponentStatisticsIgnoreUnavailableAndMissingComponents() throws {
        var history = MetricHistory(retentionSeconds: 900)
        history.record(snapshot: networkSnapshot(download: 1_024, upload: 256, sampledAt: Date(timeIntervalSince1970: 0)))
        history.record(snapshot: MetricSnapshot(values: [
            .network: MetricValue.unavailable(.network, state: .temporarilyUnavailable)
        ], sampledAt: Date(timeIntervalSince1970: 10)))
        history.record(snapshot: MetricSnapshot(values: [
            .network: MetricValue(
                kind: .network,
                value: 2_048,
                unit: "B/s",
                state: .available,
                updatedAt: Date(timeIntervalSince1970: 20),
                components: ["upload": 512]
            )
        ], sampledAt: Date(timeIntervalSince1970: 20)))
        history.record(snapshot: networkSnapshot(download: 2_048, upload: 1_024, sampledAt: Date(timeIntervalSince1970: 30)))

        let stats = try XCTUnwrap(history.componentStatistics(
            for: .network,
            component: "download",
            windowSeconds: 60,
            now: Date(timeIntervalSince1970: 30)
        ))

        XCTAssertEqual(stats.latestValue, 2_048)
        XCTAssertEqual(stats.averageValue, 1_536)
        XCTAssertEqual(stats.maximumValue, 2_048)
        XCTAssertEqual(stats.lastAvailableAt, Date(timeIntervalSince1970: 30))
    }

    private func snapshot(kind: MetricKind, value: Double, sampledAt: Date) -> MetricSnapshot {
        MetricSnapshot(values: [
            kind: MetricValue(kind: kind, value: value, unit: "", state: .available, updatedAt: sampledAt)
        ], sampledAt: sampledAt)
    }

    private func networkSnapshot(download: Double, upload: Double, sampledAt: Date) -> MetricSnapshot {
        MetricSnapshot(values: [
            .network: MetricValue(
                kind: .network,
                value: download + upload,
                unit: "B/s",
                state: .available,
                updatedAt: sampledAt,
                components: ["download": download, "upload": upload]
            )
        ], sampledAt: sampledAt)
    }
}
