import CoreGraphics
import ImageIO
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
        XCTAssertEqual(CharacterActionAssetResolver.asset(in: manifest, for: .ball)?.path, "assets/react.gif")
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

    func testBundledDogManifestDeclaresCareAndPlayAnimations() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let characterRoot = projectRoot
            .appendingPathComponent("Resources")
            .appendingPathComponent("Characters")
            .appendingPathComponent("dog")
        let manifestURL = characterRoot.appendingPathComponent("manifest.json")
        let manifest = try JSONDecoder().decode(CharacterManifest.self, from: Data(contentsOf: manifestURL))

        XCTAssertEqual(manifest.id, "dog")
        XCTAssertEqual(manifest.displayName, "Dog")

        for action in [CharacterAction.idle, .walk, .react, .sleep, .ball, .bone, .tug, .treat] {
            let asset = try XCTUnwrap(CharacterActionAssetResolver.asset(in: manifest, for: action))
            XCTAssertEqual(asset.path, "assets/\(action.rawValue).gif")
            XCTAssertTrue(FileManager.default.fileExists(atPath: characterRoot.appendingPathComponent(asset.path).path))
        }
    }

    func testCharacterAssetAuditReportsMissingFilesAndMissingActions() throws {
        let rootURL = try makeCharactersRoot()
        let characterDirectory = rootURL.appendingPathComponent("test-character")
        try FileManager.default.createDirectory(at: characterDirectory, withIntermediateDirectories: true)
        let manifest = CharacterManifest(
            id: "test",
            displayName: "Test",
            defaultSize: CharacterSize(width: 96, height: 104),
            assets: [
                CharacterAsset(state: "idle", type: .png, path: "assets/idle.png"),
                CharacterAsset(state: "walk", type: .gif, path: "assets/missing-walk.gif")
            ],
            behaviors: ["idle", "walk", "sleep"]
        )
        let assetsDirectory = characterDirectory.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)
        try Data().write(to: assetsDirectory.appendingPathComponent("idle.png"))

        let audit = CharacterAssetAudit.audit(
            character: LoadedCharacter(manifest: manifest, baseURL: characterDirectory)
        )

        XCTAssertEqual(audit.missingPaths, ["assets/missing-walk.gif"])
        XCTAssertEqual(audit.missingActions, [.sleep])
        XCTAssertEqual(audit.summary, "1 missing file, 1 missing action")
    }

    func testBundledDogAssetAuditIsValid() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let characterRoot = projectRoot
            .appendingPathComponent("Resources")
            .appendingPathComponent("Characters")
            .appendingPathComponent("dog")
        let manifestURL = characterRoot.appendingPathComponent("manifest.json")
        let manifest = try JSONDecoder().decode(CharacterManifest.self, from: Data(contentsOf: manifestURL))

        let audit = CharacterAssetAudit.audit(character: LoadedCharacter(manifest: manifest, baseURL: characterRoot))

        XCTAssertTrue(audit.isValid)
        XCTAssertEqual(audit.previewActions, [.idle, .walk])
    }

    func testBundledDogWalkKeepsStableVerticalScaleAcrossFrames() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let walkURL = projectRoot
            .appendingPathComponent("Resources")
            .appendingPathComponent("Characters")
            .appendingPathComponent("dog")
            .appendingPathComponent("assets")
            .appendingPathComponent("walk.gif")

        let frameBounds = try alphaBoundsByFrame(in: walkURL)
        XCTAssertGreaterThan(frameBounds.count, 1)

        let heights = frameBounds.map(\.height)
        let topEdges = frameBounds.map(\.minY)
        XCTAssertLessThanOrEqual((heights.max() ?? 0) - (heights.min() ?? 0), 4)
        XCTAssertLessThanOrEqual((topEdges.max() ?? 0) - (topEdges.min() ?? 0), 4)
    }

    func testBundledDogWalkMatchesIdleVisibleScale() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let characterRoot = projectRoot
            .appendingPathComponent("Resources")
            .appendingPathComponent("Characters")
            .appendingPathComponent("dog")
            .appendingPathComponent("assets")
        let idleURL = characterRoot.appendingPathComponent("idle.gif")
        let walkURL = characterRoot.appendingPathComponent("walk.gif")

        let idleBounds = try XCTUnwrap(alphaBoundsByFrame(in: idleURL).first)
        let walkBounds = try alphaBoundsByFrame(in: walkURL)
        XCTAssertGreaterThan(walkBounds.count, 1)

        let largestWalkHeight = try XCTUnwrap(walkBounds.map(\.height).max())
        let lowestWalkEdge = try XCTUnwrap(walkBounds.map(\.maxY).max())
        XCTAssertEqual(largestWalkHeight, idleBounds.height, accuracy: 6)
        XCTAssertEqual(lowestWalkEdge, idleBounds.maxY, accuracy: 6)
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

    private func alphaBoundsByFrame(in url: URL) throws -> [CGRect] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            XCTFail("Unable to read image source at \(url.path)")
            return []
        }

        return try (0..<CGImageSourceGetCount(source)).compactMap { frameIndex in
            guard let image = CGImageSourceCreateImageAtIndex(source, frameIndex, nil) else {
                return nil
            }
            return try alphaBounds(in: image)
        }
    }

    private func alphaBounds(in image: CGImage) throws -> CGRect {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Unable to create bitmap context")
            return .null
        }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        for y in 0..<height {
            for x in 0..<width {
                let alpha = pixels[((y * width) + x) * 4 + 3]
                guard alpha > 10 else { continue }
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }

        guard maxX >= minX, maxY >= minY else {
            return .null
        }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}
