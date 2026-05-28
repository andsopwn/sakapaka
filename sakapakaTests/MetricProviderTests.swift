import XCTest
@testable import sakapaka

final class MetricProviderTests: XCTestCase {
    func testRoutingTableParserCountsValidIfInfo2Message() throws {
        let sampledAt = Date(timeIntervalSince1970: 10)
        let bytes = routingTableBytes(received: 1_234, sent: 5_678)

        let snapshot = try XCTUnwrap(NetworkProvider.parseRoutingTableBytes(bytes, sampledAt: sampledAt))

        XCTAssertEqual(snapshot, NetworkByteSnapshot(received: 1_234, sent: 5_678, sampledAt: sampledAt))
    }

    func testRoutingTableParserSkipsSmallerNonIfInfo2MessageBeforeValidMessage() throws {
        let sampledAt = Date(timeIntervalSince1970: 11)
        let ignored = routingTableHeaderBytes(length: 8, type: UInt8(RTM_IFINFO))
        let valid = routingTableBytes(received: 2_000, sent: 3_000)

        let snapshot = try XCTUnwrap(NetworkProvider.parseRoutingTableBytes(ignored + valid, sampledAt: sampledAt))

        XCTAssertEqual(snapshot, NetworkByteSnapshot(received: 2_000, sent: 3_000, sampledAt: sampledAt))
    }

    func testRoutingTableParserReturnsNilForMalformedMessageLength() {
        let bytes = routingTableHeaderBytes(length: 32, type: UInt8(RTM_IFINFO2))

        XCTAssertNil(NetworkProvider.parseRoutingTableBytes(bytes, sampledAt: Date(timeIntervalSince1970: 12)))
    }

    func testRoutingTableParserReturnsNilWhenNoValidIfInfo2MessagesExist() {
        let bytes = routingTableHeaderBytes(length: 8, type: UInt8(RTM_IFINFO))

        XCTAssertNil(NetworkProvider.parseRoutingTableBytes(bytes, sampledAt: Date(timeIntervalSince1970: 13)))
    }

    func testRoutingTableParserReturnsNilWhenOnlyLoopbackIfInfo2MessagesExist() {
        let bytes = routingTableBytes(received: 1_000, sent: 2_000, flags: Int32(IFF_UP | IFF_LOOPBACK))

        XCTAssertNil(NetworkProvider.parseRoutingTableBytes(bytes, sampledAt: Date(timeIntervalSince1970: 14)))
    }

    func testCPUCalculatorUsesTickDeltas() {
        let previous = CPUTickSnapshot(user: 100, system: 100, idle: 800, nice: 0)
        let current = CPUTickSnapshot(user: 150, system: 150, idle: 900, nice: 0)
        XCTAssertEqual(CPUUsageCalculator.usagePercent(previous: previous, current: current), 50.0)
    }

    func testCPUMetricIncludesBreakdownLoadAndUptimeComponents() {
        let breakdown = CPUUsageBreakdown(
            totalPercent: 50,
            userPercent: 25,
            systemPercent: 15,
            idlePercent: 50
        )
        let metric = CPUProvider.metricValue(
            breakdown: breakdown,
            loadAverages: [4.25, 2.5, 1.75],
            uptimeSeconds: 86_400,
            updatedAt: Date(timeIntervalSince1970: 1)
        )

        XCTAssertEqual(metric.value, 50)
        XCTAssertEqual(metric.components["user"], 25)
        XCTAssertEqual(metric.components["system"], 15)
        XCTAssertEqual(metric.components["idle"], 50)
        XCTAssertEqual(metric.components["load1"], 4.25)
        XCTAssertEqual(metric.components["load5"], 2.5)
        XCTAssertEqual(metric.components["load15"], 1.75)
        XCTAssertEqual(metric.components["uptimeSeconds"], 86_400)
    }

    func testNetworkRateCalculatorComputesBytesPerSecond() throws {
        let previous = NetworkByteSnapshot(received: 100, sent: 200, sampledAt: Date(timeIntervalSince1970: 0))
        let current = NetworkByteSnapshot(received: 2100, sent: 3200, sampledAt: Date(timeIntervalSince1970: 2))
        let rate = try XCTUnwrap(NetworkRateCalculator.rate(previous: previous, current: current))
        XCTAssertEqual(rate.receivedPerSecond, 1000)
        XCTAssertEqual(rate.sentPerSecond, 1500)
    }

    func testNetworkRateCalculatorReturnsNilWhenCountersResetOrWrap() {
        let previous = NetworkByteSnapshot(received: 2_100, sent: 3_200, sampledAt: Date(timeIntervalSince1970: 0))
        let current = NetworkByteSnapshot(received: 100, sent: 3_300, sampledAt: Date(timeIntervalSince1970: 2))

        XCTAssertNil(NetworkRateCalculator.rate(previous: previous, current: current))
    }

