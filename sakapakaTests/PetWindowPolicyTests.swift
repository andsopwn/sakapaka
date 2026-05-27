import CoreGraphics
import XCTest
@testable import sakapaka

final class PetWindowPolicyTests: XCTestCase {
    func testScreenPlacementClampsGapFrameToNearestActualScreen() {
        let screens = [
            CGRect(x: 0, y: 0, width: 100, height: 100),
            CGRect(x: 200, y: 0, width: 100, height: 100)
        ]
        let frameInGap = CGRect(x: 130, y: 20, width: 20, height: 20)

        let clamped = ScreenPlacement.clamp(frameInGap, to: screens)

        XCTAssertEqual(clamped, CGRect(x: 80, y: 20, width: 20, height: 20))
    }

    func testScreenPlacementPrefersIntersectingScreenOverUnionBounds() throws {
        let screens = [
            CGRect(x: 0, y: 0, width: 100, height: 100),
            CGRect(x: 200, y: 50, width: 100, height: 100)
        ]
        let frameOnSecondDisplay = CGRect(x: 220, y: 130, width: 40, height: 40)

        let selected = try XCTUnwrap(ScreenPlacement.selectedVisibleFrame(for: frameOnSecondDisplay, in: screens))

        XCTAssertEqual(selected, screens[1])
        XCTAssertEqual(ScreenPlacement.clamp(frameOnSecondDisplay, to: screens), CGRect(x: 220, y: 110, width: 40, height: 40))
    }

    func testPetDragStateDisablesWanderingUntilDragFinishes() {
        var state = PetDragState()
        let frame = CGRect(x: 10, y: 20, width: 30, height: 40)

        XCTAssertTrue(state.canWander)
        XCTAssertTrue(state.startIfNeeded(from: frame))
        XCTAssertEqual(state.startFrame, frame)
        XCTAssertFalse(state.canWander)
        XCTAssertFalse(state.startIfNeeded(from: CGRect(x: 50, y: 60, width: 30, height: 40)))
        XCTAssertEqual(state.startFrame, frame)

        state.finish()

        XCTAssertTrue(state.canWander)
        XCTAssertNil(state.startFrame)
    }

    func testWalkAnimationSplitsDestinationIntoSmallLinearFrames() {
        let start = CGRect(x: 10, y: 20, width: 30, height: 40)
        let end = CGRect(x: 34, y: 32, width: 30, height: 40)

        let frames = PetWalkAnimation.frames(
            from: start,
            to: end,
            duration: 0.8,
            framesPerSecond: 10
        )

        XCTAssertEqual(frames.count, 8)
        XCTAssertEqual(frames.last, end)
        XCTAssertTrue(frames.allSatisfy { $0.size == start.size })
        XCTAssertEqual(frames[0].origin, CGPoint(x: 13, y: 21.5))
        XCTAssertEqual(frames[3].origin, CGPoint(x: 22, y: 26))
    }

    func testMischiefPolicyRequiresMasterToggle() {
        var settings = AppSettings.default
        settings.mischiefEnabled = false
        settings.enabledMischiefs = [.pizza, .poop]

        XCTAssertEqual(PetMischiefPolicy.availableKinds(settings: settings), [])
    }

    func testMischiefPolicyUsesEnabledKindsInStableOrder() {
        var settings = AppSettings.default
        settings.mischiefEnabled = true
        settings.enabledMischiefs = [.poop, .pizza]

        XCTAssertEqual(PetMischiefPolicy.availableKinds(settings: settings), [.pizza, .poop])
    }

    func testMischiefPolicyOffersOnlyActiveMischiefKinds() {
        var settings = AppSettings.default
        settings.mischiefEnabled = true
        settings.enabledMischiefs = PetMischief.allCases

        XCTAssertEqual(PetMischiefPolicy.availableKinds(settings: settings).map(\.rawValue), ["pizza", "poop"])
    }

    func testSleepPolicySleepsOnlyWhenEnabledIdleAndPastThreshold() {
        var settings = AppSettings.default
        settings.sleepWhenIdleEnabled = true
        settings.sleepIdleThresholdSeconds = 120

        XCTAssertFalse(PetSleepPolicy.shouldSleep(settings: settings, actorState: .idle, idleSeconds: 119.9))
        XCTAssertTrue(PetSleepPolicy.shouldSleep(settings: settings, actorState: .idle, idleSeconds: 120))
        XCTAssertFalse(PetSleepPolicy.shouldSleep(settings: settings, actorState: .wandering, idleSeconds: 130))
        XCTAssertFalse(PetSleepPolicy.shouldSleep(settings: settings, actorState: .reacting, idleSeconds: 130))
        XCTAssertFalse(PetSleepPolicy.shouldSleep(settings: settings, actorState: .dragged, idleSeconds: 130))
        XCTAssertFalse(PetSleepPolicy.shouldSleep(settings: settings, actorState: .sleeping, idleSeconds: 130))

        settings.sleepWhenIdleEnabled = false

        XCTAssertFalse(PetSleepPolicy.shouldSleep(settings: settings, actorState: .idle, idleSeconds: 130))
    }

    func testMischiefOverlaySupportsRemainingKinds() {
        XCTAssertEqual(PetMischiefOverlayLayout.size(for: .pizza), CGSize(width: 48, height: 48))
        XCTAssertEqual(PetMischiefOverlayLayout.lifetime(for: .poop), 12)
    }
}
