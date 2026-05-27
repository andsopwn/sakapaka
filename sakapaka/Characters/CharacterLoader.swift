import Foundation

struct LoadedCharacter: Equatable {
    let manifest: CharacterManifest
    let baseURL: URL
}

enum CharacterLoaderError: Error, Equatable {
    case missingCharactersDirectory
    case missingManifest(URL)
    case invalidManifest(URL)
}

struct CharacterLoader {
    static func bundledCharactersRoot(in bundle: Bundle = .main) -> URL? {
        let candidates = [
            bundle.url(forResource: "Characters", withExtension: nil),
            bundle.url(forResource: "Characters", withExtension: nil, subdirectory: "Resources"),
            bundle.resourceURL?.appendingPathComponent("Characters", isDirectory: true),
            bundle.resourceURL?
                .appendingPathComponent("Resources", isDirectory: true)
                .appendingPathComponent("Characters", isDirectory: true)
        ]

        return candidates.compactMap { $0 }.first { url in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                && isDirectory.boolValue
        }
    }

    func loadCharacters(from rootURL: URL) throws -> [LoadedCharacter] {
        let fileManager = FileManager.default
        guard let directories = try? fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw CharacterLoaderError.missingCharactersDirectory
        }

        let decoder = JSONDecoder()
        return directories
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { directory in
                let values = try? directory.resourceValues(forKeys: [.isDirectoryKey])
                guard values?.isDirectory == true else { return nil }
                let manifestURL = directory.appendingPathComponent("manifest.json")
                guard fileManager.fileExists(atPath: manifestURL.path) else {
                    return nil
                }
                guard let data = try? Data(contentsOf: manifestURL),
                      let manifest = try? decoder.decode(CharacterManifest.self, from: data) else {
                    return nil
                }
                return LoadedCharacter(manifest: manifest, baseURL: directory)
            }
    }
}
