import AppKit

struct TrackpadGesture {
    enum Control { case brightness, volume }
    enum Result: Equatable {
        case pass, consume
        case adjust(Control, Int)
    }

    private var contact: (control: Control, time: TimeInterval)?
    private var active: Control?
    private var remainder: CGFloat = 0
    private var captured = false
    private var suppressMomentum = false

    var hasCapturedScroll: Bool { captured || suppressMomentum }

    mutating func releaseCommand() {
        contact = nil
        active = nil
    }

    mutating func touch(_ positions: [CGFloat], time: TimeInterval) {
        contact = nil
        guard positions.count == 2, positions.allSatisfy({ (0...1).contains($0) }) else { return }
        let center = (positions[0] + positions[1]) / 2
        // Allow a finger just inside the edge, but exclude widely spread pinches.
        guard abs(positions[0] - positions[1]) <= 0.25 else { return }
        if center <= 0.2 { contact = (.brightness, time) }
        if center >= 0.8 { contact = (.volume, time) }
    }

    mutating func scroll(phase: NSEvent.Phase, momentum: NSEvent.Phase, modifiers: NSEvent.ModifierFlags,
                         precise: Bool, x: CGFloat, y: CGFloat, inverted: Bool, time: TimeInterval) -> Result {
        guard precise else { return .pass }
        if !momentum.isEmpty {
            guard suppressMomentum else { return .pass }
            if !momentum.isDisjoint(with: [.ended, .cancelled]) { suppressMomentum = false }
            return .consume
        }
        guard !phase.isEmpty else { return .pass }
        let commandOnly = modifiers.intersection([.command, .control, .option, .shift]) == .command
        if !phase.isDisjoint(with: [.began, .mayBegin]) {
            active = nil
            captured = false
            suppressMomentum = false
            remainder = 0
            guard phase.contains(.began), commandOnly, abs(y) >= abs(x),
                  let contact, (0...0.15).contains(time - contact.time) else { return .pass }
            active = contact.control
            captured = true
            suppressMomentum = true
        }

        guard captured else { return .pass }
        if !phase.isDisjoint(with: [.ended, .cancelled]) {
            active = nil
            captured = false
            if phase.contains(.cancelled) { suppressMomentum = false }
            return .consume
        }
        // Keep the captured stream out of the foreground app even if Command is released early.
        if !commandOnly { active = nil }
        guard let active, y.isFinite, abs(y) >= abs(x) else { return .consume }
        let movement = inverted ? -y : y
        if remainder * movement < 0 { remainder = 0 }
        remainder += min(30, max(-30, movement))
        let percent = Int(remainder / 5)
        remainder -= CGFloat(percent * 5)
        return percent == 0 ? .consume : .adjust(active, percent)
    }
}
