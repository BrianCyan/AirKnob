import Foundation

/// One pass over the supported gestures. A deliberate confirmation separates
/// steps, so a multi-detent turn cannot accidentally populate the next row.
struct KnobLesson {
    static let steps: [Turn] = [.left, .right, .press, .previous, .next]
    private(set) var accepted: [Turn] = []
    private(set) var sample: Turn?
    private(set) var duplicate = false
    var current: Turn? { accepted.count < Self.steps.count ? Self.steps[accepted.count] : nil }
    var complete: Bool { current == nil }

    mutating func receive(_ input: Turn) {
        guard current != nil, sample == nil else { return }
        duplicate = accepted.contains(input)
        if !duplicate { sample = input }
    }
    mutating func retry() { sample = nil; duplicate = false }
    mutating func confirm() {
        guard let sample, current != nil else { return }
        accepted.append(sample)
        retry()
    }
}

/// Store a permutation of known gestures, never an HID report or key history.
struct KnobLayout: Equatable {
    static let key = "knobLearnedLayout"
    static let standard = KnobLayout(signals: KnobLesson.steps)!
    private let signals: [Turn]
    init?(signals: [Turn]) {
        guard signals.count == KnobLesson.steps.count, Set(signals) == Set(KnobLesson.steps) else { return nil }
        self.signals = signals
    }
    func action(for input: Turn) -> Turn {
        guard let index = signals.firstIndex(of: input) else { return input }
        return KnobLesson.steps[index]
    }
    func signal(for action: Turn) -> Turn {
        guard let index = KnobLesson.steps.firstIndex(of: action) else { return action }
        return signals[index]
    }
    func save(location: Int, defaults: UserDefaults = .standard) {
        defaults.set([location] + signals.map { Int($0.rawValue) }, forKey: Self.key)
    }
    static func load(location: Int?, defaults: UserDefaults = .standard) -> KnobLayout {
        guard let location, let values = defaults.array(forKey: key) as? [Int],
              values.count == KnobLesson.steps.count + 1, values.first == location else { return .standard }
        let inputs = values.dropFirst().compactMap { UInt32(exactly: $0).flatMap(Turn.init(rawValue:)) }
        return KnobLayout(signals: inputs) ?? .standard
    }
    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}
