import AppKit
import SwiftUI

struct DetailPanelView: View {
    @ObservedObject var metricStore: MetricStore
    @ObservedObject var settingsStore: AppSettingsStore
    let toggleFloatingPet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("sakapaka")
                    .font(.headline)

                Spacer()

                SettingsLink {
                    Image(systemName: "gearshape")
                        .imageScale(.medium)
                }
                .buttonStyle(.borderless)
                .help("Open settings")

                Button(action: toggleFloatingPet) {
                    Image(systemName: "figure.walk")
                        .imageScale(.medium)
                }
                .buttonStyle(.borderless)
                .help(settingsStore.settings.floatingPetEnabled ? "Hide floating pet" : "Show floating pet")

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .imageScale(.medium)
                }
                .buttonStyle(.borderless)
                .help("Quit sakapaka")
            }

            VStack(spacing: 2) {
                ForEach(MetricKind.allCases, id: \.self) { kind in
                    let metric = metricStore.snapshot.values[kind]
                    MetricRowView(
                        title: kind.shortLabel,
                        value: displayValue(for: kind, metric: metric),
                        state: metricState(metric)
                    )
                }
            }

            Divider()

            Text(sensorSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 320)
    }

    private var sensorSummary: String {
        let values = MetricKind.allCases.compactMap { metricStore.snapshot.values[$0] }
        guard !values.isEmpty else {
            return "Sensor summary: waiting for first sample"
        }

        let availableCount = values.filter { $0.state == .available }.count
        if availableCount == values.count {
            return "Sensor summary: all metrics available"
        }

        let unavailable = values
            .filter { $0.state != .available }
            .map { "\($0.kind.shortLabel) \($0.state.displayText)" }
            .joined(separator: ", ")

        return "Sensor summary: \(availableCount)/\(values.count) available" + (unavailable.isEmpty ? "" : " - \(unavailable)")
    }

    private func metricState(_ metric: MetricValue?) -> SensorAccessState {
        metric?.state ?? .temporarilyUnavailable
    }

    private func displayValue(for kind: MetricKind, metric: MetricValue?) -> String {
        guard let metric, metric.state == .available, let value = metric.value else {
            return metric?.state.displayText ?? "--"
        }

        switch kind {
        case .cpu, .memory, .disk:
            return MetricFormatter.percent(value)
        case .network:
            return "\(MetricFormatter.bytes(value))/s"
        case .temperature:
            return MetricFormatter.temperatureCelsius(value)
        case .fan:
            return MetricFormatter.fanRPM(value)
        case .power:
            return MetricFormatter.powerWatts(value)
        }
    }
}
