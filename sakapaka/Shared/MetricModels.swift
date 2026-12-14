import Foundation

enum MetricKind: String, Codable, CaseIterable, Equatable, Sendable {
    case cpu
    case memory
    case disk
    case network
    case temperature
    case fan
    case power

    var displayName: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .disk: return "Disk"
        case .network: return "Network"
        case .temperature: return "Temperature"
        case .fan: return "Fan"
        case .power: return "Power"
        }
    }

    var shortLabel: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "RAM"
        case .disk: return "DSK"
        case .network: return "NET"
        case .temperature: return "TEMP"
        case .fan: return "FAN"
        case .power: return "PWR"
        }
    }
}

enum TemperatureUnit: String, Codable, Equatable, Sendable {
    case celsius
    case fahrenheit
}

enum SensorAccessState: String, Codable, Equatable, Sendable {
    case available
    case notAuthorized
    case unsupportedHardware
    case temporarilyUnavailable
    case unknownFailure

    var displayText: String {
        switch self {
        case .available: return "Available"
        case .notAuthorized: return "Access needed"
        case .unsupportedHardware: return "Unsupported"
        case .temporarilyUnavailable: return "Temporarily unavailable"
        case .unknownFailure: return "Unavailable"
        }
    }
}

struct MetricValue: Equatable, Sendable {
    let kind: MetricKind
    let value: Double?
    let unit: String
    let state: SensorAccessState
    let updatedAt: Date
    let components: [String: Double]

    init(
        kind: MetricKind,
        value: Double?,
        unit: String,
        state: SensorAccessState,
        updatedAt: Date,
        components: [String: Double] = [:]
    ) {
        self.kind = kind
        self.value = value
        self.unit = unit
        self.state = state
        self.updatedAt = updatedAt
        self.components = components
    }

    static func unavailable(_ kind: MetricKind, state: SensorAccessState = .temporarilyUnavailable) -> MetricValue {
        MetricValue(kind: kind, value: nil, unit: "", state: state, updatedAt: Date())
    }
}

struct MetricSnapshot: Equatable, Sendable {
    var values: [MetricKind: MetricValue]
    var sampledAt: Date

    static let empty = MetricSnapshot(values: [:], sampledAt: Date(timeIntervalSince1970: 0))
}

struct SensorDiagnosticRow: Equatable, Sendable {
    let kind: MetricKind
    let status: String
    let hint: String
    let valueSummary: String?
    let sourceSummary: String?
    let lastSuccessSummary: String?
}

enum SensorDiagnostics {
    static let diagnosedKinds: [MetricKind] = [.temperature, .fan, .power]
    static let statsWindowSeconds: TimeInterval = MetricHistory.defaultRetentionSeconds

    static func rows(
        from snapshot: MetricSnapshot,
        history: MetricHistory? = nil,
        now: Date = Date(),
        temperatureUnit: TemperatureUnit = .celsius
    ) -> [SensorDiagnosticRow] {
        diagnosedKinds.map { kind in
            let stats = history?.statistics(for: kind, windowSeconds: statsWindowSeconds, now: now)
            return row(for: kind, metric: snapshot.values[kind], stats: stats, now: now, temperatureUnit: temperatureUnit)
        }
    }

    static func row(for kind: MetricKind, metric: MetricValue?, stats: MetricHistoryStats?,
                    now: Date, temperatureUnit: TemperatureUnit) -> SensorDiagnosticRow {
        let state = metric?.state ?? .temporarilyUnavailable
        return SensorDiagnosticRow(
            kind: kind,
            status: state.displayText,
            hint: hint(for: state),
            valueSummary: stats.map {
                let prefix = state == .available ? "Now" : "Last"
                func formatted(_ value: Double) -> String {
                    MetricFormatter.value(value, for: kind, temperatureUnit: temperatureUnit)
                }
                return "\(prefix) \(formatted($0.latestValue)) · Avg \(formatted($0.averageValue)) · Peak \(formatted($0.maximumValue))"
            },
            sourceSummary: temperatureSource(metric, unit: temperatureUnit),
            lastSuccessSummary: stats.map { lastSuccessSummary(lastAvailableAt: $0.lastAvailableAt, now: now) }
        )
    }

    private static func temperatureSource(_ metric: MetricValue?, unit: TemperatureUnit) -> String? {
        guard let metric, metric.kind == .temperature, metric.state == .available else { return nil }
        let values = metric.components
        guard let count = values["cpuSensorCount"], let hottest = values["cpuMax"] else {
            return values["TCMb"] == nil ? nil : "Single sensor · TCMb"
        }
        var summary = "\(Int(count)) CPU sensors · Hottest now \(MetricFormatter.temperature(hottest, unit: unit))"
        if let raw = values["TCMb"] {
            summary += " · TCMb \(MetricFormatter.temperature(raw, unit: unit))"
        }
        return summary
    }

    static func summary(for snapshot: MetricSnapshot) -> String {
        guard !snapshot.values.isEmpty else {
            return "Waiting for sensors"
        }
        let availableCount = diagnosedKinds.filter { kind in
            snapshot.values[kind]?.state == .available
        }.count
        return "\(availableCount) of \(diagnosedKinds.count) available"
    }

    private static func hint(for state: SensorAccessState) -> String {
        switch state {
        case .available:
            return "Reading normally."
        case .notAuthorized:
            return "macOS denied access to this sensor."
        case .unsupportedHardware:
            return "This Mac does not expose this SMC sensor."
        case .temporarilyUnavailable:
            return "Waiting for the next SMC sample."
        case .unknownFailure:
            return "The sensor could not be read."
        }
    }

    static func lastSuccessSummary(lastAvailableAt: Date, now: Date) -> String {
        let age = max(0, now.timeIntervalSince(lastAvailableAt))
        if age < 1 {
            return "Last read just now"
        }
        if age < 60 {
            return "Last read \(Int(age.rounded()))s ago"
        }

        let minutes = Int((age / 60).rounded())
        return "Last read \(minutes)m ago"
    }
}

enum MetricFormatter {
    static func value(_ value: Double, for kind: MetricKind, temperatureUnit: TemperatureUnit = .celsius) -> String {
        switch kind {
        case .cpu, .memory, .disk:
            return MetricFormatter.percent(value)
        case .network:
            return "\(MetricFormatter.bytes(value))/s"
        case .temperature:
            return temperature(value, unit: temperatureUnit)
        case .fan:
            return MetricFormatter.fanRPM(value)
        case .power:
            return MetricFormatter.powerWatts(value)
        }
    }

    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    static func bytes(_ bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = bytes
        var index = 0
        while value >= 1024, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        if index == 0 {
            return "\(Int(value)) \(units[index])"
        }
        return String(format: "%.1f %@", value, units[index])
    }

    static func temperature(_ celsius: Double, unit: TemperatureUnit = .celsius) -> String {
        switch unit {
        case .celsius: return "\(Int(celsius.rounded()))°C"
        case .fahrenheit: return "\(Int((celsius * 9 / 5 + 32).rounded()))°F"
        }
    }

    static func fanRPM(_ value: Double) -> String {
        "\(Int(value.rounded())) RPM"
    }

    static func powerWatts(_ value: Double) -> String {
        String(format: "%.1f W", value)
    }
}
