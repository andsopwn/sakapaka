import AppKit
import XCTest
@testable import sakapaka

final class MenuBarPresentationTests: XCTestCase {
    @MainActor
    func testPercentageChangesKeepMenuWidthAndFollowingFieldsFixed() throws {
        let button = NSStatusBarButton()
        let presentation = MenuBarPresentation()
        let now = Date()
        func apply(_ percent: Double?) -> NSAttributedString {
            var snapshot = networkSnapshot(download: 200, upload: 70, sampledAt: now)
            for kind in [MetricKind.cpu, .memory, .disk] {
                if let percent {
                    snapshot.values[kind] = MetricValue(kind: kind, value: percent, unit: "%", state: .available, updatedAt: now)
                }
            }
            presentation.update(button, with: content([.cpu, .memory, .disk, .network], snapshot: snapshot))
            return button.attributedTitle
        }

        let reference = apply(100)
        let width = button.intrinsicContentSize.width
        for percent: Double? in [nil, 0, 9, 10, 99, 100] {
            let current = apply(percent)
            let reading = percent.map(MetricFormatter.percent) ?? "--%"
            XCTAssertEqual(button.intrinsicContentSize.width, width, accuracy: 0.01, reading)
            for marker in ["%", "RAM", "DSK", "\u{fffc}"] {
                func offset(in title: NSAttributedString) throws -> CGFloat {
                    let range = try XCTUnwrap(title.string.range(of: marker))
                    let index = NSRange(range, in: title.string).location
                    return CTLineGetOffsetForStringIndex(CTLineCreateWithAttributedString(title), index, nil)
                }
                XCTAssertEqual(try offset(in: current), try offset(in: reference), accuracy: 0.01, "\(reading) · \(marker)")
            }
        }
    }

    @MainActor
    func testAttributedStatusTitleUsesSmallerFont() throws {
        let button = NSStatusBarButton()
        MenuBarPresentation().update(button, with: content([.cpu], snapshot: .empty))
        let font = try XCTUnwrap(button.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)

        XCTAssertLessThan(font.pointSize, NSFont.systemFontSize)
        XCTAssertEqual(font.pointSize, 10.5, accuracy: 0.1)
    }

    @MainActor
    func testGraphPresetSwitchesPreserveNetworkTextForAccessibility() throws {
        let button = NSStatusBarButton()
        let presentation = MenuBarPresentation()
        let snapshot = networkSnapshot(download: 100, upload: 50, sampledAt: Date())
        presentation.update(button, with: content([.cpu, .network, .memory], snapshot: snapshot))
        XCTAssertEqual(button.attributedTitle.string, "CPU --%  RAM --% \u{fffc}")
        let graph = try XCTUnwrap(graphAttachment(in: button.attributedTitle)?.image)
        XCTAssertEqual(graph.size, NSSize(width: 84, height: 18))
        let mixedValue = "CPU --%  NET 150 B/s  RAM --%\n↓ 100 B/s   ↑ 50 B/s"
        XCTAssertEqual(button.accessibilityValue() as? String, mixedValue)
        XCTAssertEqual(button.toolTip, "sakapaka\n\(mixedValue)")

        presentation.update(button, with: content([.network], snapshot: snapshot))
        XCTAssertEqual(button.attributedTitle.string, "\u{fffc}")
        XCTAssertTrue(graphAttachment(in: button.attributedTitle)?.image === graph)
        XCTAssertEqual(button.accessibilityValue() as? String, "NET 150 B/s\n↓ 100 B/s   ↑ 50 B/s")

        presentation.update(button, with: content([.cpu], snapshot: snapshot))
        XCTAssertEqual(button.attributedTitle.string, "CPU --%")
        XCTAssertNil(graphAttachment(in: button.attributedTitle))
        XCTAssertEqual(button.accessibilityValue() as? String, "CPU --%")
        XCTAssertEqual(button.toolTip, "sakapaka\nCPU --%")

        presentation.update(button, with: content([.cpu, .network], snapshot: .empty))
        XCTAssertEqual(button.attributedTitle.string, "CPU --% \u{fffc}")
        let waitingImage = try XCTUnwrap(graphAttachment(in: button.attributedTitle)?.image)
        XCTAssertEqual(button.accessibilityValue() as? String, "CPU --%  NET --/s")

        let unavailable = MetricSnapshot(values: [.network: .unavailable(.network)], sampledAt: Date())
        presentation.update(button, with: content([.cpu, .network], snapshot: unavailable))
        XCTAssertTrue(graphAttachment(in: button.attributedTitle)?.image === waitingImage)

        presentation.update(button, with: content([], snapshot: .empty))
        XCTAssertEqual(button.attributedTitle.string, "sakapaka")
        XCTAssertNil(graphAttachment(in: button.attributedTitle))
    }

