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

enum PetMischiefPolicy {
    static func availableKinds(settings: AppSettings) -> [PetMischief] {
        guard settings.mischiefEnabled else { return [] }

        let selected = Set(settings.enabledMischiefs)
        return PetMischief.allCases.filter { selected.contains($0) }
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
