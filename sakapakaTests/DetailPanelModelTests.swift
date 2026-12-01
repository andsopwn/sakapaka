import Combine
import XCTest
@testable import sakapaka

final class DetailPanelModelTests: XCTestCase {
    @MainActor
    func testCardReadingsPublishOnlyVisibleChangesAndFollowTemperaturePreference() {
        let settings = AppSettingsStore(storage: .inMemory)
        let store = MetricStore(settingsStore: settings) { .empty }
        var disk: [String] = []
        var temperature: [String] = []
        var summaries: [String] = []
        let observers = [
            DetailPanelModel.reading(for: .disk, store: store, settings: settings).sink { disk.append($0) },
            DetailPanelModel.reading(for: .temperature, store: store, settings: settings).sink { temperature.append($0) },
            DetailPanelModel.sensorSummary(store: store).sink { summaries.append($0) }
        ]
        defer { observers.forEach { $0.cancel() } }

        let start = Date(timeIntervalSince1970: 1_000)
        var snapshot = networkSnapshot(download: 4_096, upload: 1_024, sampledAt: start)
        snapshot.values[.disk] = MetricValue(kind: .disk, value: 50.1, unit: "%", state: .available, updatedAt: start)
        snapshot.values[.temperature] = MetricValue(kind: .temperature, value: 20, unit: "°C", state: .available, updatedAt: start)
        store.apply(snapshot: snapshot)

        snapshot.sampledAt = start.addingTimeInterval(1)
        snapshot.values[.network] = nil
        snapshot.values[.disk] = MetricValue(kind: .disk, value: 50.4, unit: "%", state: .available, updatedAt: snapshot.sampledAt)
        store.apply(snapshot: snapshot)
        var preferences = settings.settings
        preferences.temperatureUnit = .fahrenheit
        settings.update(preferences)
        snapshot.values[.temperature] = nil
        store.apply(snapshot: snapshot)

        XCTAssertEqual(disk, ["Waiting", "50%"])
        XCTAssertEqual(temperature, ["Waiting", "20°C", "68°F", "Waiting"])
        XCTAssertEqual(summaries, ["Waiting for sensors", "1 of 3 available", "0 of 3 available"])
    }

    @MainActor
    func testCachedDiskRowsChangeWhenSamplesLeaveEachSelectedWindow() {
        for range in HistoryRange.allCases {
            let store = MetricStore(settingsStore: AppSettingsStore(storage: .inMemory)) { .empty }
            var averages: [String] = []
            let observer = DetailPanelModel.historyRows(for: .disk, range: range, store: store).sink {
                averages.append($0.value(for: "Avg \(range.rawValue)m") ?? "missing")
            }
            defer { observer.cancel() }
            let start = Date(timeIntervalSince1970: 1_000)
            let currentAt = start.addingTimeInterval(10)
            let first = MetricValue(kind: .disk, value: 80, unit: "%", state: .available, updatedAt: start)
            let current = MetricValue(kind: .disk, value: 20, unit: "%", state: .available, updatedAt: currentAt)

            store.apply(snapshot: MetricSnapshot(values: [.disk: first], sampledAt: start))
            store.apply(snapshot: MetricSnapshot(values: [.disk: current], sampledAt: currentAt))
            for seconds in [range.seconds, range.seconds + 0.5, range.seconds + 10.5] {
                store.apply(snapshot: MetricSnapshot(values: [.disk: current], sampledAt: start.addingTimeInterval(seconds)))
            }
            XCTAssertEqual(averages, ["—", "80%", "50%", "20%", "—"], "\(range)")
        }
    }

