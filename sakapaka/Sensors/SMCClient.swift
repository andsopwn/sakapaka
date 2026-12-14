import Foundation
import IOKit

struct SMCSensorReadout: Equatable, Sendable {
    let temperatureCelsius: Double?
    let fanRPM: Double?
    let powerWatts: Double?
    var temperatureComponents: [String: Double] = [:]
}

enum SMCReadError: Error, Equatable, Sendable {
    case notAuthorized
    case unsupportedHardware
    case temporarilyUnavailable
    case unknownFailure

    var sensorState: SensorAccessState {
        switch self {
        case .notAuthorized:
            return .notAuthorized
        case .unsupportedHardware:
            return .unsupportedHardware
        case .temporarilyUnavailable:
            return .temporarilyUnavailable
        case .unknownFailure:
            return .unknownFailure
        }
    }
}

protocol SMCBackend {
    mutating func readSensors() -> Result<SMCSensorReadout, SMCReadError>
}

enum SMCSensorKeyCatalog {
    // These are sensor locations, not a one-to-one mapping to CPU cores.
    // Only use this set on the Mac mini where the keys were observed.
    static func cpuTemperatureKeys(for model: String) -> [String] {
        guard model == "Mac18,5" else { return [] }
        return [
            "Tp05", "Tp07", "Tp09", "Tp0A", "Tp0E", "Tp0G", "Tp0I", "Tp0L",
            "Tp0b", "Tp0d", "Tp0g", "Tp0j", "Tp0m", "Tp0o", "Tp0r", "Tp0t",
            "Tp0u", "Tp0w", "Tp0x", "Tp0y", "Tp0z",
            "Te07", "Te08", "Te09", "Te0c", "Te0e", "Te0f", "Te0g", "Te0h", "Te0i"
        ]
    }

    static let temperatureKeys = [
        "TC0P", "TC0E", "TC0F", "TG0P",
        "TC10", "TC11", "TC12", "TC13",
        "TC20", "TC21", "TC22", "TC23",
        "TC30", "TC31", "TC32", "TC33",
        "TCDX", "TCHP", "TCMb", "TCMx", "TCMz",
        "TAOL", "TB0T", "TB1T", "TB2T"
    ]

    static let fanRPMKeys = ["F0Ac", "F1Ac"]

    static let powerKeys = [
        "PSTR", "PC0C", "PCPC",
        "PHPC", "PDTR", "PMVC", "PMVR", "P5SR", "PCMC"
    ]
}

struct MockSMCBackend: SMCBackend {
    let result: Result<SMCSensorReadout, SMCReadError>

    func readSensors() -> Result<SMCSensorReadout, SMCReadError> {
        result
    }
}

struct SMCClient: SMCBackend {
    private static let appleSMCServiceName = "AppleSMC"
    private static let smcCallSelector: UInt32 = 2
    private static let cpuTemperatureKeys: [String] = {
        var model = [UInt8](repeating: 0, count: 256)
        var size = model.count
        guard sysctlbyname("hw.model", &model, &size, nil, 0) == 0 else { return [] }
        let name = String(decoding: model.prefix { $0 != 0 }, as: UTF8.self)
        return SMCSensorKeyCatalog.cpuTemperatureKeys(for: name)
    }()

    private var temperatureKey: String?
    private var fanKey: String?
    private var powerKey: String?

    mutating func readSensors() -> Result<SMCSensorReadout, SMCReadError> {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(Self.appleSMCServiceName))
        guard service != IO_OBJECT_NULL else {
            return .failure(.unsupportedHardware)
        }
        defer { IOObjectRelease(service) }

        var connection = io_connect_t()
        let openResult = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard openResult == kIOReturnSuccess else {
            if openResult == kIOReturnNotPermitted || openResult == kIOReturnNotPrivileged {
                return .failure(.notAuthorized)
            }
            return .failure(.temporarilyUnavailable)
        }
        defer { IOServiceClose(connection) }

