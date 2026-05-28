import CoreGraphics
import Foundation

enum ScreenPlacement {
    static func selectedVisibleFrame(for frame: CGRect, in visibleFrames: [CGRect]) -> CGRect? {
        let candidates = visibleFrames.filter { !$0.isNull && !$0.isEmpty }
        guard !candidates.isEmpty else { return nil }

        let intersecting = candidates
            .map { visibleFrame in
                (visibleFrame: visibleFrame, area: intersectionArea(frame, visibleFrame))
            }
            .filter { $0.area > 0 }

        if let bestIntersection = intersecting.max(by: { $0.area < $1.area }) {
            return bestIntersection.visibleFrame
        }

        let center = CGPoint(x: frame.midX, y: frame.midY)
        return candidates.min {
            squaredDistance(from: center, to: $0) < squaredDistance(from: center, to: $1)
        }
    }

    static func clamp(_ frame: CGRect, to visibleFrames: [CGRect]) -> CGRect {
        guard let visibleFrame = selectedVisibleFrame(for: frame, in: visibleFrames) else {
            return frame
        }
        return frame.clamped(to: visibleFrame)
    }

    private static func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull, !intersection.isEmpty else { return 0 }
        return intersection.width * intersection.height
    }

    private static func squaredDistance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx: CGFloat
        if point.x < rect.minX {
            dx = rect.minX - point.x
        } else if point.x > rect.maxX {
            dx = point.x - rect.maxX
        } else {
            dx = 0
        }

        let dy: CGFloat
        if point.y < rect.minY {
            dy = rect.minY - point.y
        } else if point.y > rect.maxY {
            dy = point.y - rect.maxY
        } else {
            dy = 0
        }

        return dx * dx + dy * dy
    }
}

struct PetDragState {
    private(set) var startFrame: CGRect?

    var canWander: Bool {
        startFrame == nil
    }

    mutating func startIfNeeded(from frame: CGRect) -> Bool {
        guard startFrame == nil else { return false }
        startFrame = frame
        return true
    }

    mutating func finish() {
        startFrame = nil
    }
}

struct PetBehaviorProfile: Equatable {
    static let `default` = PetBehaviorProfile(
        wanderInterval: 4,
        mischiefInterval: 14,
        preferredMischiefs: []
    )

    let wanderInterval: TimeInterval
    let mischiefInterval: TimeInterval
    let preferredMischiefs: [PetMischief]

    static func profile(for manifest: CharacterManifest?) -> PetBehaviorProfile {
        guard let manifest else { return .default }
        return profile(for: manifest)
    }

    static func profile(for manifest: CharacterManifest) -> PetBehaviorProfile {
        switch manifest.id {
        case "dog":
            return PetBehaviorProfile(
                wanderInterval: 3.2,
                mischiefInterval: 10.5,
                preferredMischiefs: [.ball, .bone, .tug, .treat]
            )
        case "gunter":
            return PetBehaviorProfile(
                wanderInterval: 4.2,
                mischiefInterval: 13.5,
                preferredMischiefs: [.peek, .pizza]
            )
        default:
            return .default
        }
    }
}

enum PetMischiefPolicy {
    static func availableKinds(settings: AppSettings) -> [PetMischief] {
        availableKinds(settings: settings, profile: .default)
    }

    static func availableKinds(settings: AppSettings, profile: PetBehaviorProfile) -> [PetMischief] {
        guard settings.mischiefEnabled else { return [] }

        let selected = Set(settings.enabledMischiefs)
        let preferred = profile.preferredMischiefs.filter { selected.contains($0) }
        let remaining = PetMischief.allCases.filter {
            selected.contains($0) && !preferred.contains($0)
        }
        return preferred + remaining
    }
}

enum PetSystemReactionPolicy {
    static let hotTemperatureCelsius = 70.0
    static let busyCPUPercent = 85.0
    static let busyNetworkBytesPerSecond = 5.0 * 1024.0 * 1024.0

