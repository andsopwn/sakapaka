import Foundation

struct DetailPanelModel: Equatable {
    let sections: [DetailPanelSection]

    init(
        snapshot: MetricSnapshot,
        history: MetricHistory,
        samplingIntervalSeconds: TimeInterval,
        now: Date = Date()
    ) {
        sections = [
            Self.cpuSection(snapshot: snapshot, history: history, now: now),
            Self.memorySection(snapshot: snapshot, history: history, now: now),
            Self.networkSection(snapshot: snapshot, history: history, now: now),
            Self.sensorsSection(snapshot: snapshot, history: history, now: now),
            Self.diskSection(snapshot: snapshot, history: history, now: now),
            Self.statusSection(snapshot: snapshot, samplingIntervalSeconds: samplingIntervalSeconds)
        ]
    }

    private static func cpuSection(snapshot: MetricSnapshot, history: MetricHistory, now: Date) -> DetailPanelSection {
        let metric = snapshot.values[.cpu]
        let stats = history.statistics(for: .cpu, windowSeconds: 60, now: now)
        return DetailPanelSection(
            id: "cpu",
            title: "CPU",
            rows: [
                DetailPanelRow(label: "Usage", value: metricValue(metric, formatter: MetricFormatter.percent)),
                DetailPanelRow(label: "User", value: componentValue(metric, "user", formatter: MetricFormatter.percent)),
                DetailPanelRow(label: "System", value: componentValue(metric, "system", formatter: MetricFormatter.percent)),
                DetailPanelRow(label: "Idle", value: componentValue(metric, "idle", formatter: MetricFormatter.percent)),
                DetailPanelRow(label: "Load Avg", value: loadAverageValue(metric)),
                DetailPanelRow(label: "Uptime", value: uptimeValue(metric)),
                DetailPanelRow(label: "Avg 1m", value: stats.map { MetricFormatter.percent($0.averageValue) } ?? "--"),
                DetailPanelRow(label: "Peak 1m", value: stats.map { MetricFormatter.percent($0.maximumValue) } ?? "--")
            ],
            graph: .single(.cpu)
        )
    }

    private static func memorySection(snapshot: MetricSnapshot, history: MetricHistory, now: Date) -> DetailPanelSection {
        let metric = snapshot.values[.memory]
        let stats = history.statistics(for: .memory, windowSeconds: 60, now: now)
        return DetailPanelSection(
            id: "memory",
            title: "Memory",
            rows: [
                DetailPanelRow(label: "Used", value: metricValue(metric, formatter: MetricFormatter.percent)),
                DetailPanelRow(label: "Used Bytes", value: componentBytes(metric, "usedBytes")),
                DetailPanelRow(label: "Available", value: componentBytes(metric, "availableBytes")),
                DetailPanelRow(label: "Total", value: componentBytes(metric, "totalBytes")),
                DetailPanelRow(label: "Avg 1m", value: stats.map { MetricFormatter.percent($0.averageValue) } ?? "--"),
                DetailPanelRow(label: "Peak 1m", value: stats.map { MetricFormatter.percent($0.maximumValue) } ?? "--")
            ],
            graph: .single(.memory)
        )
    }

    private static func networkSection(snapshot: MetricSnapshot, history: MetricHistory, now: Date) -> DetailPanelSection {
        let metric = snapshot.values[.network]
        let downloadStats = history.componentStatistics(for: .network, component: "download", windowSeconds: 60, now: now)
        let uploadStats = history.componentStatistics(for: .network, component: "upload", windowSeconds: 60, now: now)

        return DetailPanelSection(
            id: "network",
            title: "Network",
            rows: [
                DetailPanelRow(label: "Download", value: rateValue(metric?.components["download"])),
                DetailPanelRow(label: "Upload", value: rateValue(metric?.components["upload"])),
                DetailPanelRow(label: "Avg ↓", value: downloadStats.map { rateValue($0.averageValue) } ?? "--"),
                DetailPanelRow(label: "Peak ↓", value: downloadStats.map { rateValue($0.maximumValue) } ?? "--"),
                DetailPanelRow(label: "Avg ↑", value: uploadStats.map { rateValue($0.averageValue) } ?? "--"),
                DetailPanelRow(label: "Peak ↑", value: uploadStats.map { rateValue($0.maximumValue) } ?? "--")
            ],
            graph: .network
        )
    }

