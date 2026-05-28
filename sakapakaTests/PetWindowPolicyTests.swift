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

    func testDogBehaviorProfilePrefersCareAndPlayMischief() {
        let manifest = CharacterManifest(
            id: "dog",
            displayName: "Dog",
            defaultSize: CharacterSize(width: 96, height: 104),
            assets: [],
            behaviors: CharacterAction.allCases.map(\.rawValue)
        )
        let profile = PetBehaviorProfile.profile(for: manifest)

        XCTAssertLessThan(profile.wanderInterval, PetBehaviorProfile.default.wanderInterval)
        XCTAssertLessThan(profile.mischiefInterval, PetBehaviorProfile.default.mischiefInterval)
        XCTAssertEqual(profile.preferredMischiefs, [.ball, .bone, .tug, .treat])
    }

    func testMischiefPolicyOrdersProfilePreferredKindsFirst() {
        var settings = AppSettings.default
        settings.mischiefEnabled = true
        settings.enabledMischiefs = PetMischief.allCases
        let profile = PetBehaviorProfile(
            wanderInterval: 4,
            mischiefInterval: 12,
            preferredMischiefs: [.treat, .ball]
        )

        XCTAssertEqual(
            PetMischiefPolicy.availableKinds(settings: settings, profile: profile).prefix(2),
            [.treat, .ball]
        )
    }

    func testMischiefPolicyOffersOnlyActiveMischiefKinds() {
        var settings = AppSettings.default
        settings.mischiefEnabled = true
        settings.enabledMischiefs = PetMischief.allCases

        XCTAssertEqual(
            PetMischiefPolicy.availableKinds(settings: settings).map(\.rawValue),
            ["pizza", "poop", "peek", "ball", "bone", "tug", "treat"]
        )
    }

    func testSystemReactionPolicyPrefersTemperatureThenCPUThenNetwork() {
        let now = Date(timeIntervalSince1970: 10)

        XCTAssertEqual(
            PetSystemReactionPolicy.reactionState(for: MetricSnapshot(values: [
                .cpu: metric(.cpu, 96, now: now),
                .temperature: metric(.temperature, 74, now: now)
            ], sampledAt: now)),
            .hot
        )

        XCTAssertEqual(
            PetSystemReactionPolicy.reactionState(for: MetricSnapshot(values: [
                .cpu: metric(.cpu, 92, now: now)
            ], sampledAt: now)),
            .busy
        )

        XCTAssertEqual(
            PetSystemReactionPolicy.reactionState(for: MetricSnapshot(values: [
                .network: MetricValue(
                    kind: .network,
                    value: 8_000_000,
                    unit: "B/s",
                    state: .available,
                    updatedAt: now,
                    components: ["download": 8_000_000, "upload": 128]
                )
            ], sampledAt: now)),
            .curious
        )
    }

    func testSystemReactionPolicyIgnoresUnavailableOrNormalMetrics() {
        let now = Date(timeIntervalSince1970: 20)

        XCTAssertNil(PetSystemReactionPolicy.reactionState(for: MetricSnapshot(values: [
            .cpu: MetricValue(kind: .cpu, value: 99, unit: "%", state: .temporarilyUnavailable, updatedAt: now),
            .temperature: metric(.temperature, 49, now: now)
        ], sampledAt: now)))
    }

    func testCursorAwarenessReactsOnlyNearPet() {
        let petFrame = CGRect(x: 100, y: 100, width: 80, height: 90)

        XCTAssertTrue(PetCursorAwarenessPolicy.shouldReact(to: CGPoint(x: 160, y: 130), petFrame: petFrame))
        XCTAssertFalse(PetCursorAwarenessPolicy.shouldReact(to: CGPoint(x: 420, y: 430), petFrame: petFrame))
    }

    func testPeekPolicyPlacesPetPartlyPastScreenEdge() {
        let petFrame = CGRect(x: 120, y: 120, width: 80, height: 90)
        let visibleFrame = CGRect(x: 0, y: 0, width: 500, height: 400)

        let leftPeek = PetPeekPolicy.peekFrame(for: petFrame, in: visibleFrame, edge: .left)
        let rightPeek = PetPeekPolicy.peekFrame(for: petFrame, in: visibleFrame, edge: .right)

        XCTAssertLessThan(leftPeek.minX, visibleFrame.minX)
        XCTAssertGreaterThan(leftPeek.maxX, visibleFrame.minX)
        XCTAssertLessThan(rightPeek.minX, visibleFrame.maxX)
        XCTAssertGreaterThan(rightPeek.maxX, visibleFrame.maxX)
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
        XCTAssertEqual(PetMischiefOverlayLayout.size(for: .ball), CGSize(width: 38, height: 38))
        XCTAssertEqual(PetMischiefOverlayLayout.size(for: .bone), CGSize(width: 54, height: 28))
        XCTAssertEqual(PetMischiefOverlayLayout.size(for: .tug), CGSize(width: 58, height: 34))
        XCTAssertEqual(PetMischiefOverlayLayout.size(for: .treat), CGSize(width: 34, height: 42))
        XCTAssertEqual(PetMischiefOverlayLayout.lifetime(for: .poop), 12)
    }

    private func metric(_ kind: MetricKind, _ value: Double, now: Date) -> MetricValue {
        MetricValue(kind: kind, value: value, unit: "", state: .available, updatedAt: now)
    }
}
