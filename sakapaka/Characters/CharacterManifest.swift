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

struct CharacterAssetAudit: Equatable {
    let missingPaths: [String]
    let missingActions: [CharacterAction]
    let previewActions: [CharacterAction]

    var isValid: Bool {
        missingPaths.isEmpty && missingActions.isEmpty
    }

    var summary: String {
        if isValid {
            return "All assets ready"
        }

        let fileText = countText(missingPaths.count, singular: "missing file", plural: "missing files")
        let actionText = countText(missingActions.count, singular: "missing action", plural: "missing actions")
        return [fileText, actionText].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func audit(character: LoadedCharacter, fileManager: FileManager = .default) -> CharacterAssetAudit {
        let missingPaths = character.manifest.assets
            .map(\.path)
            .filter { path in
                !fileManager.fileExists(atPath: character.baseURL.appendingPathComponent(path).path)
            }

        let declaredActions = Set(character.manifest.behaviors.compactMap(CharacterAction.init(rawValue:)))
        let missingActions = CharacterAction.allCases.filter { action in
            declaredActions.contains(action) && character.manifest.asset(for: action.rawValue) == nil
        }

        let previewActions = [CharacterAction.idle, .walk].filter { action in
            CharacterActionAssetResolver.asset(in: character.manifest, for: action) != nil
        }

        return CharacterAssetAudit(
            missingPaths: missingPaths.sorted(),
            missingActions: missingActions,
            previewActions: previewActions
        )
    }

    private func countText(_ count: Int, singular: String, plural: String) -> String {
        guard count > 0 else { return "" }
        return "\(count) \(count == 1 ? singular : plural)"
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