    private static func sensorsSection(snapshot: MetricSnapshot, history: MetricHistory, now: Date) -> DetailPanelSection {
        let rows = SensorDiagnostics.rows(from: snapshot, history: history, now: now).map { diagnostic in
            DetailPanelRow(
                label: diagnostic.kind.shortLabel,
                value: diagnostic.valueSummary ?? diagnostic.status,
                detail: diagnostic.lastSuccessSummary ?? diagnostic.hint
            )
        }
        return DetailPanelSection(id: "sensors", title: "Sensors", rows: rows, graph: nil)
    }

    private static func diskSection(snapshot: MetricSnapshot, history: MetricHistory, now: Date) -> DetailPanelSection {
        let metric = snapshot.values[.disk]
        let stats = history.statistics(for: .disk, windowSeconds: 60, now: now)
        return DetailPanelSection(
            id: "disk",
            title: "Disk",
            rows: [
                DetailPanelRow(label: "Used", value: metricValue(metric, formatter: MetricFormatter.percent)),
                DetailPanelRow(label: "Used Bytes", value: componentBytes(metric, "usedBytes")),
                DetailPanelRow(label: "Available", value: componentBytes(metric, "availableBytes")),
                DetailPanelRow(label: "Total", value: componentBytes(metric, "totalBytes")),
                DetailPanelRow(label: "Avg 1m", value: stats.map { MetricFormatter.percent($0.averageValue) } ?? "--"),
                DetailPanelRow(label: "Peak 1m", value: stats.map { MetricFormatter.percent($0.maximumValue) } ?? "--")
            ],
            graph: .single(.disk)
        )
    }

    private static func statusSection(
        snapshot: MetricSnapshot,
        samplingIntervalSeconds: TimeInterval
    ) -> DetailPanelSection {
        DetailPanelSection(
            id: "status",
            title: "Status",
            rows: [
                DetailPanelRow(label: "Sampling", value: String(format: "%.1fs", samplingIntervalSeconds)),
                DetailPanelRow(label: "Last Update", value: lastUpdateValue(snapshot.sampledAt)),
                DetailPanelRow(label: "Sensors", value: SensorDiagnostics.summary(for: snapshot))
            ],
            graph: nil
        )
    }

    private static func metricValue(_ metric: MetricValue?, formatter: (Double) -> String) -> String {
        guard let metric, metric.state == .available, let value = metric.value else {
            return metric?.state.displayText ?? "--"
        }
        return formatter(value)
    }

    private static func componentValue(
        _ metric: MetricValue?,
        _ component: String,
        formatter: (Double) -> String
    ) -> String {
        guard let metric, metric.state == .available, let value = metric.components[component] else {
            return "--"
        }
        return formatter(value)
    }

    private static func componentBytes(_ metric: MetricValue?, _ component: String) -> String {
        componentValue(metric, component, formatter: MetricFormatter.bytes)
    }

    private static func rateValue(_ value: Double?) -> String {
        guard let value else {
            return "--"
        }
        return "\(MetricFormatter.bytes(value))/s"
    }

    private static func loadAverageValue(_ metric: MetricValue?) -> String {
        guard let metric, metric.state == .available else {
            return "--"
        }
        let load1 = metric.components["load1"] ?? 0
        let load5 = metric.components["load5"] ?? 0
        let load15 = metric.components["load15"] ?? 0
        return String(format: "%.2f / %.2f / %.2f", load1, load5, load15)
    }

    private static func uptimeValue(_ metric: MetricValue?) -> String {
        guard let seconds = metric?.components["uptimeSeconds"] else {
            return "--"
        }
        return formatDuration(seconds)
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(0, Int(seconds / 60))
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60

        if days > 0 {
            return "\(days)d \(hours)h \(minutes)m"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    private static func lastUpdateValue(_ date: Date) -> String {
        if date == MetricSnapshot.empty.sampledAt {
            return "Waiting"
        }
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }
}

struct DetailPanelSection: Identifiable, Equatable {
    let id: String
    let title: String
    let rows: [DetailPanelRow]
    let graph: DetailPanelGraph?
}

struct DetailPanelRow: Identifiable, Equatable {
    let label: String
    let value: String
    let detail: String?

    var id: String { label }

    init(label: String, value: String, detail: String? = nil) {
        self.label = label
        self.value = value
        self.detail = detail
    }
}

enum DetailPanelGraph: Equatable {
    case single(MetricKind)
    case network
}
