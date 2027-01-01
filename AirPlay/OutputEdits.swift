import Foundation
import Combine

/// The row is an intent, not proof that a receiver is still present.
struct OutputEdit: Sendable {
    enum Change: Equatable, Sendable { case select(Bool), volume(Int) }
    let pid: pid_t
    let output: MusicOutput
    let change: Change

    private func target(in rows: [MusicOutput]) throws -> MusicOutput {
        guard let current = rows.first(where: { $0.id == output.id }),
              current.kind == output.kind, current.name == output.name else {
            throw AirPlay.Failure(message: tr("The output changed. Try again.", "设备已变化，请重试。"))
        }
        return current
    }

    private func write() throws {
        switch change {
        case let .select(on): try AirPlay.setSelected(pid: pid, id: output.id, enabled: on)
        case let .volume(value): try AirPlay.setDeviceLevel(pid: pid, id: output.id, level: value)
        }
    }

    // Only direct, PID-addressed Apple events run on this worker. Music may
    // acknowledge a connection before its output list actually changes.
    func run(read: (pid_t) throws -> [MusicOutput] = AirPlay.snapshot,
             write: (OutputEdit) throws -> Void = { try $0.write() },
             delays: [Duration] = [.zero, .milliseconds(120), .milliseconds(250),
                                   .milliseconds(500), .milliseconds(800)]) async throws -> [MusicOutput] {
        try Task.checkCancellation()
        let before = try read(pid)
        let current = try target(in: before)
        switch change {
        case let .select(on):
            if current.selected == on { return before }
            guard current.canToggle(in: before) else {
                throw AirPlay.Failure(message: on
                    ? tr("Output unavailable.", "设备不可用。")
                    : tr("Select another available output first.", "请先选中另一台可用设备。"))
            }
        case let .volume(value):
            guard current.canMatchVolume, (0...100).contains(value) else {
                throw AirPlay.Failure(message: tr("Volume unavailable.", "无法调节此设备音量。"))
            }
            if current.volume == value { return before }
        }
        try Task.checkCancellation()
        // Never send a second write after a timeout. Reconcile the first one.
        var failure: Error?
        do { try write(self) } catch { failure = error }
        for delay in delays {
            if delay != .zero { try await Task.sleep(for: delay) }
            try Task.checkCancellation()
            let rows: [MusicOutput]
            do { rows = try read(pid) }
            catch { failure = failure ?? error; continue }
            let updated = try target(in: rows)
            switch change {
            case let .select(on):
                if updated.selected == on { return rows }
            case let .volume(level):
                guard updated.canMatchVolume else {
                    throw AirPlay.Failure(message: tr("Volume unavailable.", "无法调节此设备音量。"))
                }
                if let failure, updated.volume != level { throw failure }
                return rows
            }
        }
        throw failure ?? AirPlay.Failure(message: tr("Music hasn’t confirmed the change. Check AirPlay.",
                                                      "「音乐」尚未确认切换，请检查隔空播放。"))
    }
}

/// One FIFO for the entire app, including when the panel closes and reopens.
/// Each request rechecks the last-output rule after the previous one settles.
@MainActor final class OutputEdits: ObservableObject {
    struct Completion {
        let edit: OutputEdit
        let result: Result<[MusicOutput], Error>
    }

    let cache: PanelOutputCache
    @Published private(set) var pending: [OutputEdit] = []
    @Published private(set) var completed = 0
    private(set) var last: Completion?
    private var worker: Task<Void, Never>?
    private let perform: @Sendable (OutputEdit) async throws -> [MusicOutput]
    var busy: Bool { !pending.isEmpty }

    init(history: RecentOutputGroup? = nil,
         perform: @escaping @Sendable (OutputEdit) async throws -> [MusicOutput] = { try await $0.run() }) {
        cache = PanelOutputCache(history: history)
        self.perform = perform
    }

    func enqueue(_ edit: OutputEdit) {
        if let index = pending.lastIndex(where: { $0.output.id == edit.output.id }) {
            // Keep only the latest slider destination behind the in-flight
            // write. A second click on a pending switch must never toggle it.
            guard case .volume = edit.change, case .volume = pending[index].change else { return }
            if index > 0 { pending[index] = edit; return }
        }
        pending.append(edit)
        guard worker == nil else { return }
        worker = Task {
            while let next = pending.first {
                let result: Result<[MusicOutput], Error>
                do { result = .success(try await perform(next)) }
                catch { result = .failure(error) }
                guard !Task.isCancelled else { return }
                if case let .success(rows) = result { cache.remember(rows, pid: next.pid) }
                pending.removeFirst()
                last = Completion(edit: next, result: result)
                completed += 1
            }
            worker = nil
        }
    }

    func reset() {
        worker?.cancel()
        worker = nil
        pending = []
        last = nil
        cache.clear()
    }
}
