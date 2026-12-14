import XCTest
@testable import sakapaka

final class SMCSensorTests: XCTestCase {
    func testMiniAveragesValidCPUSensorsAndKeepsHotReadings() throws {
        let keys = SMCSensorKeyCatalog.cpuTemperatureKeys(for: "Mac18,5")
        XCTAssertEqual(keys.count, 30)
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertTrue(SMCSensorKeyCatalog.cpuTemperatureKeys(for: "unknown").isEmpty)
        var client = SMCClient()
        let readings: [String: Double] = [
            "TCMb": 105, "Tp0j": 102, "Te07": 48, "Tp05": 0, "Tp07": .nan, "Te08": 131
        ]
        let result = client.readSensors(cpuTemperatureKeys: keys) { .success(readings[$0]) }
        let sample = try result.get()
        XCTAssertEqual(sample.temperatureCelsius, 75)
        XCTAssertEqual(sample.temperatureComponents, ["cpuSensorCount": 2, "cpuMax": 102, "TCMb": 105])

        var provider = SMCSensorProvider(client: MockSMCBackend(result: result))
        let metric = try XCTUnwrap(provider.sample().first { $0.kind == .temperature })
        let snapshot = MetricSnapshot(values: [.temperature: metric], sampledAt: metric.updatedAt)
        var history = MetricHistory()
        history.record(snapshot: snapshot)
        let content = MenuBarContent(snapshot: snapshot, settings: .default, history: history)
        XCTAssertTrue(content.text.contains("TEMP AVG 75°C"))
        XCTAssertTrue(MenuBarAutoPresetPolicy.visibleMetrics(snapshot: snapshot, history: history,
                                                            now: snapshot.sampledAt).contains(.temperature))
        let row = try XCTUnwrap(SensorDiagnostics.rows(from: snapshot, temperatureUnit: .fahrenheit).first)
        XCTAssertEqual(row.sourceSummary, "2 CPU sensors · Hottest now 216°F · TCMb 221°F")
    }

    func testMiniFallsBackAndRecoversWithoutMixingSources() throws {
        let keys = ["Tp0j", "Te07"]
        var client = SMCClient()
        let fallback = try client.readSensors(cpuTemperatureKeys: keys) { key in
            if key == "Te07" { return .failure(.temporarilyUnavailable) }
            return .success(["TCMb": 99, "Tp0j": 60][key])
        }.get()
        XCTAssertEqual(fallback.temperatureCelsius, 99)
        XCTAssertEqual(fallback.temperatureComponents, ["TCMb": 99])

        let recovered = try client.readSensors(cpuTemperatureKeys: keys) { key in
            .success(["Tp0j": 60, "Te07": 40][key])
        }.get()
        XCTAssertEqual(recovered.temperatureCelsius, 50)
        XCTAssertEqual(recovered.temperatureComponents, ["cpuSensorCount": 2, "cpuMax": 60])

        let denied = client.readSensors(cpuTemperatureKeys: keys) { key in
            key == "Te07" ? .failure(.notAuthorized) : .success(55)
        }
        XCTAssertEqual(denied, .failure(.notAuthorized))
    }

    func testCodecWritesRequestFieldsInNativeEndian() throws {
        let keyCode = try XCTUnwrap(SMCParameterCodec.keyCode(for: "TC0P"))

        let request = SMCParameterCodec.makeKeyInfoRequest(keyCode: keyCode)

        XCTAssertEqual(Array(request[0..<4]), nativeBytes(of: keyCode))
        XCTAssertEqual(request[SMCParameterCodec.data8Offset], SMCParameterCodec.readKeyInfoCommand)
    }

    func testCodecReadsKeyInfoFromNativeEndianResponse() throws {
        var response = [UInt8](repeating: 0, count: SMCParameterCodec.parameterSize)
        let dataType = try XCTUnwrap(SMCParameterCodec.keyCode(for: "sp78"))
        response.replaceSubrange(SMCParameterCodec.keyInfoOffset..<(SMCParameterCodec.keyInfoOffset + 4), with: nativeBytes(of: UInt32(2)))
        response.replaceSubrange((SMCParameterCodec.keyInfoOffset + 4)..<(SMCParameterCodec.keyInfoOffset + 8), with: nativeBytes(of: dataType))

        let keyInfo = try XCTUnwrap(SMCParameterCodec.keyInfo(from: response))

        XCTAssertEqual(keyInfo.dataSize, 2)
        XCTAssertEqual(keyInfo.dataType, dataType)
    }

