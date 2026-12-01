import Foundation

protocol MetricProvider {
    var providedKinds: [MetricKind] { get }
    mutating func sample() -> [MetricValue]
}

struct ThrottledMetricProvider<Provider: MetricProvider> {
    private var provider: Provider
    private let interval: Duration
    private var nextRead: ContinuousClock.Instant?
    private var cached: [MetricValue] = []

    init(_ provider: Provider, interval: Duration) {
        self.provider = provider
        self.interval = interval
    }

    mutating func sample(at now: ContinuousClock.Instant = .now) -> [MetricValue] {
        if let nextRead, now < nextRead { return cached }
        cached = provider.sample()
        nextRead = now + interval
        return cached
    }
}

actor AggregateMetricSampler {
    private var cpuProvider = CPUProvider()
    private var memoryProvider = MemoryProvider()
    private var diskProvider = ThrottledMetricProvider(DiskProvider(), interval: .seconds(30))
    private var networkProvider = NetworkProvider()
    private var smcProvider = ThrottledMetricProvider(SMCSensorProvider(client: SMCClient()), interval: .seconds(2))

    func sample() -> MetricSnapshot {
        guard !Task.isCancelled else { return .empty }
        var values = [MetricKind: MetricValue](minimumCapacity: MetricKind.allCases.count)
        for group in [cpuProvider.sample(), memoryProvider.sample(), diskProvider.sample(), networkProvider.sample(), smcProvider.sample()] {
            for metric in group {
                values[metric.kind] = metric
            }
        }
        return MetricSnapshot(values: values, sampledAt: Date())
    }
}
