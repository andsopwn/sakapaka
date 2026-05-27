import CoreGraphics
import XCTest
@testable import sakapaka

final class BehaviorEngineTests: XCTestCase {
    func testClampedPinsOversizedFrameOriginToBoundsMinimum() {
        let bounds = CGRect(x: 10, y: 20, width: 100, height: 80)
        let oversized = CGRect(x: 200, y: 200, width: 140, height: 120)

        let clamped = oversized.clamped(to: bounds)

        XCTAssertEqual(clamped.origin, CGPoint(x: 10, y: 20))
        XCTAssertEqual(clamped.size, oversized.size)
    }

    func testWanderKeepsActorInsideBounds() {
        var engine = BehaviorEngine(random: SeededRandom(values: [0.9, 0.9]))
        var actor = CharacterActor(
            characterID: "gunter",
            frame: CGRect(x: 90, y: 90, width: 20, height: 20),
            state: .idle
        )

        actor = engine.nextActor(from: actor, in: CGRect(x: 0, y: 0, width: 100, height: 100), speed: 1.0)

        XCTAssertLessThanOrEqual(actor.frame.maxX, 100)
        XCTAssertLessThanOrEqual(actor.frame.maxY, 100)
    }

    func testWanderUsuallyUsesShortStep() {
        var engine = BehaviorEngine(random: SeededRandom(values: [1.0, 0.5, 0.1]))
        let actor = CharacterActor(
            characterID: "gunter",
            frame: CGRect(x: 100, y: 100, width: 20, height: 20),
            state: .idle
        )

        let next = engine.nextActor(from: actor, in: CGRect(x: 0, y: 0, width: 400, height: 400), speed: 1.0)

        XCTAssertEqual(next.frame.origin, CGPoint(x: 124, y: 100))
    }

    func testWanderSometimesUsesLongStep() {
        var engine = BehaviorEngine(random: SeededRandom(values: [1.0, 0.5, 0.95]))
        let actor = CharacterActor(
            characterID: "gunter",
            frame: CGRect(x: 100, y: 100, width: 20, height: 20),
            state: .idle
        )

        let next = engine.nextActor(from: actor, in: CGRect(x: 0, y: 0, width: 400, height: 400), speed: 1.0)

        XCTAssertEqual(next.frame.origin, CGPoint(x: 172, y: 100))
    }

    func testClickSwitchesActorToReactingState() {
        var actor = CharacterActor(
            characterID: "gunter",
            frame: CGRect(x: 10, y: 10, width: 20, height: 20),
            state: .idle
        )

        actor.react()

        XCTAssertEqual(actor.state, .reacting)
    }

    func testScalePreservesActorCenterForValidFactor() {
        var actor = CharacterActor(
            characterID: "gunter",
            frame: CGRect(x: 10, y: 20, width: 30, height: 40),
            state: .idle
        )
        let center = CGPoint(x: actor.frame.midX, y: actor.frame.midY)

        actor.scale(by: 2)

        XCTAssertEqual(actor.frame.size, CGSize(width: 60, height: 80))
        XCTAssertEqual(actor.frame.midX, center.x)
        XCTAssertEqual(actor.frame.midY, center.y)
    }

    func testScaleIgnoresInvalidFactors() {
        let invalidFactors: [Double] = [0, -1, .nan, .infinity]

        for factor in invalidFactors {
            var actor = CharacterActor(
                characterID: "gunter",
                frame: CGRect(x: 10, y: 20, width: 30, height: 40),
                state: .idle
            )
            let originalFrame = actor.frame

            actor.scale(by: factor)

            XCTAssertEqual(actor.frame, originalFrame, "Expected factor \(factor) to be ignored")
        }
    }

    func testMoveSetsTimestampUsingInjectedDate() {
        var actor = CharacterActor(
            characterID: "gunter",
            frame: CGRect(x: 10, y: 20, width: 30, height: 40),
            state: .idle
        )
        let now = Date(timeIntervalSince1970: 1_234)

        actor.move(to: CGPoint(x: 50, y: 60), now: now)

        XCTAssertEqual(actor.frame.origin, CGPoint(x: 50, y: 60))
        XCTAssertEqual(actor.state, .dragged)
        XCTAssertEqual(actor.lastInteractionAt, now)
    }
}