    func testNetworkProviderMetricIncludesDownloadAndUploadComponents() throws {
        let rate = NetworkRate(receivedPerSecond: 1_024, sentPerSecond: 2_048)
        let metric = NetworkProvider.metricValue(from: rate, updatedAt: Date(timeIntervalSince1970: 20))

        XCTAssertEqual(metric.kind, .network)
        XCTAssertEqual(metric.value, 3_072)
        XCTAssertEqual(metric.components["download"], 1_024)
        XCTAssertEqual(metric.components["upload"], 2_048)
    }

    func testMemoryMetricIncludesByteComponents() {
        let metric = MemoryProvider.metricValue(
            usedBytes: 6 * 1_024 * 1_024 * 1_024,
            availableBytes: 2 * 1_024 * 1_024 * 1_024,
            totalBytes: 8 * 1_024 * 1_024 * 1_024,
            updatedAt: Date(timeIntervalSince1970: 2)
        )

        XCTAssertEqual(metric.value, 75)
        XCTAssertEqual(metric.components["usedBytes"], Double(6 * 1_024 * 1_024 * 1_024))
        XCTAssertEqual(metric.components["availableBytes"], Double(2 * 1_024 * 1_024 * 1_024))
        XCTAssertEqual(metric.components["totalBytes"], Double(8 * 1_024 * 1_024 * 1_024))
    }

    func testDiskMetricIncludesByteComponents() {
        let metric = DiskProvider.metricValue(
            usedBytes: 75,
            availableBytes: 25,
            totalBytes: 100,
            updatedAt: Date(timeIntervalSince1970: 3)
        )

        XCTAssertEqual(metric.value, 75)
        XCTAssertEqual(metric.components["usedBytes"], 75)
        XCTAssertEqual(metric.components["availableBytes"], 25)
        XCTAssertEqual(metric.components["totalBytes"], 100)
    }

