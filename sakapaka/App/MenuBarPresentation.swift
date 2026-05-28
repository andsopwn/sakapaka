import AppKit

struct NetworkGraphSample: Equatable, Sendable {
    let download: Double
    let upload: Double
    let sampledAt: Date

    init(download: Double, upload: Double, sampledAt: Date = Date()) {
        self.download = download
        self.upload = upload
        self.sampledAt = sampledAt
    }
}

struct NetworkGraphPoints {
    let upload: [CGPoint]
    let download: [CGPoint]
    let uploadFill: [CGPoint]
    let downloadFill: [CGPoint]
    let baselineY: CGFloat
    let uploadLabel: String
    let downloadLabel: String
}

@MainActor
enum MenuBarPresentation {
    static let networkHistoryWindowSeconds: TimeInterval = 60

    static func attributedStatusTitle(text: String, networkHistory: [NetworkGraphSample]) -> NSAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: statusFont,
            .foregroundColor: NSColor.labelColor
        ]
        let title = NSMutableAttributedString()
        let graphImage = networkGraphImage(for: networkHistory)
        let displayText = graphImage == nil ? text : textRemovingNetworkSegment(from: text)

        if !displayText.isEmpty {
            title.append(NSAttributedString(string: displayText, attributes: attributes))
        }

        if let image = graphImage {
            if title.length > 0 {
                title.append(NSAttributedString(string: " ", attributes: attributes))
            }

            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = CGRect(x: 0, y: -4, width: image.size.width, height: image.size.height)
            title.append(NSAttributedString(attachment: attachment))
        }

        return title
    }

    static func networkSample(from snapshot: MetricSnapshot) -> NetworkGraphSample? {
        guard let metric = snapshot.values[.network],
              metric.state == .available,
              let download = metric.components["download"],
              let upload = metric.components["upload"] else {
            return nil
        }
        return NetworkGraphSample(download: download, upload: upload, sampledAt: metric.updatedAt)
    }

    static func networkHistory(from history: MetricHistory, now: Date = Date()) -> [NetworkGraphSample] {
        history.samples(for: .network, windowSeconds: networkHistoryWindowSeconds, now: now)
            .compactMap { point in
                guard point.state == .available,
                      let download = point.components["download"],
                      let upload = point.components["upload"] else {
                    return nil
                }
                return NetworkGraphSample(download: download, upload: upload, sampledAt: point.sampledAt)
            }
    }

    static func trimmedNetworkHistory(_ history: [NetworkGraphSample], now: Date = Date()) -> [NetworkGraphSample] {
        let earliestSampleDate = now.addingTimeInterval(-networkHistoryWindowSeconds)
        return history.filter { $0.sampledAt >= earliestSampleDate }
    }

    static func networkGraphPoints(for history: [NetworkGraphSample], size: NSSize, now: Date = Date()) -> NetworkGraphPoints? {
        let samples = trimmedNetworkHistory(history, now: now)
        guard samples.count >= 2 else {
            return nil
        }

        let maxValue = max(samples.reduce(0) { max($0, $1.download, $1.upload) }, 1)
        let baselineY = size.height / 2
        let verticalRange = max(0, baselineY - 1)
        let xStep = size.width / CGFloat(samples.count - 1)

        let uploadPoints = samples.enumerated().map { index, sample in
            CGPoint(
                x: CGFloat(index) * xStep,
                y: baselineY + normalized(sample.upload, maxValue: maxValue) * verticalRange
            )
        }
        let downloadPoints = samples.enumerated().map { index, sample in
            CGPoint(
                x: CGFloat(index) * xStep,
                y: baselineY - normalized(sample.download, maxValue: maxValue) * verticalRange
            )
        }
        let latestSample = samples[samples.count - 1]

        return NetworkGraphPoints(
            upload: uploadPoints,
            download: downloadPoints,
            uploadFill: fillPolygon(for: uploadPoints, baselineY: baselineY),
            downloadFill: fillPolygon(for: downloadPoints, baselineY: baselineY),
            baselineY: baselineY,
            uploadLabel: graphRateLabel(latestSample.upload),
            downloadLabel: graphRateLabel(latestSample.download)
        )
    }

    private static var statusFont: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
    }

    private static func networkGraphImage(for history: [NetworkGraphSample]) -> NSImage? {
        let size = NSSize(width: 84, height: 18)
        guard let points = networkGraphPoints(for: history, size: size) else {
            return nil
        }

        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        NSColor.clear.setFill()
        NSRect(origin: .zero, size: size).fill()

        drawFill(points: points.uploadFill, color: NSColor.systemRed.withAlphaComponent(0.28))
        drawFill(points: points.downloadFill, color: NSColor.systemBlue.withAlphaComponent(0.28))
        drawBaseline(y: points.baselineY, width: size.width)
        drawLine(points: points.upload, color: NSColor.systemRed)
        drawLine(points: points.download, color: NSColor.systemBlue)
        drawLabels(upload: points.uploadLabel, download: points.downloadLabel, size: size)
        return image
    }

    private static func normalized(_ value: Double, maxValue: Double) -> CGFloat {
        CGFloat(min(max(value / maxValue, 0), 1))
    }

    private static func textRemovingNetworkSegment(from text: String) -> String {
        text.components(separatedBy: "  ")
            .filter { segment in
                let trimmedSegment = segment.trimmingCharacters(in: .whitespaces)
                return trimmedSegment != "NET" && !trimmedSegment.hasPrefix("NET ")
            }
            .joined(separator: "  ")
    }

    private static func fillPolygon(for points: [CGPoint], baselineY: CGFloat) -> [CGPoint] {
        guard let firstPoint = points.first, let lastPoint = points.last else {
            return []
        }

        return [CGPoint(x: firstPoint.x, y: baselineY)] + points + [CGPoint(x: lastPoint.x, y: baselineY)]
    }

    private static func graphRateLabel(_ bytesPerSecond: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = max(bytesPerSecond, 0)
        var unitIndex = 0

        while value >= 1_024, unitIndex < units.count - 1 {
            value /= 1_024
            unitIndex += 1
        }

        let formattedValue: String
        if unitIndex == 0 || value >= 100 {
            formattedValue = "\(Int(value.rounded()))"
        } else if value >= 10, value.rounded() == value {
            formattedValue = "\(Int(value))"
        } else {
            formattedValue = String(format: "%.1f", value)
        }

        return "\(formattedValue) \(units[unitIndex])/s"
    }

    private static func drawFill(points: [CGPoint], color: NSColor) {
        guard points.count >= 3 else {
            return
        }

        let path = NSBezierPath()
        for (index, point) in points.enumerated() {
            if index == 0 {
                path.move(to: point)
            } else {
                path.line(to: point)
            }
        }
        path.close()

        color.setFill()
        path.fill()
    }

    private static func drawBaseline(y: CGFloat, width: CGFloat) {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 0, y: y))
        path.line(to: CGPoint(x: width, y: y))
        path.lineWidth = 0.6
        NSColor.tertiaryLabelColor.setStroke()
        path.stroke()
    }

    private static func drawLine(points: [CGPoint], color: NSColor) {
        guard points.count >= 2 else {
            return
        }

        let path = NSBezierPath()
        for (index, point) in points.enumerated() {
            if index == 0 {
                path.move(to: point)
            } else {
                path.line(to: point)
            }
        }

        path.lineWidth = 1.2
        color.setStroke()
        path.stroke()
    }

    private static func drawLabels(upload: String, download: String, size: NSSize) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 5.5, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92)
        ]

        NSAttributedString(string: upload, attributes: attributes)
            .draw(at: CGPoint(x: 1, y: size.height - 7))
        NSAttributedString(string: download, attributes: attributes)
            .draw(at: CGPoint(x: 1, y: 1))
    }
}
