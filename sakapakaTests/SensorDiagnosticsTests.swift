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
}
