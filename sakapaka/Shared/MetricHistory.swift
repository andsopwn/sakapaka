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
    private var storage: [MetricKind: ArraySlice<MetricHistoryPoint>] = [:]

    init(retentionSeconds: TimeInterval = Self.defaultRetentionSeconds) {
        self.retentionSeconds = retentionSeconds
    }

    mutating func record(snapshot: MetricSnapshot) {
        let earliest = snapshot.sampledAt.addingTimeInterval(-retentionSeconds)
        for kind in MetricKind.allCases {
            if let metric = snapshot.values[kind] {
                let sampledAt = min(metric.updatedAt, snapshot.sampledAt)
                if sampledAt >= earliest {
                    storage[kind, default: []].record(MetricHistoryPoint(
                        value: metric.value, state: metric.state, sampledAt: sampledAt, components: metric.components
                    ))
                }
            }
            storage[kind]?.trim(before: earliest)
        }
    }

    func samples(for kind: MetricKind) -> ArraySlice<MetricHistoryPoint> {
        storage[kind] ?? []
    }

    func samples(for kind: MetricKind, windowSeconds: TimeInterval, now: Date) -> ArraySlice<MetricHistoryPoint> {
        let points = samples(for: kind)
        let start = points.lowerBound(now.addingTimeInterval(-windowSeconds))
        let window = points[start...]
        if let last = window.last, last.sampledAt > now {
            return window.prefix { $0.sampledAt <= now }
        }
        return window
    }

    func statistics(for kind: MetricKind, windowSeconds: TimeInterval, now: Date) -> MetricHistoryStats? {
        statistics(in: samples(for: kind, windowSeconds: windowSeconds, now: now), value: \.value)
    }

    func componentStatistics(
        for kind: MetricKind,
        component: String,
        windowSeconds: TimeInterval,
        now: Date
    ) -> MetricHistoryStats? {
        statistics(in: samples(for: kind, windowSeconds: windowSeconds, now: now)) { $0.components[component] }
    }

    private func statistics(
        in points: ArraySlice<MetricHistoryPoint>,
        value: (MetricHistoryPoint) -> Double?
    ) -> MetricHistoryStats? {
        var latest: (Double, Date)?
        var peak = -Double.infinity
        var total = 0.0
        var count = 0
        for point in points where point.state == .available {
            guard let reading = value(point) else { continue }
            latest = (reading, point.sampledAt)
            peak = max(peak, reading)
            total += reading
            count += 1
        }
        guard let (reading, date) = latest else { return nil }
        return MetricHistoryStats(latestValue: reading, averageValue: total / Double(count),
                                  maximumValue: peak, lastAvailableAt: date)
    }
}

private extension ArraySlice where Element == MetricHistoryPoint {
    func lowerBound(_ date: Date) -> Index {
        var low = startIndex
        var high = endIndex
        while low < high {
            let middle = low + (high - low) / 2
            if self[middle].sampledAt < date {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    mutating func record(_ point: Element) {
        if let last, point.sampledAt <= last.sampledAt {
            if point == last { return }
            let index = lowerBound(point.sampledAt)
            if self[index].sampledAt == point.sampledAt {
                self[index] = point
            } else {
                insert(point, at: index)
            }
        } else {
            append(point)
        }
    }

    mutating func trim(before date: Date) {
        guard let first, first.sampledAt < date else { return }
        removeFirst(lowerBound(date) - startIndex)
        // A slice retains its backing buffer until we periodically compact the live points.
        if startIndex >= Swift.max(128, count) {
            self = ArraySlice(Array(self))
        }
    }
}

enum MenuBarAutoPresetPolicy {
    static let recentWindowSeconds: TimeInterval = 60

    static func visibleMetrics(snapshot: MetricSnapshot, history: MetricHistory, now: Date = Date()) -> [MetricKind] {
        func reached(_ threshold: Double, for kind: MetricKind) -> Bool {
            // Keep Auto responsive to individual hot readings even when the menu shows an average.
            func meetsThreshold(_ value: Double?, _ components: [String: Double]) -> Bool {
                if let value, value >= threshold { return true }
                return kind == .temperature && max(components["cpuMax"] ?? 0, components["TCMb"] ?? 0) >= threshold
            }
            if let metric = snapshot.values[kind], metric.state == .available,
               meetsThreshold(metric.value, metric.components) { return true }
            return history.samples(for: kind, windowSeconds: recentWindowSeconds, now: now).reversed().contains {
                $0.state == .available && meetsThreshold($0.value, $0.components)
            }
        }
        if reached(80, for: .temperature) || reached(3_000, for: .fan) || reached(35, for: .power) {
            return [.temperature, .fan, .power, .network]
        }
        return MenuBarPreset.auto.visibleMetrics
    }
}
