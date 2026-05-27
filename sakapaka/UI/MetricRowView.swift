import SwiftUI

struct MetricRowView: View {
    let title: String
    let value: String
    let state: SensorAccessState

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
                .foregroundStyle(state == .available ? .primary : .secondary)

            Text(compactStateText)
                .font(.system(size: 12))
                .lineLimit(1)
                .foregroundStyle(accessColor)
        }
        .frame(minHeight: 20)
        .padding(.vertical, 4)
    }

    private var accessColor: Color {
        switch state {
        case .available:
            return .green
        case .notAuthorized:
            return .orange
        case .unsupportedHardware, .temporarilyUnavailable, .unknownFailure:
            return .secondary
        }
    }

    private var compactStateText: String {
        switch state {
        case .available:
            return "OK"
        case .notAuthorized:
            return "Needs access"
        case .unsupportedHardware:
            return "Unsupported"
        case .temporarilyUnavailable:
            return "Waiting"
        case .unknownFailure:
            return "Unavailable"
        }
    }
}
