import SwiftUI

struct TopProcessesView: View {
    let kind: MetricKind
    @State private var rows: [TopProcess]?
    @ScaledMetric(relativeTo: .callout) private var threeRowHeight: CGFloat = 82

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Top processes").font(.headline)
                Spacer()
                Text(kind == .cpu ? "100% = 1 core" : "Resident memory")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .help("Ranks processes readable by your account.")
            if let rows {
                if rows.isEmpty {
                    Text("No readable processes").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    HStack(spacing: 6) {
                        Text(verbatim: row.name).lineLimit(1)
                        Text(verbatim: "\(row.id.pid)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .fixedSize().accessibilityLabel("PID \(row.id.pid)")
                        Spacer(minLength: 4)
                        Text(kind == .cpu ? MetricFormatter.percent(row.value) : MetricFormatter.bytes(row.value))
                            .monospacedDigit().fixedSize()
                    }
                    .font(.callout)
                    .accessibilityElement(children: .combine)
                }
            } else {
                Text("Measuring processes…").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: threeRowHeight, alignment: .topLeading)
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.16)) }
        .task(id: kind, priority: .utility) {
            guard !Task.isCancelled else { return }
            rows = nil
            let sampler = ProcessSampler()
            while !Task.isCancelled {
                let result = await sampler.sample(for: kind)
                guard !Task.isCancelled else { return }
                rows = result
                do {
                    try await Task.sleep(for: .seconds(result == nil ? 1 : 3), tolerance: .milliseconds(150))
                } catch { return }
            }
        }
    }
}