    func testCodecDecodesSupportedSensorPayloads() throws {
        let sp78 = try XCTUnwrap(SMCParameterCodec.keyCode(for: "sp78"))
        let fpe2 = try XCTUnwrap(SMCParameterCodec.keyCode(for: "fpe2"))

        XCTAssertEqual(SMCParameterCodec.decode(bytes: [0x3d, 0x00], dataType: sp78), 61)
        XCTAssertEqual(SMCParameterCodec.decode(bytes: [0x20, 0xd0], dataType: fpe2), 2100)
    }

    func testCodecDecodesFloatPayloadsInNativeEndian() throws {
        let float = try XCTUnwrap(SMCParameterCodec.keyCode(for: "flt "))

        XCTAssertEqual(SMCParameterCodec.decode(bytes: nativeBytes(of: Float32(12.5)), dataType: float), 12.5)
    }

    func testTransactionValidationRejectsShortStatusResponse() {
        let output = [UInt8](repeating: 0, count: SMCParameterCodec.parameterSize)

        let result = SMCTransactionValidator.validatedOutput(output, outputSize: SMCParameterCodec.statusOffset)

        XCTAssertEqual(result.failure, .temporarilyUnavailable)
    }

    func testTransactionValidationTruncatesToReturnedOutputSize() throws {
        var output = [UInt8](repeating: 0, count: SMCParameterCodec.parameterSize)
        output[SMCParameterCodec.bytesOffset] = 0x3d
        output[SMCParameterCodec.bytesOffset + 1] = 0x00

        let result = SMCTransactionValidator.validatedOutput(output, outputSize: SMCParameterCodec.bytesOffset + 2)
        let validatedOutput = try XCTUnwrap(result.success)

        XCTAssertEqual(validatedOutput.count, SMCParameterCodec.bytesOffset + 2)
        XCTAssertEqual(SMCParameterCodec.payload(from: validatedOutput, dataSize: 2), [0x3d, 0x00])
    }

    func testTransactionValidationMapsSMCStatusFailures() {
        var keyNotFound = [UInt8](repeating: 0, count: SMCParameterCodec.parameterSize)
        keyNotFound[SMCParameterCodec.resultOffset] = SMCParameterCodec.keyNotFoundResult

        var unknown = [UInt8](repeating: 0, count: SMCParameterCodec.parameterSize)
        unknown[SMCParameterCodec.statusOffset] = 1

        XCTAssertEqual(SMCTransactionValidator.validatedOutput(keyNotFound, outputSize: SMCParameterCodec.parameterSize).failure, .temporarilyUnavailable)
        XCTAssertEqual(SMCTransactionValidator.validatedOutput(unknown, outputSize: SMCParameterCodec.parameterSize).failure, .unknownFailure)
    }

    func testClientReusesSuccessfulKeysAndReadsFreshValues() {
        var client = SMCClient()
        let cold = sample(&client, ["TC0E": .success(55), "F1Ac": .success(0), "PCPC": .success(12)])
        XCTAssertEqual(cold.keys, ["TC0P", "TC0E", "F0Ac", "F1Ac", "PSTR", "PC0C", "PCPC"])
        XCTAssertEqual(cold.result, .success(SMCSensorReadout(temperatureCelsius: 55, fanRPM: 0, powerWatts: 12)))

        let warm = sample(&client, ["TC0E": .success(61), "F1Ac": .success(2100), "PCPC": .success(15)])
        XCTAssertEqual(warm.keys, ["TC0E", "F1Ac", "PCPC"])
        XCTAssertEqual(warm.result, .success(SMCSensorReadout(temperatureCelsius: 61, fanRPM: 2100, powerWatts: 15)))

        var otherClient = SMCClient()
        let other = sample(&otherClient, ["TC0P": .success(45), "F0Ac": .success(0), "PSTR": .success(8)])
        XCTAssertEqual(other.keys, ["TC0P", "F0Ac", "PSTR"])
    }