        return readSensors(cpuTemperatureKeys: Self.cpuTemperatureKeys) { Self.readValue(for: $0, connection: connection) }
    }

    mutating func readSensors(
        cpuTemperatureKeys: [String] = [],
        using readValue: (String) -> Result<Double?, SMCReadError>
    ) -> Result<SMCSensorReadout, SMCReadError> {
        let temperatureResult = Self.firstDecodedValue(
            for: SMCSensorKeyCatalog.temperatureKeys,
            preferredKey: &temperatureKey,
            acceptedRange: -40...130,
            readValue: readValue
        )
        let fanResult = Self.firstDecodedValue(
            for: SMCSensorKeyCatalog.fanRPMKeys,
            preferredKey: &fanKey,
            acceptedRange: 0...20_000,
            readValue: readValue
        )
        let powerResult = Self.firstDecodedValue(
            for: SMCSensorKeyCatalog.powerKeys,
            preferredKey: &powerKey,
            acceptedRange: 0.01...500,
            readValue: readValue
        )
        let results = [temperatureResult, fanResult, powerResult]

        if results.contains(where: { $0.failure == .notAuthorized }) {
            return .failure(.notAuthorized)
        }

        var temperature = temperatureResult.valueOrNil
        var components: [String: Double] = [:]
        if !cpuTemperatureKeys.isEmpty {
            var total = 0.0
            var hottest = 0.0
            var count = 0
            for key in cpuTemperatureKeys {
                let result = readValue(key)
                if result.failure == .notAuthorized { return .failure(.notAuthorized) }
                guard let value = result.valueOrNil, value > 0, value <= 130 else { continue }
                total += value
                hottest = max(hottest, value)
                count += 1
            }
            if temperatureKey == "TCMb" { components["TCMb"] = temperature }
            if count >= 2 {
                temperature = total / Double(count)
                components["cpuSensorCount"] = Double(count)
                components["cpuMax"] = hottest
            }
        }
        let fan = fanResult.valueOrNil
        let power = powerResult.valueOrNil

        guard temperature != nil || fan != nil || power != nil else {
            return .failure(results.compactMap(\.failure).first ?? .temporarilyUnavailable)
        }

        return .success(SMCSensorReadout(temperatureCelsius: temperature, fanRPM: fan, powerWatts: power,
                                         temperatureComponents: components))
    }

    private static func firstDecodedValue(
        for keys: [String],
        preferredKey: inout String?,
        acceptedRange: ClosedRange<Double>,
        readValue: (String) -> Result<Double?, SMCReadError>
    ) -> Result<Double?, SMCReadError> {
        let preferredResult = preferredKey.map(readValue)
        if let value = preferredResult?.valueOrNil, acceptedRange.contains(value) {
            return .success(value)
        }
        if preferredResult?.failure == .notAuthorized {
            return .failure(.notAuthorized)
        }

        var lastFailure: SMCReadError?
        for key in keys {
            // Reuse the first probe at its catalog position to preserve failure precedence.
            let result = (key == preferredKey ? preferredResult : nil) ?? readValue(key)
            switch result {
            case .success(let value):
                if let value, acceptedRange.contains(value) {
                    preferredKey = key
                    return .success(value)
                }
            case .failure(.notAuthorized):
                return .failure(.notAuthorized)
            case .failure(let error):
                lastFailure = error
            }
        }
        if let lastFailure {
            return .failure(lastFailure)
        }
        return .success(nil)
    }

    private static func readValue(for key: String, connection: io_connect_t) -> Result<Double?, SMCReadError> {
        guard let keyCode = SMCParameterCodec.keyCode(for: key) else {
            return .success(nil)
        }

        switch readKeyInfo(keyCode: keyCode, connection: connection) {
        case .success(let keyInfo):
            guard keyInfo.dataSize > 0 else {
                return .success(nil)
            }
            switch readBytes(keyCode: keyCode, keyInfo: keyInfo, connection: connection) {
            case .success(let bytes):
                return .success(SMCParameterCodec.decode(bytes: bytes, dataType: keyInfo.dataType))
            case .failure(let error):
                return .failure(error)
            }
        case .failure(.temporarilyUnavailable):
            return .success(nil)
        case .failure(let error):
            return .failure(error)
        }
    }

    private static func readKeyInfo(keyCode: UInt32, connection: io_connect_t) -> Result<SMCKeyInfo, SMCReadError> {
        let input = SMCParameterCodec.makeKeyInfoRequest(keyCode: keyCode)
        switch callSMC(connection: connection, input: input) {
        case .success(let output):
            guard let keyInfo = SMCParameterCodec.keyInfo(from: output) else {
                return .failure(.temporarilyUnavailable)
            }
            return .success(keyInfo)
        case .failure(let error):
            return .failure(error.sensorError)
        }
    }

    private static func readBytes(keyCode: UInt32, keyInfo: SMCKeyInfo, connection: io_connect_t) -> Result<[UInt8], SMCReadError> {
        let input = SMCParameterCodec.makeReadBytesRequest(keyCode: keyCode, keyInfo: keyInfo)
        switch callSMC(connection: connection, input: input) {
        case .success(let output):
            guard let payload = SMCParameterCodec.payload(from: output, dataSize: keyInfo.dataSize) else {
                return .failure(.temporarilyUnavailable)
            }
            return .success(payload)
        case .failure(let error):
            return .failure(error.sensorError)
        }
    }

    private static func callSMC(connection: io_connect_t, input: [UInt8]) -> Result<[UInt8], SMCTransactionError> {
        var output = [UInt8](repeating: 0, count: SMCParameterCodec.parameterSize)
        var outputSize = MemoryLayout<UInt8>.stride * output.count

        let result = input.withUnsafeBytes { inputBuffer in
            output.withUnsafeMutableBytes { outputBuffer in
                IOConnectCallStructMethod(
                    connection,
                    Self.smcCallSelector,
                    inputBuffer.baseAddress,
                    input.count,
                    outputBuffer.baseAddress,
                    &outputSize
                )
            }
        }

        guard result == kIOReturnSuccess else {
            if result == kIOReturnNotPermitted || result == kIOReturnNotPrivileged {
                return .failure(.notAuthorized)
            }
            return .failure(.temporarilyUnavailable)
        }

        guard outputSize > 0 else {
            return .failure(.temporarilyUnavailable)
        }

        return SMCTransactionValidator.validatedOutput(output, outputSize: outputSize)
    }
}