    @MainActor
    func testGraphAndTextUpdateIndependently() throws {
        let button = RecordingStatusBarButton()
        let presentation = MenuBarPresentation()
        let now = Date()
        var history = MetricHistory()
        func apply(_ snapshot: MetricSnapshot) {
            history.record(snapshot: snapshot)
            presentation.update(button, with: content([.cpu, .network], snapshot: snapshot, history: history))
        }

        apply(networkSnapshot(download: 100, upload: 50, sampledAt: now))
        let attachment = try XCTUnwrap(graphAttachment(in: button.attributedTitle))
        let firstImage = try XCTUnwrap(attachment.image)
        let titleWrites = button.titleWrites
        let toolTipWrites = button.toolTipWrites
        let valueWrites = button.valueWrites

        var snapshot = networkSnapshot(download: 100.2, upload: 50.2, sampledAt: now.addingTimeInterval(1))
        apply(snapshot)
        XCTAssertFalse(attachment.image === firstImage)
        XCTAssertEqual(button.titleWrites, titleWrites)
        XCTAssertEqual(button.toolTipWrites, toolTipWrites)
        XCTAssertEqual(button.valueWrites, valueWrites)

        snapshot = networkSnapshot(download: 90, upload: 60, sampledAt: now.addingTimeInterval(2))
        apply(snapshot)
        XCTAssertEqual(button.titleWrites, titleWrites)
        XCTAssertEqual(button.toolTipWrites, toolTipWrites + 1)
        XCTAssertEqual(button.valueWrites, valueWrites + 1)
        XCTAssertEqual(button.accessibilityValue() as? String, "CPU --%  NET 150 B/s\n↓ 90 B/s   ↑ 60 B/s")

        let networkImage = try XCTUnwrap(attachment.image)
        snapshot.values[.cpu] = MetricValue(kind: .cpu, value: 42, unit: "%", state: .available, updatedAt: snapshot.sampledAt)
        apply(snapshot)
        XCTAssertEqual(button.titleWrites, titleWrites + 1)
        XCTAssertEqual(button.attributedTitle.string, "CPU 42% \u{fffc}")
        XCTAssertTrue(graphAttachment(in: button.attributedTitle)?.image === networkImage)

        apply(snapshot)
        XCTAssertTrue(attachment.image === networkImage)
        XCTAssertEqual(button.titleWrites, titleWrites + 1)
        XCTAssertEqual(button.toolTipWrites, toolTipWrites + 2)
        XCTAssertEqual(button.valueWrites, valueWrites + 2)

        // The same sensor samples move left as the snapshot's one-minute window advances.
        snapshot.sampledAt = snapshot.sampledAt.addingTimeInterval(3)
        apply(snapshot)
        XCTAssertFalse(attachment.image === networkImage)
        XCTAssertEqual(button.titleWrites, titleWrites + 1)
        XCTAssertEqual(button.toolTipWrites, toolTipWrites + 2)
        XCTAssertEqual(button.valueWrites, valueWrites + 2)
    }

    @MainActor
    func testNetworkGraphKeepsItsLiveWidthFromLaunchThroughSamplingGaps() throws {
        let now = Date()
        let snapshots = [
            MetricSnapshot.empty,
            networkSnapshot(download: 100, upload: 50, sampledAt: now.addingTimeInterval(-3)),
            networkSnapshot(download: 200, upload: 75, sampledAt: now.addingTimeInterval(-2)),
            MetricSnapshot(values: [.network: .unavailable(.network)], sampledAt: now.addingTimeInterval(-1)),
            networkSnapshot(download: 125, upload: 25, sampledAt: now)
        ]
        let button = NSStatusBarButton()
        let presentation = MenuBarPresentation()
        for preset in [MenuBarPreset.graphOnly, .compact] {
            var settings = AppSettings.default
            settings.menuBarPreset = preset
            var history = MetricHistory()
            var widths: [CGFloat] = []
            for snapshot in snapshots {
                history.record(snapshot: snapshot)
                presentation.update(button, with: MenuBarContent(snapshot: snapshot, settings: settings, history: history))
                let attachment = try XCTUnwrap(graphAttachment(in: button.attributedTitle))
                XCTAssertEqual(attachment.bounds.size, NSSize(width: 84, height: 18))
                XCTAssertEqual(attachment.image?.size, attachment.bounds.size)
                widths.append(button.intrinsicContentSize.width)
            }
            XCTAssertEqual(Set(widths).count, 1, "\(preset): \(widths)")
        }
    }