    func testClientFallsBackOnOutOfRangeMissingAndFailedReads() {
        var client = SMCClient()
        _ = sample(&client, ["TC0E": .success(51), "F0Ac": .success(0), "PC0C": .success(20)])

        let fallback = sample(&client, [
            "TC0E": .success(131), "TC0F": .success(-40),
            "F1Ac": .success(20_000),
            "PC0C": .failure(.temporarilyUnavailable), "PCPC": .success(0.01)
        ])
        XCTAssertEqual(fallback.keys, ["TC0E", "TC0P", "TC0F", "F0Ac", "F1Ac", "PC0C", "PSTR", "PCPC"])
        XCTAssertEqual(fallback.result, .success(SMCSensorReadout(temperatureCelsius: -40, fanRPM: 20_000, powerWatts: 0.01)))

        let warm = sample(&client, ["TC0F": .success(130), "F1Ac": .success(0), "PCPC": .success(500)])
        XCTAssertEqual(warm.keys, ["TC0F", "F1Ac", "PCPC"])
        XCTAssertEqual(warm.result, .success(SMCSensorReadout(temperatureCelsius: 130, fanRPM: 0, powerWatts: 500)))
    }

    func testClientPropagatesPermissionDenialOnPreferredKeyAndFallback() {
        var client = SMCClient()
        _ = sample(&client, ["TC0E": .success(50), "F0Ac": .success(0), "PSTR": .success(12)])

        let denied = sample(&client, [
            "TC0E": .failure(.notAuthorized), "TC0P": .success(55),
            "F0Ac": .success(0), "PSTR": .success(12)
        ])
        XCTAssertEqual(denied.result, .failure(.notAuthorized))
        XCTAssertEqual(denied.keys, ["TC0E", "F0Ac", "PSTR"])

        let deniedOnFallback = sample(&client, [
            "TC0P": .failure(.notAuthorized), "TC0F": .success(55),
            "F0Ac": .success(0), "PSTR": .success(12)
        ])
        XCTAssertEqual(deniedOnFallback.result, .failure(.notAuthorized))
        XCTAssertEqual(deniedOnFallback.keys, ["TC0E", "TC0P", "F0Ac", "PSTR"])
    }

    func testClientPreservesCatalogFailureOrderAndRetriesMissingSensors() {
        var client = SMCClient()
        _ = sample(&client, ["TC0E": .success(51)])
        let failed = sample(&client, ["TC0E": .failure(.unknownFailure), "TC0P": .failure(.temporarilyUnavailable)])
        XCTAssertEqual(failed.result, .failure(.unknownFailure))

        let keys = SMCSensorKeyCatalog.temperatureKeys + SMCSensorKeyCatalog.fanRPMKeys + SMCSensorKeyCatalog.powerKeys
        XCTAssertEqual(failed.keys.count, keys.count)
        XCTAssertEqual(Set(failed.keys), Set(keys))

        let recovered = sample(&client, ["TC0P": .success(46), "F0Ac": .success(0), "PSTR": .success(9)])
        XCTAssertEqual(recovered.result, .success(SMCSensorReadout(temperatureCelsius: 46, fanRPM: 0, powerWatts: 9)))
    }

    func testProviderMapsUnavailableClientToUnsupportedHardware() {
        var provider = SMCSensorProvider(client: MockSMCBackend(result: .failure(.unsupportedHardware)))
        let values = provider.sample()
        XCTAssertEqual(values.first { $0.kind == .temperature }?.state, .unsupportedHardware)
        XCTAssertEqual(values.first { $0.kind == .fan }?.state, .unsupportedHardware)
        XCTAssertEqual(values.first { $0.kind == .power }?.state, .unsupportedHardware)
    }

