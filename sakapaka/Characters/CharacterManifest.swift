import Foundation

enum CharacterAssetType: String, Codable, Equatable {
    case png
    case gif
    case apng
    case spriteSheet
}

enum CharacterAction: String, Codable, CaseIterable, Equatable, Sendable {
    case idle
    case walk
    case react
    case sleep
    case hot
    case busy
    case curious
    case peek
    case pizza
    case ball
    case bone
    case tug
    case treat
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

enum CharacterActionAssetResolver {
    static func asset(in manifest: CharacterManifest, for action: CharacterAction) -> CharacterAsset? {
        for candidate in candidateStates(for: action) {
            if let asset = manifest.asset(for: candidate.rawValue) {
                return asset
            }
        }
        return manifest.assets.first
    }

    private static func candidateStates(for action: CharacterAction) -> [CharacterAction] {
        switch action {
        case .idle:
            return [.idle]
        case .walk:
            return [.walk, .idle]
        case .react:
            return [.react, .idle]
        case .sleep:
            return [.sleep, .idle]
        case .hot, .busy, .curious, .peek, .pizza, .ball, .bone, .tug, .treat:
            return [action, .curious, .react, .idle]
        }
    }
}
