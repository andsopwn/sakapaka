import Foundation

struct MetricHistoryPoint: Equatable, Sendable {
    let value: Double?
    let state: SensorAccessState
    let sampledAt: Date
    let components: [String: Double]
}

struct MetricHistoryStats: Equatable, Sendable {
    let latestValue: Double
    let averageValue: Double
    let maximumValue: Double
    let lastAvailableAt: Date
}

struct MetricHistory: Equatable, Sendable {
    static let defaultRetentionSeconds: TimeInterval = 900

    let retentionSeconds: TimeInterval
    private var storage: [MetricKind: [MetricHistoryPoint]]

    init(retentionSeconds: TimeInterval = Self.defaultRetentionSeconds) {
        self.retentionSeconds = retentionSeconds
        storage = [:]
    }

    mutating func record(snapshot: MetricSnapshot) {
        for (kind, metric) in snapshot.values {
            let sampledAt = metric.state == .available ? metric.updatedAt : snapshot.sampledAt
            let point = MetricHistoryPoint(
                value: metric.value,
                state: metric.state,
                sampledAt: sampledAt,
                components: metric.components
            )
            storage[kind, default: []].append(point)
        }
        trim(now: snapshot.sampledAt)
    }

    func samples(for kind: MetricKind) -> [MetricHistoryPoint] {
        storage[kind] ?? []
    }

    func samples(for kind: MetricKind, windowSeconds: TimeInterval, now: Date) -> [MetricHistoryPoint] {
        let earliest = now.addingTimeInterval(-windowSeconds)
        return samples(for: kind).filter { $0.sampledAt >= earliest }
    }

    func statistics(for kind: MetricKind, windowSeconds: TimeInterval, now: Date) -> MetricHistoryStats? {
        let availableSamples = samples(for: kind, windowSeconds: windowSeconds, now: now)
            .filter { $0.state == .available && $0.value != nil }
        guard let latestSample = availableSamples.last,
              let latestValue = latestSample.value else {
            return nil
        }

        let values = availableSamples.compactMap(\.value)
        let total = values.reduce(0, +)
        let average = total / Double(values.count)
        let maximum = values.max() ?? latestValue

        return MetricHistoryStats(
            latestValue: latestValue,
            averageValue: average,
            maximumValue: maximum,
            lastAvailableAt: latestSample.sampledAt
        )
    }

    func componentStatistics(
        for kind: MetricKind,
        component: String,
        windowSeconds: TimeInterval,
        now: Date
    ) -> MetricHistoryStats? {
        let availableSamples = samples(for: kind, windowSeconds: windowSeconds, now: now)
            .filter { $0.state == .available && $0.components[component] != nil }
        guard let latestSample = availableSamples.last,
              let latestValue = latestSample.components[component] else {
            return nil
        }

        let values = availableSamples.compactMap { $0.components[component] }
        let total = values.reduce(0, +)
        let average = total / Double(values.count)
        let maximum = values.max() ?? latestValue

        return MetricHistoryStats(
            latestValue: latestValue,
            averageValue: average,
            maximumValue: maximum,
            lastAvailableAt: latestSample.sampledAt
        )
    }

    private mutating func trim(now: Date) {
        let earliest = now.addingTimeInterval(-retentionSeconds)
        for kind in MetricKind.allCases {
            storage[kind] = storage[kind]?.filter { $0.sampledAt >= earliest }
        }
    }
}

enum MenuBarAutoPresetPolicy {
    static let recentWindowSeconds: TimeInterval = 60

    static func visibleMetrics(snapshot: MetricSnapshot, history: MetricHistory, now: Date = Date()) -> [MetricKind] {
        if isThermalFocus(snapshot: snapshot, history: history, now: now) {
            return [.temperature, .fan, .power, .network]
        }

        if isWorkloadFocus(snapshot: snapshot, history: history, now: now) {
            return [.cpu, .memory, .network]
        }

        return MenuBarPreset.auto.visibleMetrics
    }

    private static func isThermalFocus(snapshot: MetricSnapshot, history: MetricHistory, now: Date) -> Bool {
        recentMaximum(for: .temperature, snapshot: snapshot, history: history, now: now) ?? 0 >= 80
            || recentMaximum(for: .fan, snapshot: snapshot, history: history, now: now) ?? 0 >= 3_000
            || recentMaximum(for: .power, snapshot: snapshot, history: history, now: now) ?? 0 >= 35
    }

    private static func isWorkloadFocus(snapshot: MetricSnapshot, history: MetricHistory, now: Date) -> Bool {
        recentMaximum(for: .cpu, snapshot: snapshot, history: history, now: now) ?? 0 >= 80
            || recentMaximum(for: .memory, snapshot: snapshot, history: history, now: now) ?? 0 >= 85
    }

    private static func recentMaximum(
        for kind: MetricKind,
        snapshot: MetricSnapshot,
        history: MetricHistory,
        now: Date
    ) -> Double? {
        let latest = snapshot.values[kind].flatMap { metric -> Double? in
            guard metric.state == .available else { return nil }
            return metric.value
        }
        let recentMaximum = history.statistics(
            for: kind,
            windowSeconds: recentWindowSeconds,
            now: now
        )?.maximumValue

        switch (latest, recentMaximum) {
        case (.some(let latest), .some(let recentMaximum)):
            return max(latest, recentMaximum)
        case (.some(let latest), .none):
            return latest
        case (.none, .some(let recentMaximum)):
            return recentMaximum
        case (.none, .none):
            return nil
        }
    }
}