    @MainActor
    func testTrimmedNetworkHistoryKeepsOnlyMostRecentMinute() {
        let now = Date(timeIntervalSince1970: 100)
        let history = [
            NetworkGraphSample(download: 1, upload: 1, sampledAt: Date(timeIntervalSince1970: 39)),
            NetworkGraphSample(download: 2, upload: 2, sampledAt: Date(timeIntervalSince1970: 40)),
            NetworkGraphSample(download: 3, upload: 3, sampledAt: Date(timeIntervalSince1970: 70)),
            NetworkGraphSample(download: 4, upload: 4, sampledAt: Date(timeIntervalSince1970: 100))
        ]

        let trimmed = MenuBarPresentation.trimmedNetworkHistory(history, now: now)

        XCTAssertEqual(trimmed.map(\.download), [2, 3, 4])
    }

    @MainActor
    func testNetworkSampleUsesMetricTimestamp() throws {
        let metricTime = Date(timeIntervalSince1970: 50)
        let snapshotTime = Date(timeIntervalSince1970: 100)
        let snapshot = MetricSnapshot(values: [
            .network: MetricValue(
                kind: .network,
                value: 3_072,
                unit: "B/s",
                state: .available,
                updatedAt: metricTime,
                components: ["download": 1_024, "upload": 2_048]
            )
        ], sampledAt: snapshotTime)

        let sample = try XCTUnwrap(content([.network], snapshot: snapshot).graph?.history.last)

        XCTAssertEqual(sample.sampledAt, metricTime)
    }

    @MainActor
    func testNetworkHistoryCanBeExtractedFromMetricHistory() {
        var history = MetricHistory(retentionSeconds: 900)
        history.record(snapshot: networkSnapshot(download: 1_024, upload: 512, sampledAt: Date(timeIntervalSince1970: 10)))
        history.record(snapshot: networkSnapshot(download: 2_048, upload: 1_024, sampledAt: Date(timeIntervalSince1970: 20)))

        let samples = MenuBarPresentation.networkHistory(
            from: history,
            now: Date(timeIntervalSince1970: 20)
        )

        XCTAssertEqual(samples.map(\.download), [1_024, 2_048])
        XCTAssertEqual(samples.map(\.upload), [512, 1_024])
        XCTAssertEqual(samples.map(\.sampledAt), [
            Date(timeIntervalSince1970: 10),
            Date(timeIntervalSince1970: 20)
        ])
    }

    @MainActor
    func testNetworkGraphPointsPlaceUploadAboveMidlineAndDownloadBelow() {
        let points = MenuBarPresentation.networkGraphPoints(
            for: [
                NetworkGraphSample(download: 0, upload: 0, sampledAt: Date(timeIntervalSince1970: 0)),
                NetworkGraphSample(download: 100, upload: 100, sampledAt: Date(timeIntervalSince1970: 60))
            ],
            size: NSSize(width: 36, height: 12),
            now: Date(timeIntervalSince1970: 60)
        )

        XCTAssertEqual(points.baselineY, 6, accuracy: 0.01)
        XCTAssertGreaterThan(points.upload.last?.y ?? 0, points.baselineY)
        XCTAssertLessThan(points.download.last?.y ?? 12, points.baselineY)
    }

    @MainActor
    func testNetworkGraphPointsBuildFillPolygonsFromMidline() {
        let points = MenuBarPresentation.networkGraphPoints(
            for: [
                NetworkGraphSample(download: 0, upload: 0, sampledAt: Date(timeIntervalSince1970: 0)),
                NetworkGraphSample(download: 100, upload: 50, sampledAt: Date(timeIntervalSince1970: 60))
            ],
            size: NSSize(width: 72, height: 18),
            now: Date(timeIntervalSince1970: 60)
        )

        XCTAssertEqual(points.uploadFill.first?.y, points.baselineY)
        XCTAssertEqual(points.uploadFill.last?.y, points.baselineY)
        XCTAssertEqual(points.downloadFill.first?.y, points.baselineY)
        XCTAssertEqual(points.downloadFill.last?.y, points.baselineY)
        XCTAssertGreaterThan(points.uploadFill.dropFirst().dropLast().last?.y ?? 0, points.baselineY)
        XCTAssertLessThan(points.downloadFill.dropFirst().dropLast().last?.y ?? 18, points.baselineY)
    }

