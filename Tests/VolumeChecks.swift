import Foundation

enum VolumeChecks {
    private static func output(_ id: Int, _ level: Int?, available: Bool = true, selected: Bool = true) -> MusicOutput {
        MusicOutput(id: id, name: "Speaker \(id)", kind: "kAPH", selected: selected, active: false,
                    available: available, volume: level)
    }

    @MainActor static func run() async throws {
        let group = [output(101, 42), output(202, 45), output(303, 44, available: false),
                     output(404, 44, selected: false), output(505, nil), output(606, 0), output(707, 100)]
        let marks = SpeakerSnap.levels(for: 101, in: group)
        precondition(marks == [45])
        for step in 1...10 {
            for sign in [-1, 1] {
                for current in 0...100 {
                    let delta = step * sign
                    let regular = max(0, min(100, current + delta))
                    for peer in 0...100 {
                        let actual = SpeakerSnap.turn(from: current, by: delta, toward: [peer])
                        precondition((0...100).contains(actual) && abs(actual - regular) <= 2)
                        if regular != current { precondition((actual - current) * sign > 0) }
                        if peer == current || [0, 100].contains(peer) || [0, 100].contains(regular) {
                            precondition(actual == regular)
                        }
                        if step == 1 { precondition(actual == regular) }
                    }
                }
            }
        }
        precondition(SpeakerSnap.turn(from: 42, by: 2, toward: marks) == 45)
        precondition(SpeakerSnap.turn(from: 44, by: 2, toward: marks) == 45)
        precondition(SpeakerSnap.turn(from: 45, by: 2, toward: marks) == 47)
        precondition(SpeakerSnap.turn(from: 46, by: -2, toward: marks) == 45)
        precondition(SpeakerSnap.turn(from: 44, by: 2, toward: marks, leaving: 45) == 46)
        precondition(SpeakerSnap.turn(from: 42, by: 2, toward: [45,43]) == 43)
        precondition(SpeakerSnap.turn(from: 46, by: -2, toward: [43,45]) == 45)
        precondition(SpeakerSnap.drag(44, toward: marks, holding: nil) == 45)
        precondition(SpeakerSnap.drag(47, toward: marks, holding: 45) == 45)
        precondition(SpeakerSnap.drag(48, toward: marks, holding: 45) == nil)
        precondition(SpeakerSnap.drag(47, toward: [], holding: 45) == nil)
        let selection = OutputSelection(pid: 9, outputs: group)
        for enabled in [true, false] {
            var writes = [(Int, Int)]()
            let rows = try selection.adjust(.output(1), pid: 9, outputs: group, by: 2, snapping: enabled) {
                writes.append(($0, $1))
            }
            precondition(writes.count == 1 && writes[0] == (101, enabled ? 45 : 44))
            precondition(rows.dropFirst() == group.dropFirst())
            let feedback = VolumeFeedback(level: 46, muted: false, outputs: rows.connectedOutputs, target: .output(1),
                                          numbered: true, snapping: enabled)
            precondition(feedback.alignedLevel == (enabled ? 45 : nil))
        }
        print("OK: 204020 directional snap cases, ties, detent exit, receiver rounding, slider hysteresis and isolated writes")

        let neverWrite: (pid_t, Int, Int) throws -> Void = { _,_,_ in preconditionFailure("Unexpected write") }
        let firstRead = DispatchGroup()
        firstRead.enter()
        let delayed = VolumeSession(musicPID: { 9 }, read: { _ in
            precondition(firstRead.wait(timeout: .now() + 4) == .success)
            return group
        }, write: neverWrite)
        var frames: [VolumeFeedback] = []
        delayed.changed = { if let frame = $0 { frames.append(frame) } }
        func awaitFrame() async throws {
            let timeout = ContinuousClock.now.advanced(by: .seconds(3))
            while frames.isEmpty && ContinuousClock.now < timeout {
                try await Task.sleep(for: .milliseconds(5))
            }
            precondition(!frames.isEmpty, "Timed out waiting for a complete volume snapshot")
        }
        func turn(_ session: VolumeSession, _ volume: Int) {
            session.adjust(target: .master, delta: 2, reading: MusicReading(message: "", volume: volume),
                           numbered: true, snapping: true)
        }
        turn(delayed, 36)
        try await Task.sleep(for: .milliseconds(85))
        precondition(frames.isEmpty)
        for level in 37...54 { turn(delayed, level) }
        firstRead.leave()
        try await awaitFrame()
        precondition(frames.first?.level == 54 && frames.allSatisfy { $0.outputs == group.connectedOutputs })
        delayed.cancel()
        frames.removeAll()
        firstRead.enter()
        turn(delayed, 55)
        try await Task.sleep(for: .milliseconds(15))
        delayed.cancel()
        firstRead.leave()
        try await Task.sleep(for: .milliseconds(210))
        precondition(frames.isEmpty)
        let empty = VolumeSession(musicPID: { 9 }, read: { _ in [] }, write: neverWrite)
        empty.changed = { if let frame = $0 { frames.append(frame) } }
        turn(empty, 51)
        try await awaitFrame()
        precondition(frames.count == 1 && frames[0].outputs.isEmpty && frames[0].level == 51)
        empty.cancel()
        frames.removeAll()
        let failed = VolumeSession(musicPID: { 9 }, read: { _ in throw OutputSelection.Failure.changed }, write: neverWrite)
        failed.changed = { if let frame = $0 { frames.append(frame) } }
        turn(failed, 53)
        try await awaitFrame()
        precondition(frames.count == 1 && frames[0].notice != nil)
        failed.cancel()
        print("OK: full HUD first frame under delayed Music reads, latest burst level, cancellation, confirmed empty and failed reads")
    }
}
