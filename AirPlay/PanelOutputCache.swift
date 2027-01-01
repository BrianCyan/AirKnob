import Foundation

/// A short-lived first frame for the menu. A new panel always verifies its
/// outputs before accepting edits. Numbered turns also verify live output IDs.
@MainActor final class PanelOutputCache {
    private var snapshot: (pid: pid_t, time: ContinuousClock.Instant, outputs: [MusicOutput])?
    private let history: RecentOutputGroup?

    init(history: RecentOutputGroup? = nil) { self.history = history }

    func rowIDs(_ outputs: [MusicOutput]) -> [Int] {
        (history?.ordered(outputs) ?? outputs).map(\.id)
    }

    func remember(_ outputs: [MusicOutput], pid: pid_t, now: ContinuousClock.Instant = .now) {
        snapshot = (pid, now, outputs)
        history?.remember(outputs)
    }

    func recent(pid: pid_t?, now: ContinuousClock.Instant = .now) -> [MusicOutput] {
        guard let snapshot, snapshot.pid == pid, snapshot.time.duration(to: now) < .seconds(120) else {
            clear()
            return []
        }
        return snapshot.outputs
    }

    func clear() { snapshot = nil }
}
