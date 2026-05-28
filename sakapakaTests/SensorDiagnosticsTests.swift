import XCTest
@testable import sakapaka

final class SensorDiagnosticsTests: XCTestCase {
    func testDiagnosticsExplainMissingSMCAccess() {
        let snapshot = MetricSnapshot(values: [
            .temperature: MetricValue.unavailable(.temperature, state: .notAuthorized),
            .fan: MetricValue.unavailable(.fan, state: .notAuthorized),
            .power: MetricValue.unavailable(.power, state: .notAuthorized)
        ], sampledAt: Date(timeIntervalSince1970: 100))

        let rows = SensorDiagnostics.rows(from: snapshot)

        XCTAssertEqual(rows.map(\.kind), [.temperature, .fan, .power])
        XCTAssertEqual(rows.first?.status, "Access needed")
        XCTAssertEqual(rows.first?.hint, "Grant sensor access or install from the signed app package.")
    }

    func testDiagnosticsSummarizeHealthySensors() {
        let snapshot = MetricSnapshot(values: [
            .temperature: MetricValue(kind: .temperature, value: 45, unit: "°C", state: .available, updatedAt: Date()),
            .fan: MetricValue(kind: .fan, value: 1_200, unit: "RPM", state: .available, updatedAt: Date()),
            .power: MetricValue(kind: .power, value: 12, unit: "W", state: .available, updatedAt: Date())
        ], sampledAt: Date())

        XCTAssertEqual(SensorDiagnostics.summary(for: snapshot), "SMC sensors: all available")
    }

    func testDiagnosticsIncludeRecentAveragePeakAndLastSuccessFromHistory() throws {
        var history = MetricHistory(retentionSeconds: 900)
        history.record(snapshot: temperatureSnapshot(70, sampledAt: Date(timeIntervalSince1970: 0)))
        history.record(snapshot: temperatureSnapshot(80, sampledAt: Date(timeIntervalSince1970: 30)))
        let currentSnapshot = temperatureSnapshot(82, sampledAt: Date(timeIntervalSince1970: 60))
        history.record(snapshot: currentSnapshot)

        let rows = SensorDiagnostics.rows(
            from: currentSnapshot,
            history: history,
            now: Date(timeIntervalSince1970: 60)
        )
        let temperature = try XCTUnwrap(rows.first { $0.kind == .temperature })

        XCTAssertEqual(temperature.valueSummary, "Now 82°C · Avg 77°C · Peak 82°C")
        XCTAssertEqual(temperature.lastSuccessSummary, "Last read just now")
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
