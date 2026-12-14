import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settingsStore = AppSettingsStore()
    private var metricStore: MetricStore?
    private var statusBarController: StatusBarController?
    private var powerStateObservation: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let metricStore = MetricStore(settingsStore: settingsStore)
        self.metricStore = metricStore
        statusBarController = StatusBarController(metricStore: metricStore, settingsStore: settingsStore)
        let processInfo = ProcessInfo.processInfo
        powerStateObservation = NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange, object: processInfo)
            .receive(on: DispatchQueue.main)
            .sink { [weak metricStore] _ in
                metricStore?.isLowPowerModeEnabled = processInfo.isLowPowerModeEnabled
            }
        metricStore.isLowPowerModeEnabled = processInfo.isLowPowerModeEnabled
        metricStore.start()
        AppUpdater.shared.scheduleChecks(enabled: UserDefaults.standard.bool(forKey: AppUpdater.automaticKey))
    }

    func applicationWillTerminate(_ notification: Notification) {
        powerStateObservation?.cancel()
        metricStore?.stop()
    }
}
