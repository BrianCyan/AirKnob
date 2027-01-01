import Foundation

/// The MINI reports presses and hold-turns separately. Delay only an isolated
/// press. A double press is a panel command and never sends a Music command.
struct KnobGestures {
    enum Event: Equatable {
        case control(Turn)
        case showPanel
    }

    static let interval: TimeInterval = 0.32
    private(set) var deadline: TimeInterval?

    mutating func receive(_ action: Turn, at time: TimeInterval, doublePress: Bool) -> [Event] {
        var events: [Event] = []
        if let deadline {
            self.deadline = nil
            if time <= deadline && action == .press && doublePress { return [.showPanel] }
            // Some firmware also sends a press before the explicit hold-turn.
            if time > deadline || (action != .previous && action != .next) {
                events.append(.control(.press))
            }
        }
        if doublePress && action == .press {
            deadline = time + Self.interval
        } else {
            events.append(.control(action))
        }
        return events
    }

    mutating func expire(at time: TimeInterval) -> Event? {
        guard let deadline, time >= deadline else { return nil }
        self.deadline = nil
        return .control(.press)
    }

    mutating func cancel() { deadline = nil }
}

enum VolumeTarget: Equatable {
    case master
    case output(Int)
    case multiple
    case needsNumber
}
