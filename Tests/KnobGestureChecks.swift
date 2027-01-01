import AppKit
import Carbon.HIToolbox

enum KnobGestureChecks {
    static func run() throws {
        var taps = KnobGestures()
        precondition(taps.receive(.press, at: 0, doublePress: true).isEmpty)
        precondition(taps.expire(at: 0.1) == nil)
        precondition(taps.receive(.press, at: 0.19, doublePress: true) == [.showPanel])
        precondition(taps.expire(at: 1) == nil)
        precondition(taps.receive(.press, at: 2, doublePress: true).isEmpty)
        precondition(taps.expire(at: 3) == .control(.press))
        precondition(taps.expire(at: 4) == nil)
        precondition(taps.receive(.press, at: 5, doublePress: false) == [.control(.press)])
        precondition(taps.deadline == nil)
        // The main run loop can be busy when the second press arrives too late.
        _ = taps.receive(.press, at: 6, doublePress: true)
        precondition(taps.receive(.press, at: 7, doublePress: true) == [.control(.press)])
        precondition(taps.expire(at: 8) == .control(.press))
        for turn in [Turn.next, .previous] {
            _ = taps.receive(.press, at: 9, doublePress: true)
            precondition(taps.receive(turn, at: 9.1, doublePress: true) == [.control(turn)])
            precondition(taps.expire(at: 10) == nil)
        }
        _ = taps.receive(.press, at: 11, doublePress: true)
        taps.cancel()
        precondition(taps.expire(at: 12) == nil)
        for turn in [Turn.left, .right] {
            precondition(taps.receive(turn, at: 13, doublePress: true) == [.control(turn)])
        }

        let digits = [kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9]
        let pad = [kVK_ANSI_Keypad1,kVK_ANSI_Keypad2,kVK_ANSI_Keypad3,kVK_ANSI_Keypad4,kVK_ANSI_Keypad5,
                   kVK_ANSI_Keypad6,kVK_ANSI_Keypad7,kVK_ANSI_Keypad8,kVK_ANSI_Keypad9]
        precondition(SpeakerChord.codes == digits + pad && SpeakerChord.modifiers == UInt32(optionKey))
        precondition(SpeakerChord.options == UInt32(kEventHotKeyExclusive))
        var chord = SpeakerChord()
        precondition(chord.target(flags: []) == .master)
        precondition(chord.target(flags: .maskAlternate) == .needsNumber)
        for i in digits.indices {
            let other = (i + 1) % digits.count
            chord.receive(index: i, down: true)
            chord.receive(index: i, down: true)
            precondition(chord.target(flags: .maskAlternate) == .output(i + 1))
            precondition(chord.target(flags: [.maskAlternate, .maskControl]) == .needsNumber)
            chord.receive(index: i + 9, down: true)
            precondition(chord.target(flags: .maskAlternate) == .output(i + 1))
            chord.receive(index: i, down: false)
            precondition(chord.target(flags: [.maskAlternate, .maskNumericPad]) == .output(i + 1))
            chord.receive(index: other, down: true)
            precondition(chord.target(flags: .maskAlternate) == .multiple)
            chord.receive(index: other, down: false)
            chord.receive(index: i + 9, down: false)
            precondition(chord.target(flags: []) == .master)
        }
        chord.receive(index: -1, down: true)
        chord.receive(index: 18, down: true)
        precondition(chord.target(flags: .maskAlternate) == .needsNumber)
        chord.receive(index: 1, down: true)
        precondition(chord.target(flags: .maskAlternate) == .output(2))
        precondition(chord.target(flags: []) == .master)
        precondition(chord.target(flags: .maskAlternate) == .needsNumber)
        print("OK: single/double press, cancellation, hold-turn, Option number row and keypad")

        func row(_ id: Int, level: Int? = 40, selected: Bool = true, available: Bool = true) -> MusicOutput {
            MusicOutput(id: id, name: "Room", kind: "kAPH", selected: selected,
                        active: false, available: available, volume: level)
        }
        let outputs = [row(2, selected: false), row(12, available: false), row(50), row(40), row(9, level: nil)]
        let order = OutputSelection(pid: 18, outputs: outputs)
        precondition(order.ids == [50,40,9] && outputs.slot(of: outputs[2]) == 1 && outputs.slot(of: outputs[1]) == nil)
        let master = try order.route(.master, pid: 18, outputs: outputs)
        precondition(master == nil)
        var writes = [(Int,Int)]()
        let changed = try order.adjust(.output(2), pid: 18, outputs: outputs, by: 3) { writes.append(($0,$1)) }
        precondition(writes.count == 1 && writes[0] == (40,43))
        precondition(changed[3].volume == 43 && changed[2].volume == 40)
        for d in [-10, 10] {
            for level in 0...100 {
                let next = min(100, max(0, level + d))
                writes.removeAll()
                _ = try order.adjust(.output(1), pid: 18, outputs: [row(50, level: level)], by: d) {
                    writes.append(($0,$1))
                }
                precondition(level == next ? writes.isEmpty : writes.count == 1 && writes[0] == (50,next))
            }
        }
        let blocked: [(VolumeTarget, pid_t, [MusicOutput])] = [
            (.output(1), 19, outputs), (.output(1), 18, [row(40)]), (.output(1), 18, [row(50, available: false)]),
            (.output(2), 18, [row(50),row(99)]), (.output(2),18,[row(50),row(40,selected:false)]),
            (.output(0), 18, outputs), (.output(3),18,outputs), (.output(7),18,outputs), (.multiple,18,outputs),
            (.needsNumber,18,outputs)
        ]
        for (target, pid, rows) in blocked {
            do {
                _ = try order.adjust(target, pid: pid, outputs: rows, by: 2) { _,_ in fatalError("Unsafe write") }
                preconditionFailure("Invalid route accepted")
            } catch is OutputSelection.Failure {}
        }
        print("OK: matching HUD order, isolated speaker writes, bounds, missing/fixed outputs and group changes")
    }
}
