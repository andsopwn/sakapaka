import XCTest
@testable import sakapaka

final class AppUpdaterTests: XCTestCase {
    func testReleaseNumbersAreComparedNumerically() throws {
        let release = AppRelease(tagName: "v10", assets: [])
        XCTAssertTrue(try release.isNewer(than: 9))
        XCTAssertFalse(try release.isNewer(than: 10))
        XCTAssertFalse(try release.isNewer(than: 11))
        XCTAssertThrowsError(try release.isNewer(than: 0))
        XCTAssertThrowsError(try AppRelease(tagName: "v11-beta", assets: []).isNewer(than: 10))
    }

    func testInstallerMustMatchGitHubDigest() throws {
        let digest = "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let asset = AppRelease.Asset(id: 1, name: "sakapaka.pkg", digest: digest)
        try asset.verify(Data("abc".utf8))
        XCTAssertThrowsError(try asset.verify(Data("abd".utf8)))
        let missing = AppRelease.Asset(id: 1, name: "sakapaka.pkg", digest: nil)
        XCTAssertThrowsError(try missing.verify(Data("abc".utf8)))
        XCTAssertThrowsError(try AppRelease(tagName: "v10", assets: []).installer())
    }
}
