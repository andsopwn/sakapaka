import Combine
import Foundation

struct MenuBarContent: Equatable {
    struct NetworkGraph: Equatable {
        let history: [NetworkGraphSample]
        let windowEnd: Date

        static func == (lhs: Self, rhs: Self) -> Bool {
            // An empty graph keeps displaying the same placeholder as its time window advances.
            lhs.windowEnd == rhs.windowEnd ? lhs.history == rhs.history : lhs.history.isEmpty && rhs.history.isEmpty
        }
    }

    let text: String
    let title: String
    let graph: NetworkGraph?

    init(snapshot: MetricSnapshot, settings: AppSettings, history: MetricHistory) {
        let kinds = settings.menuBarPreset == .auto
            ? MenuBarAutoPresetPolicy.visibleMetrics(snapshot: snapshot, history: history, now: snapshot.sampledAt)
            : settings.menuMetrics
        let segments = kinds.map { kind in
            let reading: String
            if let metric = snapshot.values[kind], metric.state == .available, let value = metric.value {
                reading = MetricFormatter.value(value, for: kind, temperatureUnit: settings.temperatureUnit)
            } else {
                switch kind {
                case .cpu, .memory, .disk: reading = "--%"
                case .network: reading = "--/s"
                case .temperature, .fan, .power: reading = "--"
                }
            }
            let isAverage = kind == .temperature && snapshot.values[kind]?.components["cpuSensorCount"] != nil
            let label = isAverage ? "TEMP AVG" : kind.shortLabel
            return "\(label) \(reading)"
        }
        text = segments.isEmpty ? "sakapaka" : segments.joined(separator: "  ")
        if kinds.contains(.network) {
            title = zip(kinds, segments).compactMap { $0 == .network ? nil : $1 }.joined(separator: "  ")
            let samples = snapshot.values[.network]?.state == .available
                ? MenuBarPresentation.networkHistory(from: history, now: snapshot.sampledAt)
                : []
            graph = NetworkGraph(history: samples, windowEnd: snapshot.sampledAt)
        } else {
            title = text
            graph = nil
        }
    }

    var accessibilityValue: String {
        guard let latest = graph?.history.last else { return text }
        return "\(text)\n↓ \(MetricFormatter.bytes(latest.download))/s   ↑ \(MetricFormatter.bytes(latest.upload))/s"
    }
}

@MainActor
final class MetricStore: ObservableObject {
    @Published private(set) var snapshot: MetricSnapshot = .empty
    private(set) var history = MetricHistory()
    let menuBar: CurrentValueSubject<MenuBarContent, Never>

    var isLowPowerModeEnabled = false {
        didSet { updateSamplingIfRunning(for: settingsStore.settings) }
    }
    var isDetailPopoverShown = false {
        didSet { updateSamplingIfRunning(for: settingsStore.settings) }
    }
    var activeSamplingInterval: TimeInterval? { sampling?.interval }

    private let settingsStore: AppSettingsStore
    private let sampleMetrics: @Sendable () async -> MetricSnapshot
    private var sampling: (interval: TimeInterval, task: Task<Void, Never>)?
    private var settingsObservation: AnyCancellable?

    convenience init(settingsStore: AppSettingsStore) {
        let sampler = AggregateMetricSampler()
        self.init(settingsStore: settingsStore) { await sampler.sample() }
    }

    init(settingsStore: AppSettingsStore, sample: @escaping @Sendable () async -> MetricSnapshot) {
        self.settingsStore = settingsStore
        self.sampleMetrics = sample
        menuBar = CurrentValueSubject(MenuBarContent(snapshot: .empty, settings: settingsStore.settings, history: history))
        settingsObservation = settingsStore.$settings.dropFirst().sink { [weak self] settings in
            guard let self else { return }
            // @Published delivers the new settings before the store's getter changes.
            self.updateSamplingIfRunning(for: settings)
            self.updateMenuBar(settings: settings)
        }
    }

    deinit {
        sampling?.task.cancel()
    }

    func start() {
        scheduleSampling(for: settingsStore.settings)
    }

    func stop() {
        sampling?.task.cancel()
        sampling = nil
    }

    private func updateSamplingIfRunning(for settings: AppSettings) {
        guard sampling != nil else { return }
        scheduleSampling(for: settings)
    }

    private func scheduleSampling(for settings: AppSettings) {
        let interval = isLowPowerModeEnabled && !isDetailPopoverShown ? 5 : settings.samplingIntervalSeconds
        guard interval != activeSamplingInterval else { return }
        sampling?.task.cancel()
        let task = Task(priority: .utility) { [weak self] in
            let clock = ContinuousClock()
            while !Task.isCancelled {
                let deadline = clock.now + .seconds(interval)
                await self?.poll()
                let next = deadline > clock.now ? deadline : clock.now + .seconds(interval)
                try? await clock.sleep(until: next, tolerance: .seconds(interval * 0.1))
            }
        }
        sampling = (interval, task)
    }

    func poll() async {
        let reading = await sampleMetrics()
        guard !Task.isCancelled else { return }
        apply(snapshot: reading)
    }

    func apply(snapshot: MetricSnapshot) {
        history.record(snapshot: snapshot)
        self.snapshot = snapshot
        updateMenuBar(settings: settingsStore.settings)
    }

    private func updateMenuBar(settings: AppSettings) {
        let content = MenuBarContent(snapshot: snapshot, settings: settings, history: history)
        if content != menuBar.value {
            menuBar.send(content)
        }
    }
}
