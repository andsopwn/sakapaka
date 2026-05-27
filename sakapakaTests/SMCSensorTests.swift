import XCTest
@testable import sakapaka

final class SMCSensorTests: XCTestCase {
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
