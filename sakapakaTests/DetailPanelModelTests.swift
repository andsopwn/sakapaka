import XCTest
@testable import sakapaka

final class DetailPanelModelTests: XCTestCase {
    func testNetworkSectionSplitsDownloadUploadAverageAndPeak() throws {
        let now = Date(timeIntervalSince1970: 60)
        var history = MetricHistory(retentionSeconds: 900)
        history.record(snapshot: networkSnapshot(download: 1_024, upload: 512, sampledAt: Date(timeIntervalSince1970: 0)))
        history.record(snapshot: networkSnapshot(download: 2_048, upload: 1_024, sampledAt: now))

        let model = DetailPanelModel(
            snapshot: networkSnapshot(download: 2_048, upload: 1_024, sampledAt: now),
            history: history,
            samplingIntervalSeconds: 0.5,
            now: now
        )

        let network = try XCTUnwrap(model.section(titled: "Network"))
        XCTAssertEqual(network.value(for: "Download"), "2.0 KB/s")
        XCTAssertEqual(network.value(for: "Upload"), "1.0 KB/s")
        XCTAssertEqual(network.value(for: "Avg ↓"), "1.5 KB/s")
        XCTAssertEqual(network.value(for: "Peak ↓"), "2.0 KB/s")
        XCTAssertEqual(network.value(for: "Avg ↑"), "768 B/s")
        XCTAssertEqual(network.value(for: "Peak ↑"), "1.0 KB/s")
    }

    func testSensorSectionIncludesCurrentAveragePeakAndLastRead() throws {
        let now = Date(timeIntervalSince1970: 60)
        var history = MetricHistory(retentionSeconds: 900)
        history.record(snapshot: temperatureSnapshot(70, sampledAt: Date(timeIntervalSince1970: 0)))
        history.record(snapshot: temperatureSnapshot(80, sampledAt: Date(timeIntervalSince1970: 30)))
        let snapshot = temperatureSnapshot(82, sampledAt: now)
        history.record(snapshot: snapshot)

        let model = DetailPanelModel(
            snapshot: snapshot,
            history: history,
            samplingIntervalSeconds: 0.5,
            now: now
        )

        let sensors = try XCTUnwrap(model.section(titled: "Sensors"))
        XCTAssertEqual(sensors.value(for: "TEMP"), "Now 82°C · Avg 77°C · Peak 82°C")
        XCTAssertEqual(sensors.detail(for: "TEMP"), "Last read just now")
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

    private func temperatureSnapshot(_ value: Double, sampledAt: Date) -> MetricSnapshot {
        MetricSnapshot(values: [
            .temperature: MetricValue(
                kind: .temperature,
                value: value,
                unit: "°C",
                state: .available,
                updatedAt: sampledAt
            )
        ], sampledAt: sampledAt)
    }
}

private extension DetailPanelModel {
    func section(titled title: String) -> DetailPanelSection? {
        sections.first { $0.title == title }
    }
}

private extension DetailPanelSection {
    func value(for label: String) -> String? {
        rows.first { $0.label == label }?.value
    }

    func detail(for label: String) -> String? {
        rows.first { $0.label == label }?.detail
    }
}
