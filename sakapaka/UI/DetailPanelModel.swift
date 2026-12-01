import Combine
import Foundation

enum HistoryRange: Int, CaseIterable {
    case oneMinute = 1
    case fiveMinutes = 5
    case fifteenMinutes = 15

    var seconds: TimeInterval { TimeInterval(rawValue * 60) }
}

enum DetailPanelModel {
    static let resources: [MetricKind] = [.cpu, .memory, .network, .disk]

    @MainActor
    static func reading(for kind: MetricKind, store: MetricStore, settings: AppSettingsStore) -> some Publisher<String, Never> {
        let showsPercent = kind == .cpu || kind == .memory || kind == .disk
        let readings = store.$snapshot.map { snapshot in
            let metric = snapshot.values[kind]
            let value = metric?.value
            return (state: metric?.state ?? .temporarilyUnavailable, value: showsPercent ? value?.rounded() : value)
        }
        return readings.removeDuplicates(by: ==)
            .combineLatest(temperatureUnit(for: kind, settings: settings))
            .map { reading, unit in
                guard reading.state == .available, let value = reading.value else {
                    return reading.state == .temporarilyUnavailable ? "Waiting" : reading.state.displayText
                }
                return MetricFormatter.value(value, for: kind, temperatureUnit: unit)
            }
            .removeDuplicates()
    }

    @MainActor
    static func sensorSummary(store: MetricStore) -> some Publisher<String, Never> {
        store.$snapshot.removeDuplicates { previous, current in
            previous.values.isEmpty == current.values.isEmpty && SensorDiagnostics.diagnosedKinds.allSatisfy {
                previous.values[$0]?.state == current.values[$0]?.state
            }
        }
        .map(SensorDiagnostics.summary)
        .removeDuplicates()
    }

    @MainActor
    static func historyRows(for kind: MetricKind, range: HistoryRange, store: MetricStore) -> some Publisher<[DetailPanelRow], Never> {
        windowChanges(for: kind, seconds: range.seconds, store: store)
            .map { rows(for: kind, snapshot: $0, history: store.history, range: range) }
            .removeDuplicates()
    }

    @MainActor
    static func sensorRow(for kind: MetricKind, store: MetricStore, settings: AppSettingsStore)
        -> some Publisher<(row: SensorDiagnosticRow, lastAvailableAt: Date?), Never> {
        let seconds = SensorDiagnostics.statsWindowSeconds
        return windowChanges(for: kind, seconds: seconds, store: store)
            .map { snapshot in
                let stats = store.history.statistics(for: kind, windowSeconds: seconds, now: snapshot.sampledAt)
                return (snapshot.values[kind]?.state ?? .temporarilyUnavailable, stats, snapshot.sampledAt)
            }
            .combineLatest(temperatureUnit(for: kind, settings: settings))
            .map { reading, unit in
                let (state, stats, now) = reading
                let row = SensorDiagnostics.row(for: kind, state: state, stats: stats, now: now, temperatureUnit: unit)
                return (row: row, lastAvailableAt: stats?.lastAvailableAt)
            }
            .removeDuplicates { $0.row == $1.row && $0.lastAvailableAt == $1.lastAvailableAt }
    }

    @MainActor
    private static func temperatureUnit(for kind: MetricKind, settings: AppSettingsStore) -> AnyPublisher<TemperatureUnit, Never> {
        if kind == .temperature {
            return settings.$settings.map(\.temperatureUnit).removeDuplicates().eraseToAnyPublisher()
        }
        return Just(.celsius).eraseToAnyPublisher()
    }

