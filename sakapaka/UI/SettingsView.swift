import SwiftUI

struct SettingsView: View {
    static let samplingIntervalRange = AppSettings.samplingIntervalRange
    static let samplingIntervalStep = AppSettings.samplingIntervalStep

    @ObservedObject var settingsStore: AppSettingsStore

    var body: some View {
        Form {
            Section("Metrics") {
                Stepper(
                    "Sampling: \(settingsStore.settings.samplingIntervalSeconds, specifier: "%.1f")s",
                    value: samplingInterval,
                    in: Self.samplingIntervalRange,
                    step: Self.samplingIntervalStep
                )

                ForEach(MetricKind.allCases, id: \.self) { kind in
                    Toggle(kind.shortLabel, isOn: visibleMetric(kind))
                }
            }

            Section("Character") {
                Toggle("Floating pet", isOn: floatingPetEnabled)
                Toggle("Always on top", isOn: floatingPetAlwaysOnTop)
                Toggle("System reactions", isOn: systemReactionsEnabled)
                Toggle("Cursor awareness", isOn: cursorAwarenessEnabled)
                Toggle("Sleep when idle", isOn: sleepWhenIdleEnabled)

                HStack {
                    Text("Scale")
                    Slider(value: characterScale, in: 0.5...2.0, step: 0.05)
                    Text(settingsStore.settings.characterScale, format: .number.precision(.fractionLength(2)))
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }

                HStack {
                    Text("Movement")
                    Slider(value: characterMovementSpeed, in: 0...2, step: 0.05)
                    Text(settingsStore.settings.characterMovementSpeed, format: .number.precision(.fractionLength(2)))
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
            }

            Section("Mischief") {
                Toggle("Mischief mode", isOn: mischiefEnabled)

                ForEach(PetMischief.allCases, id: \.self) { kind in
                    Toggle(kind.displayName, isOn: mischiefKindEnabled(kind))
                        .disabled(!settingsStore.settings.mischiefEnabled)
                }
            }
        }
        .padding()
        .frame(width: 380)
    }

    private var samplingInterval: Binding<Double> {
        Binding {
            settingsStore.settings.samplingIntervalSeconds
        } set: { value in
            update { $0.samplingIntervalSeconds = value }
        }
    }

    private func visibleMetric(_ kind: MetricKind) -> Binding<Bool> {
        Binding {
            settingsStore.settings.visibleMenuMetrics.contains(kind)
        } set: { value in
            update { settings in
                var selected = Set(settings.visibleMenuMetrics)
                if value {
                    selected.insert(kind)
                } else {
                    selected.remove(kind)
                }
                settings.visibleMenuMetrics = MetricKind.allCases.filter { selected.contains($0) }
            }
        }
    }

    private var floatingPetEnabled: Binding<Bool> {
        Binding {
            settingsStore.settings.floatingPetEnabled
        } set: { value in
            update { $0.floatingPetEnabled = value }
        }
    }

    private var floatingPetAlwaysOnTop: Binding<Bool> {
        Binding {
            settingsStore.settings.floatingPetAlwaysOnTop
        } set: { value in
            update { $0.floatingPetAlwaysOnTop = value }
        }
    }

    private var characterScale: Binding<Double> {
        Binding {
            settingsStore.settings.characterScale
        } set: { value in
            update { $0.characterScale = value }
        }
    }

    private var characterMovementSpeed: Binding<Double> {
        Binding {
            settingsStore.settings.characterMovementSpeed
        } set: { value in
            update { $0.characterMovementSpeed = value }
        }
    }

    private var mischiefEnabled: Binding<Bool> {
        Binding {
            settingsStore.settings.mischiefEnabled
        } set: { value in
            update { $0.mischiefEnabled = value }
        }
    }

    private func mischiefKindEnabled(_ kind: PetMischief) -> Binding<Bool> {
        Binding {
            settingsStore.settings.enabledMischiefs.contains(kind)
        } set: { value in
            update { settings in
                var selected = Set(settings.enabledMischiefs)
                if value {
                    selected.insert(kind)
                } else {
                    selected.remove(kind)
                }
                settings.enabledMischiefs = PetMischief.allCases.filter { selected.contains($0) }
            }
        }
    }

    private var sleepWhenIdleEnabled: Binding<Bool> {
        Binding {
            settingsStore.settings.sleepWhenIdleEnabled
        } set: { value in
            update { $0.sleepWhenIdleEnabled = value }
        }
    }

    private var systemReactionsEnabled: Binding<Bool> {
        Binding {
            settingsStore.settings.systemReactionsEnabled
        } set: { value in
            update { $0.systemReactionsEnabled = value }
        }
    }

    private var cursorAwarenessEnabled: Binding<Bool> {
        Binding {
            settingsStore.settings.cursorAwarenessEnabled
        } set: { value in
            update { $0.cursorAwarenessEnabled = value }
        }
    }

    private func update(_ mutate: (inout AppSettings) -> Void) {
        var settings = settingsStore.settings
        mutate(&settings)
        settingsStore.update(settings)
    }
}
