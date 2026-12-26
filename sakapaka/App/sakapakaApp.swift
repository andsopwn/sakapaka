import SwiftUI

@main
struct sakapakaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(settingsStore: appDelegate.settingsStore, trackpad: appDelegate.trackpad)
        }
    }
}
