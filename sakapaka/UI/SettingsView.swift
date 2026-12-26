import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settingsStore: AppSettingsStore
    @ObservedObject var trackpad: TrackpadController
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @ObservedObject private var updater = AppUpdater.shared
    @AppStorage(AppUpdater.automaticKey) private var automaticChecks = false

    var body: some View {
        Form {
            Section("Menu bar") {
                Picker("Layout", selection: binding(\.menuBarPreset)) {
                    ForEach(MenuBarPreset.allCases, id: \.self) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }

                if settingsStore.settings.menuBarPreset == .custom {
                    LabeledContent("Show metrics") {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 7) {
                            ForEach(MetricKind.allCases, id: \.self) { kind in
                                Toggle(kind.displayName, isOn: visibleMetric(kind))
                                    .toggleStyle(.checkbox)
                            }
                        }
                        .frame(width: 218)
                    }
                } else if settingsStore.settings.menuBarPreset == .auto {
                    Text("Shows CPU, memory and network. Switches to thermal readings when temperature, fan speed or power is high.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(settingsStore.settings.menuMetrics.map(\.displayName).joined(separator: " · "))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            Section("Trackpad") {
                Toggle("⌘ + two-finger edge scroll", isOn: binding(\.edgeScrollEnabled))
                    .toggleStyle(.switch)
                    .accessibilityLabel("Command and two-finger edge scroll")
                if settingsStore.settings.edgeScrollEnabled {
                    HStack {
                        Label("Left · Brightness", systemImage: "sun.max")
                        Spacer()
                        Label("Right · Volume", systemImage: "speaker.wave.2")
                    }
                    .font(.callout).foregroundStyle(.secondary)
                    if trackpad.status == .needsAccess {
                        HStack {
                            Text("Allow sakapaka in Accessibility to use gestures across apps.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button("Allow Access…") { trackpad.requestAccess() }
                        }
                    } else if trackpad.status == .unavailable {
                        LabeledContent("Couldn’t start trackpad controls") {
                            Button("Retry") { trackpad.configure(enabled: true) }
                        }
                    }
                }
            }

            Section("Monitoring") {
                Picker("Refresh interval", selection: binding(\.samplingIntervalSeconds)) {
                    ForEach(intervalChoices, id: \.self) { interval in
                        Text("\(interval.formatted()) s").tag(interval)
                    }
                }
                Picker("Temperature", selection: binding(\.temperatureUnit)) {
                    Text("Celsius (°C)").tag(TemperatureUnit.celsius)
                    Text("Fahrenheit (°F)").tag(TemperatureUnit.fahrenheit)
                }
                Text("Low Power Mode uses a 5-second interval while the detail panel is closed.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Hardware sensors refresh at most every 2 seconds and disk space every 30 seconds.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Updates") {
                LabeledContent("sakapaka \(AppUpdater.version)") {
                    Button(updater.actionTitle) { updater.check() }
                        .disabled(updater.busy)
                }
                Toggle("Check daily for updates", isOn: $automaticChecks)
                    .onChange(of: automaticChecks) { _, enabled in updater.scheduleChecks(enabled: enabled) }
                Text("Requires GitHub CLI access to the private repository. Downloads start only with your approval.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: setLaunchAtLogin
                ))
                if loginStatus == .requiresApproval {
                    Button("Allow in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let loginError {
                    Text(loginError).font(.callout).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
        .onAppear { refreshStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshStatus()
        }
    }

    private func refreshStatus() {
        loginStatus = SMAppService.mainApp.status
        trackpad.configure(enabled: settingsStore.settings.edgeScrollEnabled)
    }

    private var intervalChoices: [Double] {
        let choices: [Double] = [0.5, 1, 2, 5]
        let current = settingsStore.settings.samplingIntervalSeconds
        return choices.contains(current) ? choices : (choices + [current]).sorted()
    }

    private func binding<Value>(_ key: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding {
            settingsStore.settings[keyPath: key]
        } set: { value in
            var settings = settingsStore.settings
            settings[keyPath: key] = value
            settingsStore.update(settings)
        }
    }

    private func visibleMetric(_ kind: MetricKind) -> Binding<Bool> {
        Binding {
            settingsStore.settings.visibleMenuMetrics.contains(kind)
        } set: { enabled in
            var settings = settingsStore.settings
            if enabled {
                settings.visibleMenuMetrics.append(kind)
            } else {
                settings.visibleMenuMetrics.removeAll { $0 == kind }
            }
            settingsStore.update(settings)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            var settings = settingsStore.settings
            settings.launchAtLogin = enabled
            settingsStore.update(settings)
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = SMAppService.mainApp.status
    }
}
