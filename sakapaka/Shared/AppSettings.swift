import Foundation

enum MenuBarPreset: String, Codable, CaseIterable, Equatable, Sendable {
    case custom
    case auto
    case compact
    case graphOnly
    case cpuRam
    case thermal
    case full

    var displayName: String {
        switch self {
        case .custom:
            return "Custom"
        case .auto:
            return "Auto"
        case .compact:
            return "Compact"
        case .graphOnly:
            return "Graph only"
        case .cpuRam:
            return "CPU/RAM"
        case .thermal:
            return "Thermal"
        case .full:
            return "Full"
        }
    }

    var visibleMetrics: [MetricKind] {
        switch self {
        case .custom:
            return []
        case .auto:
            return [.cpu, .memory, .network]
        case .compact:
            return [.cpu, .memory, .network]
        case .graphOnly:
            return [.network]
        case .cpuRam:
            return [.cpu, .memory]
        case .thermal:
            return [.temperature, .fan, .power]
        case .full:
            return MetricKind.allCases
        }
    }
}

struct AppSettings: Codable, Equatable {
    static let samplingIntervalRange: ClosedRange<TimeInterval> = 0.5...5

    var visibleMenuMetrics: [MetricKind]
    var menuBarPreset: MenuBarPreset
    var samplingIntervalSeconds: TimeInterval
    var temperatureUnit: TemperatureUnit
    var launchAtLogin: Bool
    var edgeScrollEnabled = true

    var menuMetrics: [MetricKind] {
        menuBarPreset == .custom ? visibleMenuMetrics : menuBarPreset.visibleMetrics
    }

    static let `default` = AppSettings(
        visibleMenuMetrics: [.cpu, .memory, .temperature, .fan],
        menuBarPreset: .custom,
        samplingIntervalSeconds: 1,
        temperatureUnit: .celsius,
        launchAtLogin: false
    )

    func normalized() -> AppSettings {
        var settings = self
        let interval = settings.samplingIntervalSeconds
        settings.samplingIntervalSeconds = interval.isFinite
            ? min(max(interval, Self.samplingIntervalRange.lowerBound), Self.samplingIntervalRange.upperBound)
            : Self.default.samplingIntervalSeconds
        settings.visibleMenuMetrics = MetricKind.allCases.filter(visibleMenuMetrics.contains)
        return settings
    }
}

extension AppSettings {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        visibleMenuMetrics = try container.decodeIfPresent([MetricKind].self, forKey: .visibleMenuMetrics)
            ?? Self.default.visibleMenuMetrics
        menuBarPreset = try container.decodeIfPresent(MenuBarPreset.self, forKey: .menuBarPreset)
            ?? Self.default.menuBarPreset
        samplingIntervalSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .samplingIntervalSeconds)
            ?? Self.default.samplingIntervalSeconds
        temperatureUnit = try container.decodeIfPresent(TemperatureUnit.self, forKey: .temperatureUnit)
            ?? Self.default.temperatureUnit
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin)
            ?? Self.default.launchAtLogin
        edgeScrollEnabled = try container.decodeIfPresent(Bool.self, forKey: .edgeScrollEnabled)
            ?? Self.default.edgeScrollEnabled
    }
}