    @MainActor
    func testSensorDiagnosticsKeepTheLastReadTimeAndExpireWithoutNewReadings() throws {
        let settings = AppSettingsStore(storage: .inMemory)
        let store = MetricStore(settingsStore: settings) { .empty }
        var readings: [(row: SensorDiagnosticRow, lastAvailableAt: Date?)] = []
        let observer = DetailPanelModel.sensorRow(for: .temperature, store: store, settings: settings).sink { readings.append($0) }
        defer { observer.cancel() }
        let start = Date(timeIntervalSince1970: 1_000)
        let sensor = MetricValue(kind: .temperature, value: 20, unit: "°C", state: .available, updatedAt: start)
        store.apply(snapshot: MetricSnapshot(values: [.temperature: sensor], sampledAt: start))
        store.apply(snapshot: MetricSnapshot(values: [.temperature: sensor], sampledAt: start.addingTimeInterval(1)))
        XCTAssertEqual(readings.count, 2)

        store.apply(snapshot: MetricSnapshot(values: [:], sampledAt: start.addingTimeInterval(2)))
        var preferences = settings.settings
        preferences.temperatureUnit = .fahrenheit
        settings.update(preferences)
        let stale = try XCTUnwrap(readings.last)
        XCTAssertEqual(stale.row.valueSummary, "Last 68°F · Avg 68°F · Peak 68°F")
        let last = try XCTUnwrap(stale.lastAvailableAt)
        XCTAssertEqual(last, start)
        XCTAssertEqual(SensorDiagnostics.lastSuccessSummary(lastAvailableAt: last, now: start.addingTimeInterval(0.99)), "Last read just now")
        XCTAssertEqual(SensorDiagnostics.lastSuccessSummary(lastAvailableAt: last, now: start.addingTimeInterval(1.5)), "Last read 2s ago")
        XCTAssertEqual(SensorDiagnostics.lastSuccessSummary(lastAvailableAt: last, now: start.addingTimeInterval(60)), "Last read 1m ago")
        store.apply(snapshot: MetricSnapshot(values: [:], sampledAt: start.addingTimeInterval(901)))
        XCTAssertNil(readings.last?.row.valueSummary)
        XCTAssertNil(readings.last?.lastAvailableAt)
    }

    func testNetworkSectionSplitsDownloadUploadAverageAndPeak() throws {
        let now = Date(timeIntervalSince1970: 60)
        var history = MetricHistory(retentionSeconds: 900)
        history.record(snapshot: networkSnapshot(download: 1_024, upload: 512, sampledAt: Date(timeIntervalSince1970: 0)))
        history.record(snapshot: networkSnapshot(download: 2_048, upload: 1_024, sampledAt: now))

        let network = DetailPanelModel.rows(for: .network, snapshot: networkSnapshot(download: 2_048, upload: 1_024, sampledAt: now), history: history)
        XCTAssertEqual(network.value(for: "Download"), "2.0 KB/s")
        XCTAssertEqual(network.value(for: "Upload"), "1.0 KB/s")
        XCTAssertEqual(network.value(for: "Avg ↓"), "1.5 KB/s")
        XCTAssertEqual(network.value(for: "Peak ↓"), "2.0 KB/s")
        XCTAssertEqual(network.value(for: "Avg ↑"), "768 B/s")
        XCTAssertEqual(network.value(for: "Peak ↑"), "1.0 KB/s")
    }

    func testCPUHistoryShowsMissingLoadRatherThanZero() {
        let rows = DetailPanelModel.rows(for: .cpu, snapshot: .empty, history: MetricHistory())
        XCTAssertEqual(rows.value(for: "Load avg · 1 / 5 / 15m"), "—")
    }

    func testHistoryRangesUseMatchingSamplesAndStatisticsForEveryResource() {
        let now = Date(timeIntervalSince1970: 1_000)
        var history = MetricHistory()
        var current = MetricSnapshot.empty
        for (age, value) in [(900.0, 90.0), (300.0, 30.0), (60.0, 6.0), (0.0, 2.0)] {
            let date = now.addingTimeInterval(-age)
            current = networkSnapshot(download: value, upload: value * 2, sampledAt: date)
            for kind in [MetricKind.cpu, .memory, .disk] {
                current.values[kind] = MetricValue(kind: kind, value: value, unit: "%", state: .available, updatedAt: date)
            }
            history.record(snapshot: current)
        }

        let cases: [(HistoryRange, [Double], Double, Double)] = [
            (.oneMinute, [6, 2], 4, 6),
            (.fiveMinutes, [30, 6, 2], 38.0 / 3, 30),
            (.fifteenMinutes, [90, 30, 6, 2], 32, 90)
        ]
        for (range, expectedSamples, average, peak) in cases {
            for kind in DetailPanelModel.resources {
                let samples = history.samples(for: kind, windowSeconds: range.seconds, now: now)
                let rows = DetailPanelModel.rows(for: kind, snapshot: current, history: history, range: range)
                if kind == .network {
                    XCTAssertEqual(samples.compactMap { $0.components["download"] }, expectedSamples)
                    XCTAssertEqual(rows.value(for: "Avg ↓"), MetricFormatter.value(average, for: .network))
                    XCTAssertEqual(rows.value(for: "Peak ↑"), MetricFormatter.value(peak * 2, for: .network))
                } else {
                    XCTAssertEqual(samples.compactMap(\.value), expectedSamples)
                    XCTAssertEqual(rows.value(for: "Avg \(range.rawValue)m"), MetricFormatter.percent(average))
                    XCTAssertEqual(rows.value(for: "Peak \(range.rawValue)m"), MetricFormatter.percent(peak))
                }
            }
        }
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

private extension Array where Element == DetailPanelRow {
    func value(for label: String) -> String? { first { $0.label == label }?.value }
}
