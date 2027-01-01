import Foundation

enum OutputEditChecks {
    private enum SimulatedError: Error { case timeout }

    // Hold the fake receiver until the main actor explicitly releases it.
    @MainActor private final class Receiver {
        var started = [Int]()
        var returned = 0
        var reply: CheckedContinuation<[MusicOutput], Never>?

        func perform(_ edit: OutputEdit) async -> [MusicOutput] {
            precondition(reply == nil, "Two edits ran concurrently")
            started.append(edit.output.id)
            let rows: [MusicOutput] = await withCheckedContinuation { reply = $0 }
            returned += 1
            return rows
        }

        func respond(_ rows: [MusicOutput]) {
            let continuation = reply!
            reply = nil
            continuation.resume(returning: rows)
        }
    }

    @MainActor private static func until(_ ready: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while !ready() {
            precondition(ContinuousClock.now < deadline, "Timed out waiting for a simulated output edit")
            await Task.yield()
        }
    }

    @MainActor static func run() async throws {
        func speaker(_ id: Int, _ on: Bool, available: Bool = true, name: String = "Room") -> MusicOutput {
            MusicOutput(id: id, name: name, kind: "kAPH", selected: on, active: false,
                        available: available, volume: on ? 40 : nil)
        }
        let a = speaker(1, true), b = speaker(2, false), connected = speaker(2, true)
        let start = [a, b], both = [a, connected], end = [connected, speaker(1, false)]
        let add = OutputEdit(pid: 8, output: b, change: .select(true))
        let remove = OutputEdit(pid: 8, output: a, change: .select(false))
        let neverWrite: (OutputEdit) -> Void = { _ in preconditionFailure("Unexpected speaker write") }
        for (edit, rows) in [(remove, start), (add, [a, speaker(2, false, available: false)]),
                             (add, [a, speaker(2, false, name: "Other")]), (add, [a, speaker(3, false)]),
                             (OutputEdit(pid: 8, output: a, change: .volume(-1)), start),
                             (OutputEdit(pid: 8, output: a, change: .volume(101)), start),
                             (OutputEdit(pid: 8, output: b, change: .volume(10)), start)] {
            do {
                _ = try await edit.run(read: { _ in rows }, write: neverWrite, delays: [.zero])
                preconditionFailure("Accepted an invalid edit")
            } catch is AirPlay.Failure {}
        }
        let unchanged = try await add.run(read: { _ in both }, write: neverWrite, delays: [.zero])
        precondition(unchanged == both)
        var reads: [[MusicOutput]?] = [start, nil, start, both, both, end]
        var writes = [OutputEdit.Change]()
        let read: (pid_t) throws -> [MusicOutput] = { pid in
            precondition(pid == 8 && !Thread.isMainThread)
            guard let snapshot = reads.removeFirst() else { throw SimulatedError.timeout }
            return snapshot
        }
        let added = try await add.run(read: read, write: {
            writes.append($0.change)
            throw SimulatedError.timeout // Music applied it despite timing out.
        }, delays: [.zero, .zero, .zero])
        let removed = try await remove.run(read: read, write: { writes.append($0.change) }, delays: [.zero])
        precondition(added == both && removed == end && reads.isEmpty)
        precondition(writes == [.select(true), .select(false)])
        do {
            _ = try await add.run(read: { _ in start }, write: {
                writes.append($0.change)
                throw SimulatedError.timeout
            }, delays: [.zero, .zero])
            preconditionFailure("Reported an unconfirmed change")
        } catch SimulatedError.timeout {}
        precondition(writes.count == 3)
        reads = [both, end]
        do {
            let volume = OutputEdit(pid: 8, output: a, change: .volume(100))
            _ = try await volume.run(read: read, write: { writes.append($0.change) }, delays: [.zero])
            preconditionFailure("Accepted volume confirmation from a disconnected output")
        } catch is AirPlay.Failure {}
        precondition(writes.last == .volume(100) && reads.isEmpty)

        let receiver = Receiver()
        let queue = OutputEdits(perform: { await receiver.perform($0) })
        queue.enqueue(add)
        queue.enqueue(add)
        queue.enqueue(remove)
        await until { receiver.reply != nil }
        precondition(receiver.started == [2] && queue.pending.map(\.output.id) == [2, 1])
        receiver.respond(both)
        await until { receiver.reply != nil }
        precondition(receiver.started == [2, 1] && queue.cache.recent(pid: 8) == both)
        receiver.respond(end)
        await until { !queue.busy }
        precondition(queue.completed == 2 && queue.cache.recent(pid: 8) == end)

        for level in [25, 30, 35] {
            queue.enqueue(OutputEdit(pid: 8, output: a, change: .volume(level)))
        }
        await until { receiver.reply != nil }
        precondition(queue.pending.map(\.change) == [.volume(25), .volume(35)])
        receiver.respond(start)
        await until { receiver.reply != nil }
        receiver.respond(start)
        await until { !queue.busy }

        queue.enqueue(add)
        await until { receiver.reply != nil }
        queue.reset()
        receiver.respond(both)
        await until { receiver.returned == 5 }
        await Task.yield()
        precondition(!queue.busy && queue.last == nil && queue.cache.recent(pid: 8).isEmpty)
        print("OK: off-main AirPlay edits, late confirmation, timeout, safety, serialized taps and reset")
    }
}
