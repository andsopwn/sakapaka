import AppKit
import SwiftUI

struct DetailPanelView: View {
    @ObservedObject var metricStore: MetricStore
    @ObservedObject var settingsStore: AppSettingsStore
    let toggleFloatingPet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            Divider()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(detailModel.sections) { section in
                        DetailPanelSectionView(
                            section: section,
                            history: metricStore.history,
                            now: detailNow
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(12)
        .frame(width: 370, height: 620)
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("sakapaka")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)

                Text(SensorDiagnostics.summary(for: metricStore.snapshot))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer(minLength: 8)

            SettingsLink {
                Image(systemName: "gearshape")
                    .imageScale(.medium)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help("Open settings")

            Button(action: toggleFloatingPet) {
                Image(systemName: "figure.walk")
                    .imageScale(.medium)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(settingsStore.settings.floatingPetEnabled ? "Hide floating pet" : "Show floating pet")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .imageScale(.medium)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help("Quit sakapaka")
        }
    }

    private var detailModel: DetailPanelModel {
        DetailPanelModel(
            snapshot: metricStore.snapshot,
            history: metricStore.history,
            samplingIntervalSeconds: settingsStore.settings.samplingIntervalSeconds,
            now: detailNow
        )
    }

    private var detailNow: Date {
        metricStore.snapshot.sampledAt == MetricSnapshot.empty.sampledAt
            ? Date()
            : metricStore.snapshot.sampledAt
    }
}

private struct DetailPanelSectionView: View {
    let section: DetailPanelSection
    let history: MetricHistory
    let now: Date

    private let compactColumns = [
        GridItem(.flexible(minimum: 132), spacing: 8),
        GridItem(.flexible(minimum: 132), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(section.title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.tint)
                    .lineLimit(1)

                Spacer()

                if section.graph != nil {
                    Text("1m")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            if let graph = section.graph {
                DetailMetricGraphView(graph: graph, history: history, now: now)
                    .frame(height: section.id == "network" ? 74 : 56)
            }

            if usesFullWidthRows {
                VStack(spacing: 4) {
                    ForEach(section.rows) { row in
                        DetailPanelValueRow(row: row, mode: .full)
                    }
                }
            } else {
                LazyVGrid(columns: compactColumns, alignment: .leading, spacing: 5) {
                    ForEach(section.rows) { row in
                        DetailPanelValueRow(row: row, mode: .compact)
                    }
                }
            }
        }
        .padding(9)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
    }

    private var usesFullWidthRows: Bool {
        section.id == "sensors" || section.id == "status"
    }
}

private struct DetailPanelValueRow: View {
    enum Mode {
        case compact
        case full
    }

    let row: DetailPanelRow
    let mode: Mode

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(row.label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                Text(row.value)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(mode == .full ? 2 : 1)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.trailing)

                if let detail = row.detail {
                    Text(detail)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(mode == .full ? 2 : 1)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.trailing)
                }
            }
            .layoutPriority(1)
        }
        .frame(minHeight: row.detail == nil ? 17 : 28)
    }
}

private struct DetailMetricGraphView: View {
    let graph: DetailPanelGraph
    let history: MetricHistory
    let now: Date

    var body: some View {
        switch graph {
        case .single(let kind):
            SingleMetricGraphView(
                samples: samples(for: kind),
                color: color(for: kind)
            )
        case .network:
            NetworkMetricGraphView(samples: networkSamples)
        }
    }

    private func samples(for kind: MetricKind) -> [Double] {
        history.samples(for: kind, windowSeconds: 60, now: now).compactMap { point in
            guard point.state == .available else { return nil }
            return point.value
        }
    }

    private var networkSamples: [NetworkDetailSample] {
        history.samples(for: .network, windowSeconds: 60, now: now).compactMap { point in
            guard point.state == .available,
                  let download = point.components["download"],
                  let upload = point.components["upload"] else {
                return nil
            }
            return NetworkDetailSample(download: download, upload: upload)
        }
    }

    private func color(for kind: MetricKind) -> Color {
        switch kind {
        case .cpu:
            return .cyan
        case .memory:
            return .mint
        case .disk:
            return .green
        case .network:
            return .blue
        case .temperature:
            return .orange
        case .fan:
            return .teal
        case .power:
            return .yellow
        }
    }
}

private struct SingleMetricGraphView: View {
    let samples: [Double]
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            let plotRect = rect.insetBy(dx: 6, dy: 6)
            let maximum = max(100, samples.max() ?? 0)

