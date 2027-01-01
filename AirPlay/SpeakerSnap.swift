import Foundation

/// A short, directional detent on a single output. The Music master, fixed
/// outputs and unselected receivers never participate. Leave both end stops
/// entirely in the user's control.
enum SpeakerSnap {
    static func levels(for id: Int, in outputs: [MusicOutput]) -> Set<Int> {
        Set(outputs.compactMap { row -> Int? in
            guard row.id != id, row.canMatchVolume, let value = row.volume,
                  (1...99).contains(value) else { return nil }
            return value
        })
    }

    static func turn(from current: Int, by delta: Int, toward levels: Set<Int>,
                     leaving previous: Int? = nil) -> Int {
        let next = min(100, max(0, current + delta))
        guard (1...99).contains(next), abs(delta) > 1 else { return next }
        let radius = min(2, abs(delta) / 2)
        let candidates = levels.filter { mark in
            guard mark != previous, (1...99).contains(mark), abs(mark - next) <= radius else { return false }
            return delta > 0 ? mark > current : mark < current
        }
        return candidates.min { (abs($0 - next), abs($0 - current)) < (abs($1 - next), abs($1 - current)) } ?? next
    }

    /// Enter at one point, release past two. Dragging across a mark shouldn't
    /// alternately enter and leave it on neighboring pointer samples.
    static func drag(_ raw: Int, toward levels: Set<Int>, holding previous: Int?) -> Int? {
        guard (1...99).contains(raw) else { return nil }
        if let previous, levels.contains(previous), abs(raw - previous) <= 2 { return previous }
        return levels.filter { abs(raw - $0) <= 1 }.min { (abs($0 - raw), $0) < (abs($1 - raw), $1) }
    }
}