enum SMCTransactionValidator {
    static func validatedOutput(_ output: [UInt8], outputSize: Int) -> Result<[UInt8], SMCTransactionError> {
        guard outputSize >= SMCParameterCodec.statusOffset + 1,
              outputSize <= output.count else {
            return .failure(.temporarilyUnavailable)
        }

        let status = SMCParameterCodec.commandStatus(from: output)
        guard status.result == SMCParameterCodec.successResult, status.status == 0 else {
            if status.result == SMCParameterCodec.keyNotFoundResult {
                return .failure(.temporarilyUnavailable)
            }
            return .failure(.unknownFailure)
        }

        return .success(outputSize == output.count ? output : Array(output.prefix(outputSize)))
    }
}

enum SMCParameterCodec {
    static let parameterSize = 80
    static let keyInfoOffset = 28
    static let resultOffset = 40
    static let statusOffset = 41
    static let data8Offset = 42
    static let bytesOffset = 48
    static let readBytesCommand: UInt8 = 5
    static let readKeyInfoCommand: UInt8 = 9
    static let successResult: UInt8 = 0
    static let keyNotFoundResult: UInt8 = 0x84

    static func makeKeyInfoRequest(keyCode: UInt32) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: parameterSize)
        writeNativeUInt32(keyCode, to: &bytes, at: 0)
        bytes[data8Offset] = readKeyInfoCommand
        return bytes
    }

    static func makeReadBytesRequest(keyCode: UInt32, keyInfo: SMCKeyInfo) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: parameterSize)
        writeNativeUInt32(keyCode, to: &bytes, at: 0)
        writeNativeUInt32(keyInfo.dataSize, to: &bytes, at: keyInfoOffset)
        writeNativeUInt32(keyInfo.dataType, to: &bytes, at: keyInfoOffset + 4)
        bytes[data8Offset] = readBytesCommand
        return bytes
    }

    static func keyInfo(from bytes: [UInt8]) -> SMCKeyInfo? {
        guard bytes.count >= keyInfoOffset + 8 else {
            return nil
        }
        return SMCKeyInfo(
            dataSize: readNativeUInt32(from: bytes, at: keyInfoOffset),
            dataType: readNativeUInt32(from: bytes, at: keyInfoOffset + 4)
        )
    }

    static func payload(from bytes: [UInt8], dataSize: UInt32) -> [UInt8]? {
        let count = min(Int(dataSize), 32)
        guard count > 0, bytes.count >= bytesOffset + count else {
            return nil
        }
        return Array(bytes[bytesOffset..<(bytesOffset + count)])
    }

    static func commandStatus(from bytes: [UInt8]) -> (result: UInt8, status: UInt8) {
        guard bytes.count > statusOffset else {
            return (result: 0xff, status: 0xff)
        }
        return (result: bytes[resultOffset], status: bytes[statusOffset])
    }

    static func decode(bytes: [UInt8], dataType: UInt32) -> Double? {
        switch dataType {
        case keyCode(for: "sp78"):
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
            return Double(raw) / 256.0
        case keyCode(for: "fpe2"):
            guard bytes.count >= 2 else { return nil }
            let raw = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
            return Double(raw) / 4.0
        case keyCode(for: "flt "):
            guard bytes.count >= 4 else { return nil }
            let raw = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float32(bitPattern: raw))
        default:
            return nil
        }
    }

    static func keyCode(for key: String) -> UInt32? {
        guard key.utf8.count == 4 else { return nil }
        return key.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func writeNativeUInt32(_ value: UInt32, to bytes: inout [UInt8], at offset: Int) {
        guard bytes.count >= offset + 4 else {
            return
        }
        var value = value
        withUnsafeBytes(of: &value) { valueBytes in
            bytes.replaceSubrange(offset..<(offset + 4), with: valueBytes)
        }
    }

    private static func readNativeUInt32(from bytes: [UInt8], at offset: Int) -> UInt32 {
        guard bytes.count >= offset + 4 else {
            return 0
        }
        return bytes.withUnsafeBytes { rawBuffer in
            rawBuffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }
    }
}

struct SMCKeyInfo: Equatable, Sendable {
    let dataSize: UInt32
    let dataType: UInt32
}

enum SMCTransactionError: Error, Equatable, Sendable {
    case notAuthorized
    case temporarilyUnavailable
    case unknownFailure

    var sensorError: SMCReadError {
        switch self {
        case .notAuthorized:
            return .notAuthorized
        case .temporarilyUnavailable:
            return .temporarilyUnavailable
        case .unknownFailure:
            return .unknownFailure
        }
    }
}

private extension Result where Success == Double?, Failure == SMCReadError {
    var valueOrNil: Double? {
        guard case .success(let value) = self else {
            return nil
        }
        return value
    }

    var failure: SMCReadError? {
        guard case .failure(let error) = self else {
            return nil
        }
        return error
    }
}
