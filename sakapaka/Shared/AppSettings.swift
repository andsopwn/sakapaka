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

enum PetMischief: String, Codable, CaseIterable, Equatable, Sendable {
    case pizza
    case poop
    case peek
    case ball
    case bone
    case tug
    case treat

    var displayName: String {
        switch self {
        case .pizza:
            return "Pizza"
        case .poop:
            return "Poop"
        case .peek:
            return "Peek"
        case .ball:
            return "Ball"
        case .bone:
            return "Bone"
        case .tug:
            return "Tug toy"
        case .treat:
            return "Treat"
        }
    }
}

struct AppSettings: Codable, Equatable {
    static let samplingIntervalRange: ClosedRange<TimeInterval> = 0.5...1.0
    static let samplingIntervalStep: TimeInterval = 0.1
    static let defaultSleepIdleThresholdSeconds: TimeInterval = 120

    var visibleMenuMetrics: [MetricKind]
    var menuBarPreset: MenuBarPreset
    var samplingIntervalSeconds: TimeInterval
    var temperatureUnit: TemperatureUnit
    var selectedCharacterID: String
    var characterScale: Double
    var characterMovementSpeed: Double
    var floatingPetEnabled: Bool
    var floatingPetAlwaysOnTop: Bool
    var launchAtLogin: Bool
    var mischiefEnabled: Bool
    var enabledMischiefs: [PetMischief]
    var systemReactionsEnabled: Bool
    var cursorAwarenessEnabled: Bool
    var sleepWhenIdleEnabled: Bool
    var sleepIdleThresholdSeconds: TimeInterval

    static let `default` = AppSettings(
        visibleMenuMetrics: [.cpu, .memory, .temperature, .fan],
        menuBarPreset: .custom,
        samplingIntervalSeconds: samplingIntervalRange.lowerBound,
        temperatureUnit: .celsius,
        selectedCharacterID: "gunter",
        characterScale: 1.0,
        characterMovementSpeed: 1.0,
        floatingPetEnabled: true,
        floatingPetAlwaysOnTop: true,
        launchAtLogin: false,
        mischiefEnabled: false,
        enabledMischiefs: PetMischief.allCases,
        systemReactionsEnabled: true,
        cursorAwarenessEnabled: true,
        sleepWhenIdleEnabled: true,
        sleepIdleThresholdSeconds: defaultSleepIdleThresholdSeconds
    )

    func normalized() -> AppSettings {
        var settings = self
        settings.samplingIntervalSeconds = min(
            max(settings.samplingIntervalSeconds, Self.samplingIntervalRange.lowerBound),
            Self.samplingIntervalRange.upperBound
        )
        if settings.menuBarPreset != .custom {
            settings.visibleMenuMetrics = settings.menuBarPreset.visibleMetrics
        } else {
            let visibleMetrics = Set(settings.visibleMenuMetrics)
            settings.visibleMenuMetrics = MetricKind.allCases.filter { visibleMetrics.contains($0) }
        }
        let enabledMischiefs = Set(settings.enabledMischiefs)
        settings.enabledMischiefs = PetMischief.allCases.filter { enabledMischiefs.contains($0) }
        if !settings.sleepIdleThresholdSeconds.isFinite || settings.sleepIdleThresholdSeconds <= 0 {
            settings.sleepIdleThresholdSeconds = Self.defaultSleepIdleThresholdSeconds
        }
        return settings
    }
}

extension AppSettings {
    private enum CodingKeys: String, CodingKey {
        case visibleMenuMetrics
        case menuBarPreset
        case samplingIntervalSeconds
        case temperatureUnit
        case selectedCharacterID
        case characterScale
        case characterMovementSpeed
        case floatingPetEnabled
        case floatingPetAlwaysOnTop
        case launchAtLogin
        case mischiefEnabled
        case enabledMischiefs
        case systemReactionsEnabled
        case cursorAwarenessEnabled
        case sleepWhenIdleEnabled
        case sleepIdleThresholdSeconds
    }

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
        selectedCharacterID = try container.decodeIfPresent(String.self, forKey: .selectedCharacterID)
            ?? Self.default.selectedCharacterID
        characterScale = try container.decodeIfPresent(Double.self, forKey: .characterScale)
            ?? Self.default.characterScale
        characterMovementSpeed = try container.decodeIfPresent(Double.self, forKey: .characterMovementSpeed)
            ?? Self.default.characterMovementSpeed
        floatingPetEnabled = try container.decodeIfPresent(Bool.self, forKey: .floatingPetEnabled)
            ?? Self.default.floatingPetEnabled
        floatingPetAlwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .floatingPetAlwaysOnTop)
            ?? Self.default.floatingPetAlwaysOnTop
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin)
            ?? Self.default.launchAtLogin
        mischiefEnabled = try container.decodeIfPresent(Bool.self, forKey: .mischiefEnabled)
            ?? Self.default.mischiefEnabled
        if let rawMischiefs = try container.decodeIfPresent([String].self, forKey: .enabledMischiefs) {
            enabledMischiefs = rawMischiefs.compactMap(PetMischief.init(rawValue:))
        } else {
            enabledMischiefs = Self.default.enabledMischiefs
        }
        systemReactionsEnabled = try container.decodeIfPresent(Bool.self, forKey: .systemReactionsEnabled)
            ?? Self.default.systemReactionsEnabled
        cursorAwarenessEnabled = try container.decodeIfPresent(Bool.self, forKey: .cursorAwarenessEnabled)
            ?? Self.default.cursorAwarenessEnabled
        sleepWhenIdleEnabled = try container.decodeIfPresent(Bool.self, forKey: .sleepWhenIdleEnabled)
            ?? Self.default.sleepWhenIdleEnabled
        sleepIdleThresholdSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .sleepIdleThresholdSeconds)
            ?? Self.default.sleepIdleThresholdSeconds
    }
}
