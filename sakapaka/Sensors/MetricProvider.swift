import Foundation

protocol MetricProvider {
    var providedKinds: [MetricKind] { get }
    mutating func sample() -> [MetricValue]
}

struct AggregateMetricSampler {
    var cpuProvider = CPUProvider()
    var memoryProvider = MemoryProvider()
    var diskProvider = DiskProvider()
    var networkProvider = NetworkProvider()
    var smcProvider = SMCSensorProvider(client: SMCClient())

    mutating func sample() -> MetricSnapshot {
        var values: [MetricKind: MetricValue] = [:]
        for value in cpuProvider.sample() + memoryProvider.sample() + diskProvider.sample() + networkProvider.sample() + smcProvider.sample() {
            values[value.kind] = value
        }
        return MetricSnapshot(values: values, sampledAt: Date())
    }
}
