import AppKit
import Combine
import SwiftUI

struct DetailPanelView: View {
    let metricStore: MetricStore
    let settingsStore: AppSettingsStore
    let closePopover: () -> Void
    @Environment(\.openSettings) private var openSettings
    @AppStorage("sakapaka.detailMetric") private var selection = MetricKind.cpu
    @AppStorage("sakapaka.detailHistoryMinutes") private var historyRange = HistoryRange.oneMinute
    @State private var sensorsExpanded = false
    @ObservedObject private var updater = AppUpdater.shared

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(DetailPanelModel.resources, id: \.self) { kind in
                            LivePanelValue(DetailPanelModel.reading(for: kind, store: metricStore, settings: settingsStore)) { value in
                                resourceButton(kind, value: value)
                            }
                        }
                    }
                    historyCard
                    if selection == .cpu || selection == .memory {
                        TopProcessesView(kind: selection)
                            .id(selection)
                    }
                    sensorCard
                }
                .padding(16)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("sakapaka").font(.title3.weight(.semibold))
                LivePanelValue(metricStore.$snapshot.map(\.sampledAt)
                    .removeDuplicates { previous, current in
                        let empty = MetricSnapshot.empty.sampledAt
                        if previous == empty || current == empty { return previous == current }
                        return floor(previous.timeIntervalSince1970) == floor(current.timeIntervalSince1970)
                    }
                    .combineLatest(settingsStore.$settings.map(\.samplingIntervalSeconds).removeDuplicates())) { sampledAt, interval in
                    if sampledAt == MetricSnapshot.empty.sampledAt {
                        Text("Waiting for first sample").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Updated \(sampledAt.formatted(date: .omitted, time: .standard)) · \(interval.formatted())s")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            Button {
                openSettings()
                closePopover()
            } label: {
                Image(systemName: "gearshape").frame(width: 26, height: 26)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(",")
            .accessibilityLabel("Settings")
            .help("Open settings")

            Menu {
                Button(updater.actionTitle) {
                    closePopover()
                    updater.check()
                }
                .disabled(updater.busy)
                Divider()
                Button("Quit sakapaka") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            } label: {
                Image(systemName: updater.availableTag == nil ? "ellipsis.circle" : "arrow.down.circle.fill")
                    .frame(width: 26, height: 26)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More actions")
            .help(updater.availableTag == nil ? "More actions" : updater.actionTitle)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func resourceButton(_ kind: MetricKind, value: String) -> some View {
        let selected = kind == selection
        return Button {
            selection = kind
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: kind.symbol).foregroundStyle(kind.tint)
                    Text(kind.displayName).foregroundStyle(.secondary)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark").foregroundStyle(kind.tint)
                    }
                }
                .font(.caption.weight(.semibold))
                Text(value)
                    .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(selected ? kind.tint.opacity(0.12) : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? kind.tint : .secondary.opacity(0.22), lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.displayName)
        .accessibilityValue(value)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("Show \(kind.displayName) history")
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(selection.displayName) history").font(.headline)
                Spacer()
                Picker("History range", selection: $historyRange) {
                    ForEach(HistoryRange.allCases, id: \.self) { range in
                        Text("\(range.rawValue) min").tag(range)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }
            if selection == .network {
                HStack(spacing: 12) {
                    Label("Download", systemImage: "arrow.down").foregroundStyle(.blue)
                    Label("Upload", systemImage: "arrow.up").foregroundStyle(.orange)
                }
                .font(.caption.weight(.medium))
            }
            MetricGraph(kind: selection, range: historyRange, metricStore: metricStore)
                .frame(height: 58)
                .accessibilityHidden(true)
            HStack {
                Text("\(historyRange.rawValue) min ago")
                Spacer()
                Text("Now")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            LivePanelValue(DetailPanelModel.historyRows(for: selection, range: historyRange, store: metricStore)) { rows in
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    ForEach(0..<((rows.count + 1) / 2), id: \.self) { pair in
                        let index = pair * 2
                        GridRow {
                            valueRow(rows[index])
                                .gridCellColumns(index + 1 == rows.count ? 2 : 1)
                            if index + 1 < rows.count { valueRow(rows[index + 1]) }
                        }
                    }
                }
            }
            .id(selection)
            .id(historyRange)
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.16)) }
    }

    private func valueRow(_ row: DetailPanelRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(row.label).foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Text(row.value).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private var sensorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                sensorsExpanded.toggle()
            } label: {
                HStack {
                    Text("Hardware sensors").font(.headline)
                    Spacer()
                    LivePanelValue(DetailPanelModel.sensorSummary(store: metricStore)) { summary in
                        Text(summary).font(.caption).foregroundStyle(.secondary)
                    }
                    Image(systemName: sensorsExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(sensorsExpanded ? "Expanded" : "Collapsed")
            .help("Show or hide sensor diagnostics")
            HStack(alignment: .top, spacing: 8) {
                ForEach(SensorDiagnostics.diagnosedKinds, id: \.self) { kind in
                    VStack(alignment: .leading, spacing: 3) {
                        if kind == .temperature {
                            LivePanelValue(metricStore.$snapshot.map {
                                $0.values[.temperature]?.components["cpuSensorCount"] == nil ? "Temperature" : "CPU temp avg"
                            }.removeDuplicates()) { label in
                                Text(label).font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            Text(kind.displayName).font(.caption).foregroundStyle(.secondary)
                        }
                        LivePanelValue(DetailPanelModel.reading(for: kind, store: metricStore, settings: settingsStore)) { value in
                            Text(value).font(.callout.weight(.semibold).monospacedDigit())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            if sensorsExpanded {
                Divider()
                Text("Last 15 minutes").font(.caption).foregroundStyle(.secondary)
                ForEach(SensorDiagnostics.diagnosedKinds, id: \.self) { kind in
                    LivePanelValue(DetailPanelModel.sensorRow(for: kind, store: metricStore, settings: settingsStore)) { row, lastAvailableAt in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(row.kind.displayName) · \(row.status)").font(.callout.weight(.medium))
                            if let summary = row.valueSummary { Text(summary).monospacedDigit() }
                            if let source = row.sourceSummary { Text(source).monospacedDigit() }
                            if let lastAvailableAt {
                                SensorReadAge(lastAvailableAt: lastAvailableAt, metricStore: metricStore)
                            } else {
                                Text(row.hint).foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.16)) }
    }
}

private struct LivePanelValue<Value, Content: View>: View {
    @StateObject private var observation: PanelObservation<Value>
    private let content: (Value) -> Content

    init(_ updates: @autoclosure @escaping () -> some Publisher<Value, Never>, @ViewBuilder content: @escaping (Value) -> Content) {
        _observation = StateObject(wrappedValue: PanelObservation(updates()))
        self.content = content
    }

    var body: some View {
        if let value = observation.value { content(value) }
    }
}

@MainActor
private final class PanelObservation<Value>: ObservableObject {
    @Published private(set) var value: Value?

    init(_ updates: some Publisher<Value, Never>) {
        updates.map(Optional.some).assign(to: &$value)
    }
}

private struct SensorReadAge: View {
    let lastAvailableAt: Date
    @ObservedObject var metricStore: MetricStore

    var body: some View {
        Text(SensorDiagnostics.lastSuccessSummary(lastAvailableAt: lastAvailableAt, now: metricStore.snapshot.sampledAt))
            .foregroundStyle(.secondary)
    }
}

private struct MetricGraph: View {
    private struct Point {
        let age: Double
        let available: Bool
        let primary: Double?
        let upload: Double?
    }

    let kind: MetricKind
    let range: HistoryRange
    @ObservedObject var metricStore: MetricStore

    var body: some View {
        let now = metricStore.snapshot.sampledAt
        let isNetwork = kind == .network
        let tint = kind.tint
        let samples = metricStore.history.samples(for: kind, windowSeconds: range.seconds, now: now).map { sample in
            Point(age: now.timeIntervalSince(sample.sampledAt) / range.seconds, available: sample.state == .available,
                  primary: isNetwork ? sample.components["download"] : sample.value,
                  upload: isNetwork ? sample.components["upload"] : nil)
        }
        return Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)
            let baseline = isNetwork ? rect.midY : rect.maxY
            var grid = Path()
            for y in [rect.minY, rect.midY, rect.maxY] {
                grid.move(to: CGPoint(x: rect.minX, y: y))
                grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            context.stroke(grid, with: .color(.secondary.opacity(0.24)), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))

            func series(color: Color, scale: CGFloat, value: (Point) -> Double?) {
                var line = Path()
                var first: CGPoint?
                var last: CGPoint?
                func finish() {
                    guard let start = first, let end = last else { return }
                    var area = line
                    area.addLine(to: CGPoint(x: end.x, y: baseline))
                    area.addLine(to: CGPoint(x: start.x, y: baseline))
                    area.closeSubpath()
                    context.fill(area, with: .color(color.opacity(0.13)))
                    context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    context.fill(Path(ellipseIn: CGRect(x: end.x - 2, y: end.y - 2, width: 4, height: 4)), with: .color(color))
                    line = Path()
                    first = nil
                    last = nil
                }
                for sample in samples {
                    guard sample.available, let reading = value(sample) else {
                        finish()
                        continue
                    }
                    let point = CGPoint(x: rect.maxX - rect.width * sample.age, y: baseline + CGFloat(reading) * scale)
                    if first == nil {
                        first = point
                        line.move(to: point)
                    } else {
                        line.addLine(to: point)
                    }
                    last = point
                }
                finish()
            }

            if isNetwork {
                let peak = samples.reduce(1.0) { max($0, $1.primary ?? 0, $1.upload ?? 0) }
                let scale = rect.height / (2 * peak)
                series(color: .blue, scale: scale, value: \.primary)
                series(color: .orange, scale: -scale, value: \.upload)
            } else {
                series(color: tint, scale: -rect.height / 100, value: \.primary)
            }
        }
        .overlay {
            if !samples.contains(where: \.available) {
                Text("Waiting for samples").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private extension MetricKind {
    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .network: return "network"
        case .disk: return "internaldrive"
        case .temperature: return "thermometer.medium"
        case .fan: return "fan"
        case .power: return "bolt"
        }
    }

    var tint: Color {
        switch self {
        case .cpu, .network: return .blue
        case .memory: return .purple
        case .disk, .fan: return .teal
        case .temperature, .power: return .orange
        }
    }
}
