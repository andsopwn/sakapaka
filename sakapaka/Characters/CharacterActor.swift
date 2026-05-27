import CoreGraphics
import Foundation

enum CharacterState: String, Codable, Equatable {
    case idle
    case wandering
    case reacting
    case dragged
    case sleeping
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
