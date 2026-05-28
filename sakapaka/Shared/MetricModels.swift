import Foundation

enum MetricKind: String, Codable, CaseIterable, Equatable, Sendable {
    case cpu
    case memory
    case disk
    case network
    case temperature
    case fan
    case power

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
    let lastSuccessSummary: String?
}

enum SensorDiagnostics {
    static let diagnosedKinds: [MetricKind] = [.temperature, .fan, .power]
    static let statsWindowSeconds: TimeInterval = MetricHistory.defaultRetentionSeconds

    static func rows(
        from snapshot: MetricSnapshot,
        history: MetricHistory? = nil,
        now: Date = Date()
    ) -> [SensorDiagnosticRow] {
        diagnosedKinds.map { kind in
            let state = snapshot.values[kind]?.state ?? .temporarilyUnavailable
            let stats = history?.statistics(for: kind, windowSeconds: statsWindowSeconds, now: now)
            return SensorDiagnosticRow(
                kind: kind,
                status: state.displayText,
                hint: hint(for: state),
                valueSummary: stats.map { valueSummary(for: kind, stats: $0) },
                lastSuccessSummary: stats.map { lastSuccessSummary(lastAvailableAt: $0.lastAvailableAt, now: now) }
            )
        }
    }

    static func summary(for snapshot: MetricSnapshot) -> String {
        let rows = rows(from: snapshot)
        guard !snapshot.values.isEmpty else {
            return "SMC sensors: waiting for first sample"
        }

        let availableCount = rows.filter { row in
            snapshot.values[row.kind]?.state == .available
        }.count

        if availableCount == rows.count {
            return "SMC sensors: all available"
        }

        return "SMC sensors: \(availableCount)/\(rows.count) available"
    }

    private static func hint(for state: SensorAccessState) -> String {
        switch state {
        case .available:
            return "Reading normally."
        case .notAuthorized:
            return "Grant sensor access or install from the signed app package."
        case .unsupportedHardware:
            return "This Mac does not expose this SMC sensor."
        case .temporarilyUnavailable:
            return "Waiting for the next SMC sample."
        case .unknownFailure:
            return "Sensor read failed; restart sakapaka if it persists."
        }
    }

    private static func valueSummary(for kind: MetricKind, stats: MetricHistoryStats) -> String {
        "Now \(formatted(stats.latestValue, for: kind)) · Avg \(formatted(stats.averageValue, for: kind)) · Peak \(formatted(stats.maximumValue, for: kind))"
    }

    private static func lastSuccessSummary(lastAvailableAt: Date, now: Date) -> String {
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

    private static func formatted(_ value: Double, for kind: MetricKind) -> String {
        switch kind {
        case .cpu, .memory, .disk:
            return MetricFormatter.percent(value)
        case .network:
            return "\(MetricFormatter.bytes(value))/s"
        case .temperature:
            return MetricFormatter.temperatureCelsius(value)
        case .fan:
            return MetricFormatter.fanRPM(value)
        case .power:
            return MetricFormatter.powerWatts(value)
        }
    }
}

enum MetricFormatter {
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

    static func temperatureCelsius(_ value: Double) -> String {
        "\(Int(value.rounded()))°C"
    }

    static func fanRPM(_ value: Double) -> String {
        "\(Int(value.rounded())) RPM"
    }

    static func powerWatts(_ value: Double) -> String {
        String(format: "%.1f W", value)
    }
}