    @MainActor
    private static func windowChanges(for kind: MetricKind, seconds: TimeInterval, store: MetricStore) -> some Publisher<MetricSnapshot, Never> {
        struct Window: Equatable {
            let first: Date?
            let last: Date?
            let count: Int
        }

        let windows = store.$snapshot.map { snapshot -> (snapshot: MetricSnapshot, window: Window) in
            let points = store.history.samples(for: kind, windowSeconds: seconds, now: snapshot.sampledAt)
            // Retaining a slice here would copy its backing buffer on the sampler's next write.
            return (snapshot, Window(first: points.first?.sampledAt, last: points.last?.sampledAt, count: points.count))
        }
        return windows.removeDuplicates { previous, current in
            previous.window == current.window && previous.snapshot.values[kind] == current.snapshot.values[kind]
        }
        .map(\.snapshot)
    }

    static func rows(for kind: MetricKind, snapshot: MetricSnapshot, history: MetricHistory,
                     range: HistoryRange = .oneMinute) -> [DetailPanelRow] {
        let metric = snapshot.values[kind]
        let now = snapshot.sampledAt

        func component(_ key: String, format: (Double) -> String) -> String {
            guard metric?.state == .available, let value = metric?.components[key] else { return "—" }
            return format(value)
        }

        if kind == .network {
            func rates(_ key: String, name: String, arrow: String) -> [DetailPanelRow] {
                let stats = history.componentStatistics(for: kind, component: key, windowSeconds: range.seconds, now: now)
                func format(_ value: Double) -> String { MetricFormatter.value(value, for: .network) }
                return [
                    DetailPanelRow(label: name, value: component(key, format: format)),
                    DetailPanelRow(label: "Avg \(arrow)", value: stats.map { format($0.averageValue) } ?? "—"),
                    DetailPanelRow(label: "Peak \(arrow)", value: stats.map { format($0.maximumValue) } ?? "—")
                ]
            }
            let down = rates("download", name: "Download", arrow: "↓")
            let up = rates("upload", name: "Upload", arrow: "↑")
            return zip(down, up).flatMap { [$0.0, $0.1] }
        }

        var rows: [DetailPanelRow]
        switch kind {
        case .cpu:
            rows = [
                DetailPanelRow(label: "User", value: component("user", format: MetricFormatter.percent)),
                DetailPanelRow(label: "System", value: component("system", format: MetricFormatter.percent)),
                DetailPanelRow(label: "Idle", value: component("idle", format: MetricFormatter.percent)),
                DetailPanelRow(label: "Uptime", value: component("uptimeSeconds", format: formatDuration)),
                DetailPanelRow(label: "Load avg · 1 / 5 / 15m", value: loadAverages(metric))
            ]
        case .memory, .disk:
            rows = [
                DetailPanelRow(label: "Used", value: component("usedBytes", format: MetricFormatter.bytes)),
                DetailPanelRow(label: "Available", value: component("availableBytes", format: MetricFormatter.bytes)),
                DetailPanelRow(label: "Total", value: component("totalBytes", format: MetricFormatter.bytes))
            ]
        default:
            return []
        }
        let stats = history.statistics(for: kind, windowSeconds: range.seconds, now: now)
        rows.insert(contentsOf: [
            DetailPanelRow(label: "Avg \(range.rawValue)m", value: stats.map { MetricFormatter.percent($0.averageValue) } ?? "—"),
            DetailPanelRow(label: "Peak \(range.rawValue)m", value: stats.map { MetricFormatter.percent($0.maximumValue) } ?? "—")
        ], at: 0)
        return rows
    }

    private static func loadAverages(_ metric: MetricValue?) -> String {
        guard metric?.state == .available,
              let one = metric?.components["load1"], let five = metric?.components["load5"],
              let fifteen = metric?.components["load15"] else { return "—" }
        return String(format: "%.2f / %.2f / %.2f", one, five, fifteen)
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let minutes = max(0, Int(seconds / 60))
        let hours = minutes / 60
        if hours >= 24 { return "\(hours / 24)d \(hours % 24)h \(minutes % 60)m" }
        if hours > 0 { return "\(hours)h \(minutes % 60)m" }
        return "\(minutes)m"
    }
}

struct DetailPanelRow: Identifiable, Equatable {
    let label: String
    let value: String
    var id: String { label }
}
