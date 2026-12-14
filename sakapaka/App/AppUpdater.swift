import AppKit
import CryptoKit

struct AppRelease: Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let id: Int
        let name: String
        let digest: String?

        func verify(_ data: Data) throws {
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard !data.isEmpty, digest == "sha256:" + hash else { throw UpdateError.invalidPackage }
        }
    }

    let tagName: String
    let assets: [Asset]

    // GitHub tags are sequential (v1, v2, v3...), independent of the marketing version.
    func isNewer(than current: Int) throws -> Bool {
        let digits = tagName.dropFirst()
        guard tagName.first == "v", let number = Int(digits), number > 0,
              String(number) == digits, current > 0 else { throw UpdateError.invalidRelease }
        return number > current
    }

    func installer() throws -> URL {
        guard let asset = assets.first(where: { $0.name == "sakapaka.pkg" }), asset.id > 0 else {
            throw UpdateError.invalidPackage
        }
        let data = try Self.fetch("assets/\(asset.id)", accept: "application/octet-stream")
        try asset.verify(data)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let url = folder.appendingPathComponent("sakapaka.pkg")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func latest() throws -> Self {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let data = try fetch("latest", accept: "application/vnd.github+json")
        return try decoder.decode(Self.self, from: data)
    }

    // Let gh handle private repository access. Finder-launched apps have a minimal PATH.
    private static func fetch(_ path: String, accept: String) throws -> Data {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = ["\(home)/.local/bin/gh", "/opt/homebrew/bin/gh", "/usr/local/bin/gh", "\(home)/bin/gh"]
        guard let cli = paths.first(where: FileManager.default.isExecutableFile) else { throw UpdateError.unavailable }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cli)
        process.arguments = ["api", "--hostname", "github.com", "repos/andsopwn/sakapaka/releases/\(path)",
                             "-H", "Accept: \(accept)"]
        var environment = ProcessInfo.processInfo.environment
        environment["GH_PROMPT_DISABLED"] = "1"
        environment["GH_NO_UPDATE_NOTIFIER"] = "1"
        process.environment = environment
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 90) {
            if process.isRunning { process.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.unavailable }
        return data
    }
}

enum UpdateError: LocalizedError {
    case unavailable, invalidRelease, invalidPackage, cannotOpen

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Check your connection and make sure GitHub CLI (gh) is signed in with access to andsopwn/sakapaka."
        case .invalidRelease: return "Could not compare this release with the installed version."
        case .invalidPackage: return "The installer is missing or its SHA-256 checksum could not be verified."
        case .cannotOpen: return "macOS could not open the installer."
        }
    }
}

@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()
    static let automaticKey = "sakapaka.automaticUpdateChecks"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    @Published private(set) var busy = false
    @Published private(set) var availableTag: String?
    private var schedule: Task<Void, Never>?

    var actionTitle: String {
        if busy { return "Checking or downloading…" }
        if let availableTag { return "Update to \(availableTag)…" }
        return "Check for Updates…"
    }

    func scheduleChecks(enabled: Bool) {
        schedule?.cancel()
        schedule = nil
        guard enabled else { return }
        schedule = Task {
            while !Task.isCancelled {
                check(automatic: true)
                try? await Task.sleep(for: .seconds(86_400))
            }
        }
    }

    func check(automatic: Bool = false) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let release = try await Task.detached(priority: .utility) { try AppRelease.latest() }.value
                let current = Bundle.main.object(forInfoDictionaryKey: "SakapakaReleaseNumber") as? Int ?? 0
                availableTag = try release.isNewer(than: current) ? release.tagName : nil
                guard !automatic else { return }
                guard let tag = availableTag else {
                    alert("You’re up to date", "sakapaka \(Self.version) is installed.", "OK")
                    return
                }
                guard alert("Update to sakapaka \(tag)?",
                            "The package will be downloaded from GitHub and verified. sakapaka will quit when macOS Installer opens. Reopen sakapaka from Applications after installation.",
                            "Download & Open Installer", cancel: "Later") else { return }
                let url = try await Task.detached(priority: .utility) { try release.installer() }.value
                guard NSWorkspace.shared.open(url) else { throw UpdateError.cannotOpen }
                NSApp.terminate(nil)
            } catch {
                guard !automatic else { return }
                if alert("Update unavailable", error.localizedDescription, "View Releases", cancel: "Close") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/andsopwn/sakapaka/releases")!)
                }
            }
        }
    }

    @discardableResult
    private func alert(_ title: String, _ message: String, _ action: String, cancel: String? = nil) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: action)
        if let cancel { alert.addButton(withTitle: cancel).keyEquivalent = "\u{1b}" }
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
