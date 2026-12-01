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
final class MenuBarPresentation {
    nonisolated static let networkHistoryWindowSeconds: TimeInterval = 60
    private static let statusFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
    private static let percentageWidth = ("100%" as NSString).size(withAttributes: [.font: statusFont]).width
    private static let percentageField = /[ ](?<reading>[0-9]+%|--%)/
    private static let graphSize = NSSize(width: 84, height: 18)
    private let graphAttachment = NSTextAttachment()
    private var previous: MenuBarContent?
    private var previousAccessibilityValue: String?

    init() {
        graphAttachment.bounds = CGRect(origin: CGPoint(x: 0, y: -4), size: Self.graphSize)
    }

    func update(_ button: NSStatusBarButton, with content: MenuBarContent) {
        let showsGraph = content.graph != nil
        let graphVisibilityChanged = showsGraph != (previous?.graph != nil)
        if content.graph != previous?.graph {
            // The title retains this fixed-size attachment, so a new image only needs a redraw.
            graphAttachment.image = content.graph.map { Self.networkGraphImage(for: $0.history, now: $0.windowEnd) }
            button.needsDisplay = true
        }
        if content.title != previous?.title || graphVisibilityChanged {
            button.attributedTitle = Self.attributedStatusTitle(text: content.title, graph: showsGraph ? graphAttachment : nil)
        }
        let value = content.accessibilityValue
        if value != previousAccessibilityValue {
            button.toolTip = "sakapaka\n\(value)"
            button.setAccessibilityValue(value)
            previousAccessibilityValue = value
        }
        previous = content
    }

    private static func attributedStatusTitle(text: String, graph: NSTextAttachment?) -> NSAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: statusFont,
            .foregroundColor: NSColor.labelColor
        ]
        let title = NSMutableAttributedString(string: text, attributes: attributes)
        // Put the spare width before the reading so the percent sign and the next field stay anchored.
        for match in text.matches(of: percentageField) {
            let reading = String(match.reading) as NSString
            let padding = percentageWidth - reading.size(withAttributes: attributes).width
            if padding > 0 {
                let gap = NSRange(location: NSRange(match.range, in: text).location, length: 1)
                title.addAttribute(.kern, value: padding, range: gap)
            }
        }

        if let graph {
            if title.length > 0 {
                title.append(NSAttributedString(string: " ", attributes: attributes))
            }

            title.append(NSAttributedString(attachment: graph))
        }

        return title
    }

    nonisolated static func networkHistory(from history: MetricHistory, now: Date = Date()) -> [NetworkGraphSample] {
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

    static func networkGraphPoints(for history: [NetworkGraphSample], size: NSSize, now: Date = Date()) -> NetworkGraphPoints {
        let samples = trimmedNetworkHistory(history, now: now)
        let maxValue = max(samples.reduce(0) { max($0, $1.download, $1.upload) }, 1)
        let baselineY = size.height / 2
        let verticalRange = max(0, baselineY - 1)
        func x(_ sample: NetworkGraphSample) -> CGFloat {
            let age = now.timeIntervalSince(sample.sampledAt) / networkHistoryWindowSeconds
            return size.width * (1 - min(max(age, 0), 1))
        }

        let uploadPoints = samples.map { sample in
            CGPoint(
                x: x(sample),
                y: baselineY + normalized(sample.upload, maxValue: maxValue) * verticalRange
            )
        }
        let downloadPoints = samples.map { sample in
            CGPoint(
                x: x(sample),
                y: baselineY - normalized(sample.download, maxValue: maxValue) * verticalRange
            )
        }
        let latestSample = samples.last

        return NetworkGraphPoints(
            upload: uploadPoints,
            download: downloadPoints,
            uploadFill: fillPolygon(for: uploadPoints, baselineY: baselineY),
            downloadFill: fillPolygon(for: downloadPoints, baselineY: baselineY),
            baselineY: baselineY,
            uploadLabel: graphRateLabel(latestSample?.upload),
            downloadLabel: graphRateLabel(latestSample?.download)
        )
    }

    private static func networkGraphImage(for history: [NetworkGraphSample], now: Date) -> NSImage {
        let size = graphSize
        let points = networkGraphPoints(for: history, size: size, now: now)

        return NSImage(size: size, flipped: false) { _ in
            drawFill(points: points.uploadFill, color: NSColor.systemOrange.withAlphaComponent(0.28))
            drawFill(points: points.downloadFill, color: NSColor.systemBlue.withAlphaComponent(0.28))
            drawBaseline(y: points.baselineY, width: size.width)
            drawLine(points: points.upload, color: NSColor.systemOrange)
            drawLine(points: points.download, color: NSColor.systemBlue)
            drawLabels(upload: points.uploadLabel, download: points.downloadLabel, size: size)
            return true
        }
    }

    private static func normalized(_ value: Double, maxValue: Double) -> CGFloat {
        CGFloat(min(max(value / maxValue, 0), 1))
    }

    private static func fillPolygon(for points: [CGPoint], baselineY: CGFloat) -> [CGPoint] {
        guard let firstPoint = points.first, let lastPoint = points.last else {
            return []
        }

        return [CGPoint(x: firstPoint.x, y: baselineY)] + points + [CGPoint(x: lastPoint.x, y: baselineY)]
    }

    private static func graphRateLabel(_ bytesPerSecond: Double?) -> String {
        guard let bytesPerSecond else { return "--/s" }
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
            .font: NSFont.monospacedDigitSystemFont(ofSize: 7, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]

        NSAttributedString(string: "↑ " + upload, attributes: attributes)
            .draw(at: CGPoint(x: 1, y: size.height / 2))
        NSAttributedString(string: "↓ " + download, attributes: attributes)
            .draw(at: CGPoint(x: 1, y: 0))
    }
}
