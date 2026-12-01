import XCTest
@testable import sakapaka

final class MetricFormatterTests: XCTestCase {
    func testFormatsPercentWithoutTrailingDecimals() {
        XCTAssertEqual(MetricFormatter.percent(42.2), "42%")
        XCTAssertEqual(MetricFormatter.percent(99.9), "100%")
    }

    func testFormatsBytesAsHumanReadableBinaryUnits() {
        XCTAssertEqual(MetricFormatter.bytes(512), "512 B")
        XCTAssertEqual(MetricFormatter.bytes(1_048_576), "1.0 MB")
        XCTAssertEqual(MetricFormatter.bytes(1_073_741_824), "1.0 GB")
    }

    func testFormatsTemperatureAndFanValues() {
        XCTAssertEqual(MetricFormatter.temperature(62.4), "62°C")
        XCTAssertEqual(MetricFormatter.temperature(0, unit: .fahrenheit), "32°F")
        XCTAssertEqual(MetricFormatter.fanRPM(1987), "1987 RPM")
        XCTAssertEqual(MetricFormatter.powerWatts(12.5), "12.5 W")
    }
}
