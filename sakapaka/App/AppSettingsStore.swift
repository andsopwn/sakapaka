import Foundation

@MainActor
final class AppSettingsStore: ObservableObject {
    enum Storage {
        case userDefaults(UserDefaults, key: String)
        case inMemory
    }

    @Published private(set) var settings: AppSettings
    private let storage: Storage

    init(storage: Storage = .userDefaults(.standard, key: "sakapaka.settings.v1")) {
        self.storage = storage
        let loadedSettings = Self.load(from: storage)
        self.settings = loadedSettings.normalized()
        if self.settings != loadedSettings {
            save(self.settings)
        }
    }

    func update(_ settings: AppSettings) {
        let normalizedSettings = settings.normalized()
        guard self.settings != normalizedSettings else { return }
        self.settings = normalizedSettings
        save(normalizedSettings)
    }

    private static func load(from storage: Storage) -> AppSettings {
        switch storage {
        case .inMemory:
            return .default
        case let .userDefaults(defaults, key):
            guard let data = defaults.data(forKey: key),
                  let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
                return .default
            }
            return settings
        }
    }

    private func save(_ settings: AppSettings) {
        guard case let .userDefaults(defaults, key) = storage,
              let data = try? JSONEncoder().encode(settings) else {
            return
        }
        defaults.set(data, forKey: key)
    }
}
