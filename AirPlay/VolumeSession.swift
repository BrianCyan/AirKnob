import Foundation

extension Array where Element == MusicOutput {
    /// Keep the same order in the popover, the HUD and the key router.
    /// A selected speaker stays addressable when playback is paused.
    var connectedOutputs: [MusicOutput] { filter { $0.selected && $0.available } }

    func slot(of output: MusicOutput) -> Int? {
        guard let index = connectedOutputs.firstIndex(where: { $0.id == output.id }), index < 9 else { return nil }
        return index + 1
    }
}

struct VolumeFeedback: Equatable {
    var level: Int
    var muted: Bool
    var outputs: [MusicOutput]
    var target: VolumeTarget
    var notice: String?
    var numbered: Bool
    var snapping = false

    /// Mark only exact alignment. A receiver may round or decline a write.
    var alignedLevel: Int? {
        guard snapping, notice == nil, case .output(let slot) = target,
              outputs.indices.contains(slot - 1) else { return nil }
        let row = outputs[slot - 1]
        guard row.canMatchVolume, let level = row.volume,
              SpeakerSnap.levels(for: row.id, in: outputs).contains(level) else { return nil }
        return level
    }
}

/// Keep a number tied to one Music process and one output during a burst of
/// turns. If membership changes, stop rather than promote another receiver.
struct OutputSelection: Equatable {
    enum Failure: LocalizedError, Equatable {
        case multiple, missing(Int), fixed, changed, needsNumber
        var errorDescription: String? {
            switch self {
            case .multiple: return tr("Hold ⌥ and just one number", "请按住 ⌥ 和一个数字键")
            case .needsNumber: return tr("Hold ⌥ and 1–9, then turn", "按住 ⌥ 和数字 1–9 再旋转")
            case .missing(let number): return tr("No output for \(number)", "没有编号为 \(number) 的输出")
            case .fixed: return tr("Fixed volume", "此设备音量不可调")
            case .changed: return tr("Outputs changed. Try again.", "输出设备已变化，请重试。")
            }
        }
    }

    let pid: pid_t
    let ids: [Int]

    init(pid: pid_t, outputs: [MusicOutput]) {
        self.pid = pid
        ids = outputs.connectedOutputs.map(\.id)
    }

    func route(_ target: VolumeTarget, pid: pid_t, outputs: [MusicOutput]) throws -> MusicOutput? {
        switch target {
        case .master: return nil
        case .multiple: throw Failure.multiple
        case .needsNumber: throw Failure.needsNumber
        case .output(let number):
            guard self.pid == pid else { throw Failure.changed }
            let group = outputs.connectedOutputs
            guard (1...9).contains(number), ids.indices.contains(number - 1) else { throw Failure.missing(number) }
            guard group.indices.contains(number - 1), group[number - 1].id == ids[number - 1] else { throw Failure.changed }
            let output = group[number - 1]
            guard output.canMatchVolume else { throw Failure.fixed }
            return output
        }
    }

    /// A speaker turn never falls back to Music's master volume.
    func adjust(_ target: VolumeTarget, pid: pid_t, outputs: [MusicOutput], by delta: Int,
                snapping: Bool = true, leaving previous: Int? = nil,
                write: (Int, Int) throws -> Void) throws -> [MusicOutput] {
        guard let output = try route(target, pid: pid, outputs: outputs),
              let level = output.volume else { throw Failure.changed }
        let levels = snapping ? SpeakerSnap.levels(for: output.id, in: outputs) : []
        let next = SpeakerSnap.turn(from: level, by: delta, toward: levels, leaving: previous)
        if next == level { return outputs }
        try write(output.id, next)
        return outputs.map { row in
            guard row.id == output.id else { return row }
            return MusicOutput(id: row.id, name: row.name, kind: row.kind, selected: row.selected,
                               active: row.active, available: row.available, volume: next)
        }
    }
}

/// Start the HUD with a complete snapshot. In a fast burst, a read started
/// on the first detent can supply the rows for the most recent master level.
@MainActor final class VolumeSession {
    var changed: ((VolumeFeedback?) -> Void)?
    var menuOrder: OutputSelection?
    private var order: OutputSelection?
    private var feedback: VolumeFeedback?
    private var ready = false
    private var source: pid_t?
    private var lastStop: (target: VolumeTarget, level: Int, rising: Bool)?
    private let updates: AirPlaySync
    private let musicPID: () -> pid_t?
    private let read: @Sendable (pid_t) throws -> [MusicOutput]
    private let write: (pid_t, Int, Int) throws -> Void
    private var dismissal: Task<Void, Never>?
    private var revision: UInt64 = 0

