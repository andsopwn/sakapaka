import Foundation

enum CharacterAssetType: String, Codable, Equatable {
    case png
    case gif
    case apng
    case spriteSheet
}

struct CharacterSize: Codable, Equatable {
    let width: Double
    let height: Double
}

struct CharacterAsset: Codable, Equatable {
    let state: String
    let type: CharacterAssetType
    let path: String
}

struct CharacterManifest: Codable, Equatable {
    let id: String
    let displayName: String
    let defaultSize: CharacterSize
    let assets: [CharacterAsset]
    let behaviors: [String]

    func asset(for state: String) -> CharacterAsset? {
        assets.first { $0.state == state }
    }
}