    static func reactionState(for snapshot: MetricSnapshot) -> CharacterState? {
        if availableValue(.temperature, in: snapshot).map({ $0 >= hotTemperatureCelsius }) == true {
            return .hot
        }

        if availableValue(.cpu, in: snapshot).map({ $0 >= busyCPUPercent }) == true {
            return .busy
        }

        if let networkMetric = snapshot.values[.network],
           networkMetric.state == .available {
            let networkPeak = max(
                networkMetric.components["download"] ?? 0,
                networkMetric.components["upload"] ?? 0,
                networkMetric.value ?? 0
            )
            if networkPeak >= busyNetworkBytesPerSecond {
                return .curious
            }
        }

        return nil
    }

    private static func availableValue(_ kind: MetricKind, in snapshot: MetricSnapshot) -> Double? {
        guard let metric = snapshot.values[kind],
              metric.state == .available else {
            return nil
        }
        return metric.value
    }
}

enum PetCursorAwarenessPolicy {
    static let reactionDistance: CGFloat = 170

    static func shouldReact(to cursorLocation: CGPoint, petFrame: CGRect) -> Bool {
        squaredDistance(from: cursorLocation, to: petFrame.center) <= reactionDistance * reactionDistance
    }

    private static func squaredDistance(from lhs: CGPoint, to rhs: CGPoint) -> CGFloat {
        let dx = lhs.x - rhs.x
        let dy = lhs.y - rhs.y
        return dx * dx + dy * dy
    }
}

enum PetPeekEdge: CaseIterable {
    case left
    case right
    case top
}

enum PetPeekPolicy {
    static func peekFrame(for petFrame: CGRect, in visibleFrame: CGRect, edge: PetPeekEdge) -> CGRect {
        var frame = petFrame
        switch edge {
        case .left:
            frame.origin.x = visibleFrame.minX - petFrame.width * 0.55
            frame.origin.y = clamped(petFrame.origin.y, min: visibleFrame.minY, max: visibleFrame.maxY - petFrame.height)
        case .right:
            frame.origin.x = visibleFrame.maxX - petFrame.width * 0.45
            frame.origin.y = clamped(petFrame.origin.y, min: visibleFrame.minY, max: visibleFrame.maxY - petFrame.height)
        case .top:
            frame.origin.x = clamped(petFrame.origin.x, min: visibleFrame.minX, max: visibleFrame.maxX - petFrame.width)
            frame.origin.y = visibleFrame.maxY - petFrame.height * 0.45
        }
        return frame
    }

    static func randomEdge() -> PetPeekEdge {
        PetPeekEdge.allCases.randomElement() ?? .right
    }

    private static func clamped(_ value: CGFloat, min minValue: CGFloat, max maxValue: CGFloat) -> CGFloat {
        guard maxValue >= minValue else { return minValue }
        return min(max(value, minValue), maxValue)
    }
}

enum PetSleepPolicy {
    static func shouldSleep(
        settings: AppSettings,
        actorState: CharacterState,
        idleSeconds: TimeInterval
    ) -> Bool {
        guard settings.sleepWhenIdleEnabled,
              actorState == .idle,
              idleSeconds.isFinite,
              idleSeconds >= settings.sleepIdleThresholdSeconds else {
            return false
        }

        return true
    }
}

private extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }
}

protocol UserIdleMonitoring {
    func idleSeconds() -> TimeInterval
}

struct SystemUserIdleMonitor: UserIdleMonitoring {
    func idleSeconds() -> TimeInterval {
        let eventTypes: [CGEventType] = [
            .mouseMoved,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
            .keyDown,
            .scrollWheel
        ]
        let eventAges = eventTypes.map {
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0)
        }
        return eventAges.min() ?? 0
    }
}

enum PetWalkAnimation {
    static func frames(
        from startFrame: CGRect,
        to endFrame: CGRect,
        duration: TimeInterval,
        framesPerSecond: Double
    ) -> [CGRect] {
        guard duration.isFinite, duration > 0,
              framesPerSecond.isFinite, framesPerSecond > 0 else {
            return [endFrame]
        }

        let frameCount = max(1, Int((duration * framesPerSecond).rounded(.up)))
        return (1...frameCount).map { frameIndex in
            let progress = CGFloat(frameIndex) / CGFloat(frameCount)
            let origin = CGPoint(
                x: startFrame.origin.x + ((endFrame.origin.x - startFrame.origin.x) * progress),
                y: startFrame.origin.y + ((endFrame.origin.y - startFrame.origin.y) * progress)
            )
            return CGRect(origin: origin, size: startFrame.size)
        }
    }
}
