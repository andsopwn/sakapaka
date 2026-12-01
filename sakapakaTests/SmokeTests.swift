import XCTest
@testable import sakapaka

final class SmokeTests: XCTestCase {
    func testAppBundleContainsCompiledIconAndOmitsCharacterPack() {
        XCTAssertNotNil(Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
        XCTAssertNil(Bundle.main.url(forResource: "Characters", withExtension: nil, subdirectory: "Resources"))
    }
}