    func testProviderReturnsAvailableSensorValues() {
        var provider = SMCSensorProvider(client: MockSMCBackend(result: .success(SMCSensorReadout(temperatureCelsius: 61, fanRPM: 2100, powerWatts: 12.5))))
        let values = provider.sample()
        XCTAssertEqual(values.first { $0.kind == .temperature }?.value, 61)
        XCTAssertEqual(values.first { $0.kind == .fan }?.value, 2100)
        XCTAssertEqual(values.first { $0.kind == .power }?.value, 12.5)
    }

    func testProviderMapsNilReadoutFieldsToTemporarilyUnavailable() {
        var provider = SMCSensorProvider(client: MockSMCBackend(result: .success(SMCSensorReadout(temperatureCelsius: nil, fanRPM: 2100, powerWatts: nil))))

        let values = provider.sample()

        XCTAssertEqual(values.first { $0.kind == .temperature }?.state, .temporarilyUnavailable)
        XCTAssertEqual(values.first { $0.kind == .fan }?.state, .available)
        XCTAssertEqual(values.first { $0.kind == .power }?.state, .temporarilyUnavailable)
    }

    func testProviderMapsEverySMCErrorState() {
        let cases: [(SMCReadError, SensorAccessState)] = [
            (.notAuthorized, .notAuthorized),
            (.unsupportedHardware, .unsupportedHardware),
            (.temporarilyUnavailable, .temporarilyUnavailable),
            (.unknownFailure, .unknownFailure)
        ]

        for (error, expectedState) in cases {
            var provider = SMCSensorProvider(client: MockSMCBackend(result: .failure(error)))
            let values = provider.sample()
            XCTAssertEqual(values.map(\.kind), [.temperature, .fan, .power])
            XCTAssertTrue(values.allSatisfy { $0.state == expectedState }, "Failed for \(error)")
        }
    }

    func testProviderUsesSingleTimestampForSuccessfulSample() {
        var provider = SMCSensorProvider(client: MockSMCBackend(result: .success(SMCSensorReadout(temperatureCelsius: 61, fanRPM: 2100, powerWatts: 12.5))))

        let values = provider.sample()

        XCTAssertEqual(Set(values.map(\.updatedAt)).count, 1)
    }

    func testSMCKeyCatalogIncludesLegacyAndAppleSiliconTemperatureKeys() {
        XCTAssertTrue(SMCSensorKeyCatalog.temperatureKeys.starts(with: ["TC0P", "TC0E", "TC0F", "TG0P"]))
        XCTAssertTrue(SMCSensorKeyCatalog.temperatureKeys.contains("TC10"))
        XCTAssertTrue(SMCSensorKeyCatalog.temperatureKeys.contains("TC11"))
        XCTAssertTrue(SMCSensorKeyCatalog.temperatureKeys.contains("TCDX"))
        XCTAssertTrue(SMCSensorKeyCatalog.temperatureKeys.contains("TCMx"))
    }

    func testSMCKeyCatalogIncludesAppleSiliconPowerKeys() {
        XCTAssertTrue(SMCSensorKeyCatalog.powerKeys.starts(with: ["PSTR", "PC0C", "PCPC"]))
        XCTAssertTrue(SMCSensorKeyCatalog.powerKeys.contains("PHPC"))
        XCTAssertTrue(SMCSensorKeyCatalog.powerKeys.contains("PDTR"))
    }

    private func sample(
        _ client: inout SMCClient,
        _ replies: [String: Result<Double?, SMCReadError>]
    ) -> (result: Result<SMCSensorReadout, SMCReadError>, keys: [String]) {
        var keys: [String] = []
        let result = client.readSensors { key in
            keys.append(key)
            return replies[key] ?? .success(nil)
        }
        return (result, keys)
    }

    private func nativeBytes(of value: UInt32) -> [UInt8] {
        var value = value
        return withUnsafeBytes(of: &value) { Array($0) }
    }

    private func nativeBytes(of value: Float32) -> [UInt8] {
        var value = value
        return withUnsafeBytes(of: &value) { Array($0) }
    }
}

private extension Result where Success == [UInt8], Failure == SMCTransactionError {
    var success: [UInt8]? {
        guard case .success(let value) = self else {
            return nil
        }
        return value
    }

    var failure: SMCTransactionError? {
        guard case .failure(let error) = self else {
            return nil
        }
        return error
    }
}
