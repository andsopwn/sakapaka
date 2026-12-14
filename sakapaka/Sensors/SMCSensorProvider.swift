import Foundation

struct SMCSensorProvider<Backend: SMCBackend>: MetricProvider {
    var providedKinds: [MetricKind] { [.temperature, .fan, .power] }

    private var client: Backend

    init(client: Backend) {
        self.client = client
    }

    mutating func sample() -> [MetricValue] {
        let sampledAt = Date()
        switch client.readSensors() {
        case .success(let readout):
            return [
                metric(kind: .temperature, value: readout.temperatureCelsius, unit: "°C", sampledAt: sampledAt,
                       components: readout.temperatureComponents),
                metric(kind: .fan, value: readout.fanRPM, unit: "RPM", sampledAt: sampledAt),
                metric(kind: .power, value: readout.powerWatts, unit: "W", sampledAt: sampledAt)
            ]
        case .failure(let error):
            return providedKinds.map { MetricValue.unavailable($0, state: error.sensorState) }
        }
    }

    private func metric(kind: MetricKind, value: Double?, unit: String, sampledAt: Date,
                        components: [String: Double] = [:]) -> MetricValue {
        guard let value else {
            return .unavailable(kind, state: .temporarilyUnavailable)
        }
        return MetricValue(kind: kind, value: value, unit: unit, state: .available, updatedAt: sampledAt, components: components)
    }
}