    @MainActor
    func testNetworkGraphLabelsShowUnknownRatesUntilTheFirstSample() {
        let size = NSSize(width: 84, height: 18)
        let empty = MenuBarPresentation.networkGraphPoints(for: [], size: size)
        XCTAssertTrue(empty.upload.isEmpty)
        XCTAssertTrue(empty.download.isEmpty)
        XCTAssertEqual(empty.uploadLabel, "--/s")
        XCTAssertEqual(empty.downloadLabel, "--/s")

        let first = MenuBarPresentation.networkGraphPoints(for: [NetworkGraphSample(download: 300, upload: 50)], size: size)
        XCTAssertEqual(first.uploadLabel, "50 B/s")
        XCTAssertEqual(first.downloadLabel, "300 B/s")
    }

    @MainActor
    func testNetworkGraphPointsUseLatestRatesForCompactLabels() {
        let points = MenuBarPresentation.networkGraphPoints(
            for: [
                NetworkGraphSample(download: 1_024, upload: 512, sampledAt: Date(timeIntervalSince1970: 0)),
                NetworkGraphSample(download: 5.1 * 1_024 * 1_024, upload: 201 * 1_024, sampledAt: Date(timeIntervalSince1970: 60))
            ],
            size: NSSize(width: 72, height: 18),
            now: Date(timeIntervalSince1970: 60)
        )

        XCTAssertEqual(points.uploadLabel, "201 KB/s")
        XCTAssertEqual(points.downloadLabel, "5.1 MB/s")
    }

    @MainActor
    func testGraphShowsOnlyTheElapsedPartOfTheMinute() {
        let now = Date(timeIntervalSince1970: 60)
        let points = MenuBarPresentation.networkGraphPoints(for: [
            NetworkGraphSample(download: 5, upload: 10, sampledAt: now.addingTimeInterval(-3)),
            NetworkGraphSample(download: 8, upload: 7, sampledAt: now)
        ], size: NSSize(width: 60, height: 18), now: now)
        XCTAssertEqual(points.download.map(\.x), [57, 60])
    }

    @MainActor
    func testNetworkLabelsFollowLightAndDarkAppearance() throws {
        let button = NSStatusBarButton()
        let presentation = MenuBarPresentation()
        let snapshot = networkSnapshot(download: 5.1 * 1_024 * 1_024, upload: 201 * 1_024, sampledAt: Date())
        presentation.update(button, with: content([.network], snapshot: snapshot))
        let image = try XCTUnwrap(graphAttachment(in: button.attributedTitle)?.image)
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            appearance.performAsCurrentDrawingAppearance {
                XCTAssertTrue(imageContainsLabelPixels(image, light: name == .darkAqua), name.rawValue)
            }
        }
    }

    private func content(_ kinds: [MetricKind], snapshot: MetricSnapshot, history: MetricHistory? = nil) -> MenuBarContent {
        var settings = AppSettings.default
        settings.visibleMenuMetrics = kinds
        var recorded = history ?? MetricHistory()
        if history == nil { recorded.record(snapshot: snapshot) }
        return MenuBarContent(snapshot: snapshot, settings: settings, history: recorded)
    }

    private func networkSnapshot(download: Double, upload: Double, sampledAt: Date) -> MetricSnapshot {
        MetricSnapshot(values: [
            .network: MetricValue(
                kind: .network,
                value: download + upload,
                unit: "B/s",
                state: .available,
                updatedAt: sampledAt,
                components: ["download": download, "upload": upload]
            )
        ], sampledAt: sampledAt)
    }

    private func graphAttachment(in title: NSAttributedString) -> NSTextAttachment? {
        guard title.length > 0 else { return nil }
        return title.attribute(.attachment, at: title.length - 1, effectiveRange: nil) as? NSTextAttachment
    }

    private func imageContainsLabelPixels(_ image: NSImage, light: Bool) -> Bool {
        var proposedRect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            return false
        }

        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return false
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        return stride(from: 0, to: pixels.count, by: 4).contains { index in
            let red = Int(pixels[index])
            let green = Int(pixels[index + 1])
            let blue = Int(pixels[index + 2])
            let alpha = Int(pixels[index + 3])
            return alpha > 140
                && (light ? min(red, green, blue) > 160 : max(red, green, blue) < 70)
                && abs(red - green) < 35
                && abs(green - blue) < 35
        }
    }
}

@MainActor
private final class RecordingStatusBarButton: NSStatusBarButton {
    var titleWrites = 0
    var toolTipWrites = 0
    var valueWrites = 0

    override var attributedTitle: NSAttributedString {
        didSet { titleWrites += 1 }
    }

    override var toolTip: String? {
        didSet { toolTipWrites += 1 }
    }

    override func setAccessibilityValue(_ value: Any?) {
        valueWrites += 1
        super.setAccessibilityValue(value)
    }
}
