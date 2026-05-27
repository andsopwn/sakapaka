import XCTest
@testable import sakapaka

final class SmokeTests: XCTestCase {
    func testAppSettingsDefaultSamplingIntervalIsHalfSecond() {
        XCTAssertEqual(AppSettings.default.samplingIntervalSeconds, 0.5)
    }
}
