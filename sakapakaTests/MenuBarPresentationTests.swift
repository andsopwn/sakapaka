import AppKit
import XCTest
@testable import sakapaka

final class MenuBarPresentationTests: XCTestCase {
    @MainActor
    func testAttributedStatusTitleUsesSmallerFont() throws {
        let title = MenuBarPresentation.attributedStatusTitle(text: "CPU 42%", networkHistory: [])
        let font = try XCTUnwrap(title.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)

        XCTAssertLessThan(font.pointSize, NSFont.systemFontSize)
        XCTAssertEqual(font.pointSize, 10.5, accuracy: 0.1)
    }

    @MainActor
    func testAttributedStatusTitleAddsGraphAttachmentForNetworkHistory() {
        let title = MenuBarPresentation.attributedStatusTitle(
            text: "NET 3.0 KB/s",
            networkHistory: [
                NetworkGraphSample(download: 1_024, upload: 256),
                NetworkGraphSample(download: 2_048, upload: 512),
                NetworkGraphSample(download: 512, upload: 1_024)
            ]
        )

        XCTAssertTrue(titleContainsAttachment(title))
    }

    @MainActor
    func testAttributedStatusTitleUsesLargerGraphAttachmentForNetworkHistory() throws {
        let title = MenuBarPresentation.attributedStatusTitle(
            text: "NET 5.3 MB/s",
            networkHistory: [
                NetworkGraphSample(download: 1_024, upload: 256),
                NetworkGraphSample(download: 2_048, upload: 512),
                NetworkGraphSample(download: 512, upload: 1_024)
            ]
        )

        let attachment = try XCTUnwrap(firstAttachment(in: title))
        let image = try XCTUnwrap(attachment.image)

        XCTAssertGreaterThanOrEqual(image.size.width, 72)
        XCTAssertGreaterThanOrEqual(image.size.height, 18)
    }

    @MainActor
    func testAttributedStatusTitleMovesGraphToFarRightAndRemovesNetworkText() {
        let title = MenuBarPresentation.attributedStatusTitle(
            text: "CPU 42%  NET 3.0 KB/s  RAM 72%",
            networkHistory: [
                NetworkGraphSample(download: 1_024, upload: 256),
                NetworkGraphSample(download: 2_048, upload: 512),
                NetworkGraphSample(download: 512, upload: 1_024)
            ]
        )

        XCTAssertEqual(title.string, "CPU 42%  RAM 72% \u{fffc}")
        XCTAssertFalse(title.string.contains("NET"))
        XCTAssertFalse(title.string.contains("3.0 KB/s"))
    }

    @MainActor
    func testAttributedStatusTitleUsesOnlyGraphWhenNetworkIsOnlyVisibleMetric() {
        let title = MenuBarPresentation.attributedStatusTitle(
            text: "NET 3.0 KB/s",
            networkHistory: [
                NetworkGraphSample(download: 1_024, upload: 256),
                NetworkGraphSample(download: 2_048, upload: 512),
                NetworkGraphSample(download: 512, upload: 1_024)
            ]
        )

        XCTAssertEqual(title.string, "\u{fffc}")
        XCTAssertTrue(titleContainsAttachment(title))
    }

    @MainActor
    func testAttributedStatusTitleOmitsGraphAttachmentWithoutNetworkHistory() {
        let title = MenuBarPresentation.attributedStatusTitle(text: "NET --/s", networkHistory: [])

        XCTAssertFalse(titleContainsAttachment(title))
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

        let sample = try XCTUnwrap(MenuBarPresentation.networkSample(from: snapshot))

        XCTAssertEqual(sample.sampledAt, metricTime)
    }

    @MainActor
    func testNetworkGraphPointsPlaceUploadAboveMidlineAndDownloadBelow() throws {
        let points = try XCTUnwrap(MenuBarPresentation.networkGraphPoints(
            for: [
                NetworkGraphSample(download: 0, upload: 0, sampledAt: Date(timeIntervalSince1970: 0)),
                NetworkGraphSample(download: 100, upload: 100, sampledAt: Date(timeIntervalSince1970: 60))
            ],
            size: NSSize(width: 36, height: 12),
            now: Date(timeIntervalSince1970: 60)
        ))

        XCTAssertEqual(points.baselineY, 6, accuracy: 0.01)
        XCTAssertGreaterThan(points.upload.last?.y ?? 0, points.baselineY)
        XCTAssertLessThan(points.download.last?.y ?? 12, points.baselineY)
    }

    @MainActor
    func testNetworkGraphPointsBuildFillPolygonsFromMidline() throws {
        let points = try XCTUnwrap(MenuBarPresentation.networkGraphPoints(
            for: [
                NetworkGraphSample(download: 0, upload: 0, sampledAt: Date(timeIntervalSince1970: 0)),
                NetworkGraphSample(download: 100, upload: 50, sampledAt: Date(timeIntervalSince1970: 60))
            ],
            size: NSSize(width: 72, height: 18),
            now: Date(timeIntervalSince1970: 60)
        ))

        XCTAssertEqual(points.uploadFill.first?.y, points.baselineY)
        XCTAssertEqual(points.uploadFill.last?.y, points.baselineY)
        XCTAssertEqual(points.downloadFill.first?.y, points.baselineY)
        XCTAssertEqual(points.downloadFill.last?.y, points.baselineY)
        XCTAssertGreaterThan(points.uploadFill.dropFirst().dropLast().last?.y ?? 0, points.baselineY)
        XCTAssertLessThan(points.downloadFill.dropFirst().dropLast().last?.y ?? 18, points.baselineY)
    }

    @MainActor
    func testNetworkGraphPointsUseLatestRatesForCompactLabels() throws {
        let points = try XCTUnwrap(MenuBarPresentation.networkGraphPoints(
            for: [
                NetworkGraphSample(download: 1_024, upload: 512, sampledAt: Date(timeIntervalSince1970: 0)),
                NetworkGraphSample(download: 5.1 * 1_024 * 1_024, upload: 201 * 1_024, sampledAt: Date(timeIntervalSince1970: 60))
            ],
            size: NSSize(width: 72, height: 18),
            now: Date(timeIntervalSince1970: 60)
        ))

        XCTAssertEqual(points.uploadLabel, "201 KB/s")
        XCTAssertEqual(points.downloadLabel, "5.1 MB/s")
    }

    private func titleContainsAttachment(_ title: NSAttributedString) -> Bool {
        firstAttachment(in: title) != nil
    }

    private func firstAttachment(in title: NSAttributedString) -> NSTextAttachment? {
        var foundAttachment = false
        var attachment: NSTextAttachment?
        title.enumerateAttribute(.attachment, in: NSRange(location: 0, length: title.length)) { value, _, stop in
            if let value = value as? NSTextAttachment {
                foundAttachment = true
                attachment = value
                stop.pointee = true
            }
        }
        return foundAttachment ? attachment : nil
    }
}
