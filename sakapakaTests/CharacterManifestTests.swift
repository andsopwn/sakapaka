import XCTest
@testable import sakapaka

final class CharacterManifestTests: XCTestCase {
    func testDecodesManifestWithPNGAndGIFAssets() throws {
        let json = """
        {
          "id": "gunter",
          "displayName": "Gunter",
          "defaultSize": { "width": 96, "height": 104 },
          "assets": [
            { "state": "idle", "type": "png", "path": "assets/idle.png" },
            { "state": "walk", "type": "gif", "path": "assets/walk.gif" }
          ],
          "behaviors": ["idle", "wander", "react"]
        }
        """.data(using: .utf8)!

        let manifest = try JSONDecoder().decode(CharacterManifest.self, from: json)

        XCTAssertEqual(manifest.id, "gunter")
        XCTAssertEqual(manifest.displayName, "Gunter")
        XCTAssertEqual(manifest.defaultSize.width, 96)
        XCTAssertEqual(manifest.asset(for: "walk")?.type, .gif)
        XCTAssertEqual(manifest.behaviors, ["idle", "wander", "react"])
    }

    func testResolvesExtendedActionAssetsWithFallbacks() {
        let manifest = CharacterManifest(
            id: "gunter",
            displayName: "Gunter",
            defaultSize: CharacterSize(width: 96, height: 104),
            assets: [
                CharacterAsset(state: "idle", type: .png, path: "assets/idle.png"),
                CharacterAsset(state: "react", type: .gif, path: "assets/react.gif"),
                CharacterAsset(state: "hot", type: .gif, path: "assets/hot.gif")
            ],
            behaviors: CharacterAction.allCases.map(\.rawValue)
        )

        XCTAssertEqual(CharacterActionAssetResolver.asset(in: manifest, for: .hot)?.path, "assets/hot.gif")
        XCTAssertEqual(CharacterActionAssetResolver.asset(in: manifest, for: .busy)?.path, "assets/react.gif")
        XCTAssertEqual(CharacterActionAssetResolver.asset(in: manifest, for: .peek)?.path, "assets/react.gif")
    }

    func testBundledGunterManifestDeclaresDedicatedExtendedAnimations() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let characterRoot = projectRoot
            .appendingPathComponent("Resources")
            .appendingPathComponent("Characters")
            .appendingPathComponent("gunter")
        let manifestURL = characterRoot.appendingPathComponent("manifest.json")
        let manifest = try JSONDecoder().decode(CharacterManifest.self, from: Data(contentsOf: manifestURL))

        for action in [CharacterAction.hot, .busy, .curious, .peek, .pizza] {
            let asset = try XCTUnwrap(CharacterActionAssetResolver.asset(in: manifest, for: action))
            XCTAssertEqual(asset.path, "assets/\(action.rawValue).gif")
            XCTAssertTrue(FileManager.default.fileExists(atPath: characterRoot.appendingPathComponent(asset.path).path))
        }
    }

    func testLoaderLoadsValidManifests() throws {
        let rootURL = try makeCharactersRoot()
        try writeManifest(id: "gunter", displayName: "Gunter", in: rootURL.appendingPathComponent("gunter"))

        let characters = try CharacterLoader().loadCharacters(from: rootURL)

        XCTAssertEqual(characters.map(\.manifest.id), ["gunter"])
        XCTAssertEqual(characters.first?.manifest.displayName, "Gunter")
        XCTAssertEqual(characters.first?.baseURL.lastPathComponent, "gunter")
    }

    func testLoaderSkipsMissingAndInvalidManifestsWhileLoadingValidFolders() throws {
        let rootURL = try makeCharactersRoot()
        try writeManifest(id: "gunter", displayName: "Gunter", in: rootURL.appendingPathComponent("gunter"))
        try FileManager.default.createDirectory(
            at: rootURL.appendingPathComponent("missing-manifest"),
            withIntermediateDirectories: true
        )
        let invalidDirectory = rootURL.appendingPathComponent("invalid")
        try FileManager.default.createDirectory(at: invalidDirectory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: invalidDirectory.appendingPathComponent("manifest.json"))

        let characters = try CharacterLoader().loadCharacters(from: rootURL)

        XCTAssertEqual(characters.map(\.manifest.id), ["gunter"])
    }

    func testLoaderReturnsCharactersInDeterministicDirectoryOrder() throws {
        let rootURL = try makeCharactersRoot()
        try writeManifest(id: "z-character", displayName: "Z Character", in: rootURL.appendingPathComponent("zeta"))
        try writeManifest(id: "a-character", displayName: "A Character", in: rootURL.appendingPathComponent("alpha"))
        try writeManifest(id: "m-character", displayName: "M Character", in: rootURL.appendingPathComponent("middle"))

        let characters = try CharacterLoader().loadCharacters(from: rootURL)

        XCTAssertEqual(characters.map { $0.baseURL.lastPathComponent }, ["alpha", "middle", "zeta"])
    }

    func testLoaderThrowsWhenCharactersRootIsMissing() {
        let missingRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)

        XCTAssertThrowsError(try CharacterLoader().loadCharacters(from: missingRoot)) { error in
            XCTAssertEqual(error as? CharacterLoaderError, .missingCharactersDirectory)
        }
    }

    func testBundledCharactersRootFindsDirectCharactersDirectory() throws {
        let bundleRoot = try makeBundleRoot()
        let charactersRoot = bundleRoot.appendingPathComponent("Characters")
        try FileManager.default.createDirectory(at: charactersRoot, withIntermediateDirectories: true)

        XCTAssertEqual(CharacterLoader.bundledCharactersRoot(in: Bundle(url: bundleRoot)!)?.path, charactersRoot.path)
    }

    func testBundledCharactersRootFindsNestedResourcesCharactersDirectory() throws {
        let bundleRoot = try makeBundleRoot()
        let charactersRoot = bundleRoot
            .appendingPathComponent("Resources")
            .appendingPathComponent("Characters")
        try FileManager.default.createDirectory(at: charactersRoot, withIntermediateDirectories: true)

        XCTAssertEqual(CharacterLoader.bundledCharactersRoot(in: Bundle(url: bundleRoot)!)?.path, charactersRoot.path)
    }

    private func makeCharactersRoot() throws -> URL {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        return rootURL
    }

    private func makeBundleRoot() throws -> URL {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        return rootURL
    }

    private func writeManifest(id: String, displayName: String, in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = """
        {
          "id": "\(id)",
          "displayName": "\(displayName)",
          "defaultSize": { "width": 96, "height": 104 },
          "assets": [
            { "state": "idle", "type": "png", "path": "assets/idle.png" }
          ],
          "behaviors": ["idle"]
        }
        """.data(using: .utf8)!
        try json.write(to: directory.appendingPathComponent("manifest.json"))
    }
}
