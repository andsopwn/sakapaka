import AppKit
import SwiftUI
import XCTest
@testable import sakapaka

final class CharacterPetViewTests: XCTestCase {
    @MainActor
    func testAnimatedImageDoesNotExposeSourcePixelSizeAsIntrinsicSize() throws {
        let assetURL = try XCTUnwrap(
            Bundle.main.resourceURL?
                .appendingPathComponent("Resources/Characters/gunter/assets/walk.gif")
        )
        let asset = CharacterPetAsset(state: "walk", type: .gif, url: assetURL)
        let view = CharacterPetView(
            asset: asset,
            onClick: {},
            onDrag: { _ in }
        )
        .frame(width: 96, height: 104)
        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = CGRect(x: 0, y: 0, width: 96, height: 104)

        hostingView.layoutSubtreeIfNeeded()

        let imageView = try XCTUnwrap(hostingView.firstSubview(of: NSImageView.self))
        XCTAssertEqual(imageView.intrinsicContentSize.width, NSView.noIntrinsicMetric)
        XCTAssertEqual(imageView.intrinsicContentSize.height, NSView.noIntrinsicMetric)
    }
}

private extension NSView {
    func firstSubview<T: NSView>(of type: T.Type) -> T? {
        if let matched = self as? T {
            return matched
        }

        for subview in subviews {
            if let matched = subview.firstSubview(of: type) {
                return matched
            }
        }

        return nil
    }
}
