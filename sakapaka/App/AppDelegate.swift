import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settingsStore = AppSettingsStore()
    private var metricStore: MetricStore?
    private var floatingPetWindowController: FloatingPetWindowController?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let metricStore = MetricStore(settingsStore: settingsStore)
        let floatingPetWindowController = FloatingPetWindowController(
            settingsStore: settingsStore,
            metricStore: metricStore
        )
        let statusBarController = StatusBarController(
            metricStore: metricStore,
            settingsStore: settingsStore,
            petWindowController: floatingPetWindowController
        )

        self.metricStore = metricStore
        self.floatingPetWindowController = floatingPetWindowController
        self.statusBarController = statusBarController

        metricStore.start()

        if settingsStore.settings.floatingPetEnabled {
            floatingPetWindowController.show()
        }
    }
}