    init(musicPID: @escaping () -> pid_t? = { MusicCommand.runningMusic?.processIdentifier },
         read: @escaping @Sendable (pid_t) throws -> [MusicOutput] = { try AirPlay.snapshot(pid: $0) },
         write: @escaping (pid_t, Int, Int) throws -> Void = { try AirPlay.setDeviceLevel(pid: $0, id: $1, level: $2) }) {
        self.musicPID = musicPID
        self.read = read
        self.write = write
        updates = AirPlaySync(read: read)
    }

    func updateReading(_ reading: MusicReading) {
        guard var current = feedback else { return }
        guard let level = reading.volume else { cancel(); return }
        guard current.level != level || current.muted != reading.muted else { return }
        current.level = level
        current.muted = reading.muted
        feedback = current
        if ready { changed?(current) }
    }

    func cancel() {
        revision &+= 1
        dismissal?.cancel()
        dismissal = nil
        updates.cancel()
        order = nil
        feedback = nil
        source = nil
        lastStop = nil
        ready = false
        changed?(nil)
    }

    func adjust(target: VolumeTarget, delta: Int, reading: MusicReading, numbered: Bool, snapping: Bool) {
        guard let level = reading.volume, let pid = musicPID() else { cancel(); return }
        if target == .master, let source, source != pid { cancel() }
        source = pid
        revision &+= 1
        let token = revision
        var group = feedback?.outputs ?? []
        var notice: String?
        let previous = lastStop
        lastStop = nil
        switch target {
        case .master:
            if order == nil { order = menuOrder }
        case .multiple:
            notice = OutputSelection.Failure.multiple.errorDescription
        case .needsNumber:
            notice = OutputSelection.Failure.needsNumber.errorDescription
        case .output:
            do {
                let fresh = try read(pid)
                group = fresh.connectedOutputs
                ready = true
                let selection = order ?? menuOrder ?? OutputSelection(pid: pid, outputs: fresh)
                order = selection
                let leaving = previous?.target == target && previous?.rising == (delta > 0) ? previous?.level : nil
                group = try selection.adjust(target, pid: pid, outputs: group, by: delta,
                                             snapping: snapping, leaving: leaving) { id, value in
                    try write(pid, id, value)
                }
            } catch let error as OutputSelection.Failure {
                notice = error.errorDescription
            } catch {
                notice = tr("Couldn’t adjust this output", "无法调节这台设备")
            }
        }
        let next = VolumeFeedback(level: level, muted: reading.muted, outputs: group, target: target,
                                  notice: notice, numbered: numbered, snapping: snapping)
        if let mark = next.alignedLevel { lastStop = (target, mark, delta > 0) }
        feedback = next
        if ready { changed?(next) }
        dismissal?.cancel()
        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(1800)) } catch { return }
            self?.cancel()
        }
        updates.request(pid, volumeChanged: true) { [weak self] result in
            guard let self, self.source == pid, var current = self.feedback, self.musicPID() == pid else { return }
            // While waiting for the first complete frame, reuse the first
            // successful read, but never overwrite a newer device adjustment.
            guard token == self.revision || (!self.ready && current.target == .master) else { return }
            switch result {
            case .success(let rows):
                if current.target == .master || self.order == nil {
                    self.order = OutputSelection(pid: pid, outputs: rows)
                }
                current.outputs = rows.connectedOutputs
                if case .output = current.target, current.notice == nil {
                    do { _ = try self.order?.route(current.target, pid: pid, outputs: rows) }
                    catch { current.notice = OutputSelection.Failure.changed.errorDescription }
                }
            case .failure:
                guard token == self.revision else { return }
                if current.notice == nil { current.notice = tr("Outputs unavailable", "暂时无法读取输出设备") }
            }
            if !self.ready || self.feedback != current {
                self.ready = true
                self.feedback = current
                self.changed?(current)
            }
        }
    }
}