            ZStack {
                DetailGraphBackground()

                if samples.count >= 2 {
                    Path { path in
                        appendLinePath(
                            to: &path,
                            values: samples,
                            in: plotRect,
                            maximum: maximum
                        )
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))

                    Path { path in
                        appendAreaPath(
                            to: &path,
                            values: samples,
                            in: plotRect,
                            maximum: maximum
                        )
                    }
                    .fill(color.opacity(0.16))
                } else {
                    Text("Collecting")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func appendLinePath(
        to path: inout Path,
        values: [Double],
        in rect: CGRect,
        maximum: Double
    ) {
        for (index, value) in values.enumerated() {
            let point = graphPoint(index: index, value: value, count: values.count, rect: rect, maximum: maximum)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
    }

    private func appendAreaPath(
        to path: inout Path,
        values: [Double],
        in rect: CGRect,
        maximum: Double
    ) {
        guard !values.isEmpty else { return }

        let first = graphPoint(index: 0, value: values[0], count: values.count, rect: rect, maximum: maximum)
        path.move(to: CGPoint(x: first.x, y: rect.maxY))
        path.addLine(to: first)

        for index in values.indices.dropFirst() {
            path.addLine(
                to: graphPoint(
                    index: index,
                    value: values[index],
                    count: values.count,
                    rect: rect,
                    maximum: maximum
                )
            )
        }

        let last = graphPoint(
            index: values.count - 1,
            value: values[values.count - 1],
            count: values.count,
            rect: rect,
            maximum: maximum
        )
        path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
        path.closeSubpath()
    }

    private func graphPoint(
        index: Int,
        value: Double,
        count: Int,
        rect: CGRect,
        maximum: Double
    ) -> CGPoint {
        let xRatio = count <= 1 ? 0 : CGFloat(index) / CGFloat(count - 1)
        let yRatio = CGFloat(min(max(value / maximum, 0), 1))
        return CGPoint(
            x: rect.minX + rect.width * xRatio,
            y: rect.maxY - rect.height * yRatio
        )
    }
}

private struct NetworkMetricGraphView: View {
    let samples: [NetworkDetailSample]

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            let plotRect = rect.insetBy(dx: 6, dy: 7)
            let baseline = plotRect.midY
            let maximum = max(
                1,
                samples.map(\.download).max() ?? 0,
                samples.map(\.upload).max() ?? 0
            )

            ZStack {
                DetailGraphBackground()

                Path { path in
                    path.move(to: CGPoint(x: plotRect.minX, y: baseline))
                    path.addLine(to: CGPoint(x: plotRect.maxX, y: baseline))
                }
                .stroke(Color.primary.opacity(0.22), lineWidth: 1)

                if samples.count >= 2 {
                    networkAreaPath(
                        values: samples.map(\.upload),
                        rect: plotRect,
                        maximum: maximum,
                        baseline: baseline,
                        direction: .up
                    )
                    .fill(Color.red.opacity(0.18))

                    networkAreaPath(
                        values: samples.map(\.download),
                        rect: plotRect,
                        maximum: maximum,
                        baseline: baseline,
                        direction: .down
                    )
                    .fill(Color.blue.opacity(0.18))

                    networkLinePath(
                        values: samples.map(\.upload),
                        rect: plotRect,
                        maximum: maximum,
                        baseline: baseline,
                        direction: .up
                    )
                    .stroke(Color.red, style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))

                    networkLinePath(
                        values: samples.map(\.download),
                        rect: plotRect,
                        maximum: maximum,
                        baseline: baseline,
                        direction: .down
                    )
                    .stroke(Color.blue, style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
                } else {
                    Text("Collecting")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private enum Direction {
        case up
        case down
    }

    private func networkLinePath(
        values: [Double],
        rect: CGRect,
        maximum: Double,
        baseline: CGFloat,
        direction: Direction
    ) -> Path {
        Path { path in
            for (index, value) in values.enumerated() {
                let point = networkPoint(
                    index: index,
                    value: value,
                    count: values.count,
                    rect: rect,
                    maximum: maximum,
                    baseline: baseline,
                    direction: direction
                )
                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
        }
    }

    private func networkAreaPath(
        values: [Double],
        rect: CGRect,
        maximum: Double,
        baseline: CGFloat,
        direction: Direction
    ) -> Path {
        Path { path in
            guard !values.isEmpty else { return }

            let first = networkPoint(
                index: 0,
                value: values[0],
                count: values.count,
                rect: rect,
                maximum: maximum,
                baseline: baseline,
                direction: direction
            )
            path.move(to: CGPoint(x: first.x, y: baseline))
            path.addLine(to: first)

            for index in values.indices.dropFirst() {
                path.addLine(
                    to: networkPoint(
                        index: index,
                        value: values[index],
                        count: values.count,
                        rect: rect,
                        maximum: maximum,
                        baseline: baseline,
                        direction: direction
                    )
                )
            }

            let last = networkPoint(
                index: values.count - 1,
                value: values[values.count - 1],
                count: values.count,
                rect: rect,
                maximum: maximum,
                baseline: baseline,
                direction: direction
            )
            path.addLine(to: CGPoint(x: last.x, y: baseline))
            path.closeSubpath()
        }
    }

    private func networkPoint(
        index: Int,
        value: Double,
        count: Int,
        rect: CGRect,
        maximum: Double,
        baseline: CGFloat,
        direction: Direction
    ) -> CGPoint {
        let xRatio = count <= 1 ? 0 : CGFloat(index) / CGFloat(count - 1)
        let yRatio = CGFloat(min(max(value / maximum, 0), 1))
        let halfHeight = rect.height / 2
        let yOffset = halfHeight * yRatio
        let y = direction == .up ? baseline - yOffset : baseline + yOffset

        return CGPoint(
            x: rect.minX + rect.width * xRatio,
            y: y
        )
    }
}

private struct DetailGraphBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(nsColor: .textBackgroundColor).opacity(0.45))
            .overlay {
                VStack(spacing: 0) {
                    Divider().opacity(0.35)
                    Spacer()
                    Divider().opacity(0.25)
                    Spacer()
                    Divider().opacity(0.35)
                }
                .padding(.vertical, 6)
            }
    }
}

private struct NetworkDetailSample: Equatable {
    let download: Double
    let upload: Double
}
