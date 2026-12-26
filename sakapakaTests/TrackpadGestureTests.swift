import AppKit
import XCTest
@testable import sakapaka

final class TrackpadGestureTests: XCTestCase {
    private var gesture = TrackpadGesture()

    private func scroll(_ phase: NSEvent.Phase = .began, x: CGFloat = 0, y: CGFloat = 10,
                        flags: NSEvent.ModifierFlags = .command, precise: Bool = true, inverted: Bool = false,
                        momentum: NSEvent.Phase = [], time: TimeInterval = 1.04) -> TrackpadGesture.Result {
        gesture.scroll(phase: phase, momentum: momentum, modifiers: flags, precise: precise,
                       x: x, y: y, inverted: inverted, time: time)
    }

    func testTwoFingerPositionSelectsEdgeAndNaturalScrollingDoesNotReverseControls() {
        gesture.touch([0.04, 0.22], time: 1)
        XCTAssertEqual(scroll(), .adjust(.brightness, 2))
        XCTAssertEqual(scroll(.changed, y: -10, inverted: true), .adjust(.brightness, 2))
        XCTAssertEqual(scroll(.changed, y: 10, inverted: true), .adjust(.brightness, -2))
        gesture.touch([0.96, 0.80], time: 1.1)
        XCTAssertEqual(scroll(time: 1.12), .adjust(.volume, 2))
    }

    func testOtherScrollSourcesAndShortcutsPassThrough() {
        for touches: [CGFloat] in [[], [0.92], [0, 0.1, 0.15], [0.37, 0.48], [0.04, 0.95], [0, 0.38], [-1, 0.1]] {
            gesture.touch(touches, time: 1)
            XCTAssertEqual(scroll(), .pass)
        }
        gesture.touch([0.83, 0.95], time: 1)
        XCTAssertEqual(scroll(flags: []), .pass)
        XCTAssertEqual(scroll(flags: [.command, .option]), .pass)
        XCTAssertEqual(scroll(precise: false), .pass)
        XCTAssertEqual(scroll([]), .pass)
        XCTAssertEqual(scroll(x: 15), .pass)
        XCTAssertEqual(scroll(.changed), .pass)
        XCTAssertEqual(scroll(time: 1.5), .pass)
    }

    func testEdgeIsLockedAtScrollStartAndMiddleCannotBeHijacked() {
        gesture.touch([0.4, 0.6], time: 1)
        XCTAssertEqual(scroll(), .pass)
        gesture.touch([0.8, 0.96], time: 1.05)
        XCTAssertEqual(scroll(.changed, time: 1.06), .pass)
        XCTAssertEqual(scroll(time: 1.07), .adjust(.volume, 2))
        gesture.touch([0.05, 0.16], time: 1.08)
        XCTAssertEqual(scroll(.changed, time: 1.09), .adjust(.volume, 2))
    }

    func testReleaseAndMomentumCannotChangeLevelOrScrollUnderlyingWindow() {
        gesture.touch([0.06, 0.13], time: 1)
        XCTAssertEqual(scroll(), .adjust(.brightness, 2))
        XCTAssertEqual(scroll(.changed, flags: []), .consume)
        XCTAssertEqual(scroll(.changed), .consume)
        XCTAssertEqual(scroll(.ended), .consume)
        XCTAssertEqual(scroll([], flags: [], momentum: .began), .consume)
        XCTAssertEqual(scroll([], momentum: .changed), .consume)
        XCTAssertEqual(scroll([], momentum: .ended), .consume)
        XCTAssertEqual(scroll([], momentum: .began), .pass)
        XCTAssertEqual(scroll(flags: []), .pass)
    }

    func testFractionalScrollAccumulatesAndResetsBetweenGestures() {
        gesture.touch([0.01, 0.15], time: 1)
        XCTAssertEqual(scroll(y: 0), .consume)
        XCTAssertEqual(scroll(.changed, y: 3), .consume)
        XCTAssertEqual(scroll(.changed, y: 2), .adjust(.brightness, 1))
        XCTAssertEqual(scroll(.changed, y: 4), .consume)
        XCTAssertEqual(scroll(.cancelled), .consume)
        XCTAssertEqual(scroll(y: 2), .consume)
        XCTAssertEqual(scroll(.changed, y: 200), .adjust(.brightness, 6))
        XCTAssertEqual(scroll(.changed, y: -5), .adjust(.brightness, -1))
    }

    func testModifierReleaseDisarmsEvenWhenCommandIsPressedAgainBeforeTheNextScroll() {
        gesture.touch([0.84, 0.97], time: 1)
        XCTAssertEqual(scroll(.mayBegin, y: 0), .pass)
        XCTAssertEqual(scroll(), .adjust(.volume, 2))
        gesture.releaseCommand()
        XCTAssertEqual(scroll(.changed), .consume)
        XCTAssertEqual(scroll(.ended), .consume)
        XCTAssertEqual(scroll(), .pass)
        XCTAssertFalse(gesture.hasCapturedScroll)
        gesture.touch([0.84, 0.97], time: 2)
        XCTAssertEqual(scroll(time: 2.02), .adjust(.volume, 2))
    }
}