    @MainActor
    func testMetricStoreBuildsCompactMenuText() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.visibleMenuMetrics = [.cpu, .memory]
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore)
        store.apply(snapshot: MetricSnapshot(values: [
            .cpu: MetricValue(kind: .cpu, value: 42, unit: "%", state: .available, updatedAt: Date()),
            .memory: MetricValue(kind: .memory, value: 72, unit: "%", state: .available, updatedAt: Date())
        ], sampledAt: Date()))
        XCTAssertEqual(store.menuBarText, "CPU 42%  RAM 72%")
    }

    @MainActor
    func testMetricStoreAutoPresetUsesThermalMetricsWhenTemperatureIsHigh() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.menuBarPreset = .auto
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore)
        let sampledAt = Date(timeIntervalSince1970: 100)
        store.apply(snapshot: MetricSnapshot(values: [
            .temperature: MetricValue(kind: .temperature, value: 82, unit: "°C", state: .available, updatedAt: sampledAt),
            .fan: MetricValue(kind: .fan, value: 3_200, unit: "RPM", state: .available, updatedAt: sampledAt),
            .power: MetricValue(kind: .power, value: 37, unit: "W", state: .available, updatedAt: sampledAt),
            .network: MetricValue(kind: .network, value: 2_048, unit: "B/s", state: .available, updatedAt: sampledAt)
        ], sampledAt: sampledAt))

        XCTAssertEqual(store.menuBarText, "TEMP 82°C  FAN 3200 RPM  PWR 37.0 W  NET 2.0 KB/s")
    }

    @MainActor
    func testMetricStoreAutoPresetUsesWorkloadMetricsWhenCPUIsHigh() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.menuBarPreset = .auto
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore)
        let sampledAt = Date(timeIntervalSince1970: 100)
        store.apply(snapshot: MetricSnapshot(values: [
            .cpu: MetricValue(kind: .cpu, value: 92, unit: "%", state: .available, updatedAt: sampledAt),
            .memory: MetricValue(kind: .memory, value: 70, unit: "%", state: .available, updatedAt: sampledAt),
            .network: MetricValue(kind: .network, value: 1_024, unit: "B/s", state: .available, updatedAt: sampledAt)
        ], sampledAt: sampledAt))

        XCTAssertEqual(store.menuBarText, "CPU 92%  RAM 70%  NET 1.0 KB/s")
    }

    @MainActor
    func testMetricStoreBuildsPlaceholdersForRequestedMissingFutureMetrics() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.visibleMenuMetrics = [.temperature, .fan]
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore)
        store.apply(snapshot: .empty)

        XCTAssertEqual(store.menuBarText, "TEMP --  FAN --")
    }

    @MainActor
    func testMetricStorePollUsesInjectedSamplerAndUpdatesMenuText() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.visibleMenuMetrics = [.network]
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore, sample: {
            MetricSnapshot(values: [
                .network: MetricValue(kind: .network, value: 2_048, unit: "B/s", state: .available, updatedAt: Date())
            ], sampledAt: Date())
        })

        store.poll()

        XCTAssertEqual(store.menuBarText, "NET 2.0 KB/s")
    }

    @MainActor
    func testMetricStoreRebuildsMenuTextWhenVisibleMetricsChange() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.visibleMenuMetrics = [.cpu]
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore)
        store.apply(snapshot: MetricSnapshot(values: [
            .cpu: MetricValue(kind: .cpu, value: 42, unit: "%", state: .available, updatedAt: Date()),
            .memory: MetricValue(kind: .memory, value: 72, unit: "%", state: .available, updatedAt: Date())
        ], sampledAt: Date()))

        settings.visibleMenuMetrics = [.memory]
        settingsStore.update(settings)

        XCTAssertEqual(store.menuBarText, "RAM 72%")
    }

    @MainActor
    func testMetricStoreRebuildsMenuTextToFallbackWhenVisibleMetricsBecomeEmpty() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.visibleMenuMetrics = [.cpu]
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore)
        store.apply(snapshot: MetricSnapshot(values: [
            .cpu: MetricValue(kind: .cpu, value: 42, unit: "%", state: .available, updatedAt: Date())
        ], sampledAt: Date()))
        XCTAssertEqual(store.menuBarText, "CPU 42%")

        settings.visibleMenuMetrics = []
        settingsStore.update(settings)

        XCTAssertEqual(store.menuBarText, "sakapaka")
    }

    @MainActor
    func testMetricStoreStartSamplesOffMainThread() async {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        let expectation = expectation(description: "background sample completed")
        let probe = BackgroundSampleProbe(expectation: expectation)
        let store = MetricStore(settingsStore: settingsStore, sample: {
            probe.record(isMainThread: Thread.isMainThread)
            return .empty
        })

        store.start()
        defer { store.stop() }
        await fulfillment(of: [expectation], timeout: 2)

        XCTAssertEqual(probe.recordedThread(), false)
    }

    @MainActor
    func testMetricStoreRestartsActiveTimerWhenSamplingIntervalChanges() async {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.samplingIntervalSeconds = 60
        settingsStore.update(settings)

        let firstSample = expectation(description: "initial sample completed")
        let secondSample = expectation(description: "rescheduled sample completed")
        let probe = SampleCountProbe(firstSample: firstSample, secondSample: secondSample)
        let store = MetricStore(settingsStore: settingsStore, sample: {
            probe.recordSample()
            return .empty
        })

        store.start()
        defer { store.stop() }
        await fulfillment(of: [firstSample], timeout: 2)

        settings = settingsStore.settings
        settings.samplingIntervalSeconds = 0.05
        settingsStore.update(settings)

        await fulfillment(of: [secondSample], timeout: 1)
        XCTAssertGreaterThanOrEqual(probe.sampleCount(), 2)
    }

    @MainActor
    func testMetricStoreBuildsEmptyMenuTextWhenNoMetricsAreVisible() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.visibleMenuMetrics = []
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore)
        store.apply(snapshot: .empty)

        XCTAssertEqual(store.menuBarText, "sakapaka")
    }

    @MainActor
    func testMetricStoreInitialMenuTextUsesSettingsFallbackWhenNoMetricsAreVisible() {
        let settingsStore = AppSettingsStore(storage: .inMemory)
        var settings = settingsStore.settings
        settings.visibleMenuMetrics = []
        settingsStore.update(settings)

        let store = MetricStore(settingsStore: settingsStore)

        XCTAssertEqual(store.menuBarText, "sakapaka")
    }

    private func routingTableBytes(received: UInt64, sent: UInt64, flags: Int32 = Int32(IFF_UP)) -> [UInt8] {
        var message = if_msghdr2()
        message.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.size)
        message.ifm_type = UInt8(RTM_IFINFO2)
        message.ifm_flags = flags
        message.ifm_data.ifi_ibytes = received
        message.ifm_data.ifi_obytes = sent

        return withUnsafeBytes(of: &message) { Array($0) }
    }

    private func routingTableHeaderBytes(length: UInt16, type: UInt8) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: Int(length))
        withUnsafeBytes(of: length) { lengthBytes in
            bytes.replaceSubrange(0..<MemoryLayout<UInt16>.size, with: lengthBytes)
        }
        bytes[MemoryLayout<UInt16>.size + MemoryLayout<UInt8>.size] = type
        return bytes
    }
}

private final class SampleCountProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let firstSample: XCTestExpectation
    private let secondSample: XCTestExpectation
    private var count = 0

    init(firstSample: XCTestExpectation, secondSample: XCTestExpectation) {
        self.firstSample = firstSample
        self.secondSample = secondSample
    }

    func recordSample() {
        lock.lock()
        count += 1
        let currentCount = count
        lock.unlock()

        if currentCount == 1 {
            firstSample.fulfill()
        } else if currentCount == 2 {
            secondSample.fulfill()
        }
    }

    func sampleCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

private final class BackgroundSampleProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let expectation: XCTestExpectation
    private var recordedIsMainThread: Bool?

    init(expectation: XCTestExpectation) {
        self.expectation = expectation
    }

    func record(isMainThread: Bool) {
        lock.lock()
        recordedIsMainThread = isMainThread
        lock.unlock()
        expectation.fulfill()
    }

    func recordedThread() -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        return recordedIsMainThread
    }
}
