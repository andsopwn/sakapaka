import Combine
import Foundation

@MainActor
final class MetricStore: ObservableObject {
    @Published private(set) var snapshot: MetricSnapshot = .empty
    @Published private(set) var history: MetricHistory
    @Published private(set) var menuBarText: String

    private let settingsStore: AppSettingsStore
    private var sampleMetrics: @Sendable () -> MetricSnapshot
    private let samplingQueue = DispatchQueue(label: "com.sakapaka.metrics.sampling", qos: .utility)
    private var samplingGeneration: UInt64 = 0
    private var settingsCancellables: Set<AnyCancellable> = []
    private var isRunning = false
    nonisolated(unsafe) private var timer: Timer?

    init(settingsStore: AppSettingsStore = AppSettingsStore(), sampler: AggregateMetricSampler = AggregateMetricSampler()) {
        let initialHistory = MetricHistory()
        self.settingsStore = settingsStore
        self.history = initialHistory
        self.menuBarText = Self.buildMenuBarText(snapshot: .empty, settings: settingsStore.settings, history: initialHistory)
        let samplerBox = MetricSamplerBox(sampler: sampler)
        self.sampleMetrics = {
            samplerBox.sample()
        }
        observeSamplingInterval()
    }

    init(settingsStore: AppSettingsStore = AppSettingsStore(), sample: @escaping @Sendable () -> MetricSnapshot) {
        let initialHistory = MetricHistory()
        self.settingsStore = settingsStore
        self.history = initialHistory
        self.menuBarText = Self.buildMenuBarText(snapshot: .empty, settings: settingsStore.settings, history: initialHistory)
        self.sampleMetrics = sample
        observeSamplingInterval()
    }

    deinit {
        timer?.invalidate()
    }

    func start() {
        isRunning = true
        restartTimer()
    }

    func stop() {
        isRunning = false
        samplingGeneration += 1
        timer?.invalidate()
        timer = nil
    }

    func poll() {
        apply(snapshot: sampleMetrics())
    }

    func apply(snapshot: MetricSnapshot) {
        history.record(snapshot: snapshot)
        self.snapshot = snapshot
        menuBarText = Self.buildMenuBarText(snapshot: snapshot, settings: settingsStore.settings, history: history)
    }

    private func observeSamplingInterval() {
        settingsStore.$settings
            .map(\.samplingIntervalSeconds)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                guard let self, self.isRunning else { return }
                self.restartTimer()
            }
            .store(in: &settingsCancellables)

        settingsStore.$settings
            .removeDuplicates { lhs, rhs in
                lhs.menuBarPreset == rhs.menuBarPreset
                    && lhs.visibleMenuMetrics == rhs.visibleMenuMetrics
            }
            .dropFirst()
            .sink { [weak self] settings in
                guard let self else { return }
                self.menuBarText = Self.buildMenuBarText(
                    snapshot: self.snapshot,
                    settings: settings,
                    history: self.history
                )
            }
            .store(in: &settingsCancellables)
    }

    private func restartTimer() {
        samplingGeneration += 1
        let generation = samplingGeneration
        timer?.invalidate()
        pollInBackground(generation: generation)
        timer = Timer.scheduledTimer(withTimeInterval: settingsStore.settings.samplingIntervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollInBackground(generation: generation)
            }
        }
    }

    private func pollInBackground(generation: UInt64) {
        let sampleMetrics = sampleMetrics
        samplingQueue.async { [weak self, sampleMetrics] in
            let snapshot = sampleMetrics()
            Task { @MainActor [weak self] in
                guard let self, self.samplingGeneration == generation else {
                    return
                }
                self.apply(snapshot: snapshot)
            }
        }
    }

    private static func buildMenuBarText(snapshot: MetricSnapshot, settings: AppSettings, history: MetricHistory) -> String {
        let visibleMetrics: [MetricKind]
        if settings.menuBarPreset == .auto {
            visibleMetrics = MenuBarAutoPresetPolicy.visibleMetrics(
                snapshot: snapshot,
                history: history,
                now: snapshot.sampledAt
            )
        } else {
            visibleMetrics = settings.visibleMenuMetrics
        }

        let parts = visibleMetrics.compactMap { kind -> String? in
            guard let value = snapshot.values[kind] else {
                return placeholder(for: kind)
            }
            return text(for: value)
        }

        let menuText = parts.filter { !$0.isEmpty }.joined(separator: "  ")
        return menuText.isEmpty ? "sakapaka" : menuText
    }

    private static func placeholder(for kind: MetricKind) -> String {
        switch kind {
        case .cpu:
            return "CPU --%"
        case .memory:
            return "RAM --%"
        case .disk:
            return "DSK --%"
        case .network:
            return "NET --/s"
        case .temperature:
            return "TEMP --"
        case .fan:
            return "FAN --"
        case .power:
            return "PWR --"
        }
    }

    private static func text(for metric: MetricValue) -> String? {
        guard metric.state == .available, let value = metric.value else {
            return placeholder(for: metric.kind)
        }

        switch metric.kind {
        case .cpu:
            return "CPU \(MetricFormatter.percent(value))"
        case .memory:
            return "RAM \(MetricFormatter.percent(value))"
        case .disk:
            return "DSK \(MetricFormatter.percent(value))"
        case .network:
            return "NET \(MetricFormatter.bytes(value))/s"
        case .temperature:
            return "TEMP \(MetricFormatter.temperatureCelsius(value))"
        case .fan:
            return "FAN \(MetricFormatter.fanRPM(value))"
        case .power:
            return "PWR \(MetricFormatter.powerWatts(value))"
        }
    }
}

private final class MetricSamplerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var sampler: AggregateMetricSampler

    init(sampler: AggregateMetricSampler) {
        self.sampler = sampler
    }

    func sample() -> MetricSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return sampler.sample()
    }
}
