import XCTest
@testable import sakapaka

final class MetricHistoryTests: XCTestCase {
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
