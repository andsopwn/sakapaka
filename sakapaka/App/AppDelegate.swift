import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settingsStore = AppSettingsStore()
    let trackpad = TrackpadController()
    private var metricStore: MetricStore?
    private var statusBarController: StatusBarController?
    private var powerStateObservation: AnyCancellable?
    private var trackpadObservation: AnyCancellable?
    private var wakeObservation: AnyCancellable?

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

        trackpadObservation = settingsStore.$settings.map(\.edgeScrollEnabled).removeDuplicates()
            .sink { [weak self] enabled in self?.trackpad.configure(enabled: enabled) }
        wakeObservation = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                trackpad.stop()
                trackpad.configure(enabled: settingsStore.settings.edgeScrollEnabled)
            }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        trackpad.screensChanged()
    }

    func applicationWillTerminate(_ notification: Notification) {
        trackpad.stop()
        powerStateObservation?.cancel()
        metricStore?.stop()
    }
}
