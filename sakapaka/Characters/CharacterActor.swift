import CoreGraphics
import Foundation

enum CharacterState: String, Codable, Equatable {
    case idle
    case wandering
    case reacting
    case dragged
    case sleeping
    case hot
    case busy
    case curious
    case peeking
    case holdingPizza
    case playingBall
    case chewingBone
    case tuggingToy
    case takingTreat

    var action: CharacterAction {
        switch self {
        case .idle:
            return .idle
        case .wandering, .dragged:
            return .walk
        case .reacting:
            return .react
        case .sleeping:
            return .sleep
        case .hot:
            return .hot
        case .busy:
            return .busy
        case .curious:
            return .curious
        case .peeking:
            return .peek
        case .holdingPizza:
            return .pizza
        case .playingBall:
            return .ball
        case .chewingBone:
            return .bone
        case .tuggingToy:
            return .tug
        case .takingTreat:
            return .treat
        }
    }
}

struct CharacterActor: Equatable {
    let characterID: String
    var frame: CGRect
    var state: CharacterState
    var lastInteractionAt: Date?

    mutating func react(now: Date = Date()) {
        state = .reacting
        lastInteractionAt = now
    }

    mutating func move(to origin: CGPoint, now: Date = Date()) {
        frame.origin = origin
        state = .dragged
        lastInteractionAt = now
    }

    mutating func scale(by factor: Double) {
        guard factor.isFinite, factor > 0 else { return }

        let center = CGPoint(x: frame.midX, y: frame.midY)
        frame.size = CGSize(width: frame.width * factor, height: frame.height * factor)
        frame.origin = CGPoint(x: center.x - frame.width / 2, y: center.y - frame.height / 2)
    }
}
