import CoreGraphics
import Foundation

protocol RandomSource {
    mutating func nextUnit() -> Double
}

struct SystemRandomSource: RandomSource {
    mutating func nextUnit() -> Double {
        Double.random(in: 0...1)
    }
}

struct SeededRandom: RandomSource {
    var values: [Double]
    private var index = 0

    init(values: [Double]) {
        self.values = values
    }

    mutating func nextUnit() -> Double {
        guard !values.isEmpty else { return 0.5 }
        let value = values[index % values.count]
        index += 1
        return value
    }
}

struct BehaviorEngine<Random: RandomSource> {
    private var random: Random

    init(random: Random) {
        self.random = random
    }

    mutating func nextActor(from actor: CharacterActor, in bounds: CGRect, speed: Double) -> CharacterActor {
        var next = actor
        let unitX = (random.nextUnit() * 2) - 1
        let unitY = (random.nextUnit() * 2) - 1
        let stepMultiplier = WanderStepPolicy.stepMultiplier(for: random.nextUnit())
        let dx = unitX * WanderStepPolicy.shortStep.width * speed * stepMultiplier
        let dy = unitY * WanderStepPolicy.shortStep.height * speed * stepMultiplier
        next.frame.origin.x += dx
        next.frame.origin.y += dy
        next.frame = next.frame.clamped(to: bounds)
        next.state = .wandering
        return next
    }
}

enum WanderStepPolicy {
    static let shortStep = CGSize(width: 24, height: 16)
    static let longStepMultiplier = 3.0
    static let longStepThreshold = 0.85

    static func stepMultiplier(for unit: Double) -> Double {
        unit >= longStepThreshold ? longStepMultiplier : 1.0
    }
}

extension CGRect {
    func clamped(to bounds: CGRect) -> CGRect {
        var next = self
        if next.width > bounds.width {
            next.origin.x = bounds.minX
        } else {
            next.origin.x = min(max(next.origin.x, bounds.minX), bounds.maxX - next.width)
        }

        if next.height > bounds.height {
            next.origin.y = bounds.minY
        } else {
            next.origin.y = min(max(next.origin.y, bounds.minY), bounds.maxY - next.height)
        }
        return next
    }
}
