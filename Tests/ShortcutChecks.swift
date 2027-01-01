import Foundation

enum ShortcutChecks {
    // Use an isolated suite. Never reserve a global hotkey during a test.
    static func run() {
        let name = "AirKnob.ShortcutChecks." + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        let original = ShortcutBindings.defaults
        precondition(ShortcutBindings.load(from: store) == original)
        precondition(Turn.allCases.map { original[$0].label } ==
                     ["⌃⌥⇧J", "⌃⌥⇧K", "⌃⌥⇧L", "⌃⌥⇧U", "⌃⌥⇧O"])
        precondition(Turn.allCases.allSatisfy { original[$0].code == $0.key.1 })
        precondition(Set(ShortcutChord.keys.values).count == 26)
        precondition(Set(ShortcutModifiers.allCases.map(\.flags)).count == 5)
        for modifiers in ShortcutModifiers.allCases {
            precondition(modifiers.flags.nonzeroBitCount >= 3)
            for letter in ShortcutChord.keys.keys {
                let changed = original.replacing(.left, modifiers: modifiers, letter: letter)
                if modifiers == .controlOptionShift, ["K", "L", "U", "O"].contains(letter) {
                    precondition(changed == nil)
                    continue
                }
                guard let changed else { preconditionFailure("Allowed key rejected") }
                changed.save(to: store)
                precondition(ShortcutBindings.load(from: store) == changed)
                precondition(changed[.left].modifiers == modifiers && changed[.left].letter == letter)
                precondition(changed[.press] == original[.press])
            }
        }
        for key in ["", "A", "⌘A", "⌃⌥⇧", "⌃⌥⇧1", "⌃⌥⇧F16", "⌃⌥⇧K", "⌃⌥⇧aa"] {
            var values = original.raw
            values["1"] = key
            store.set(values, forKey: ShortcutBindings.storageKey)
            precondition(ShortcutBindings.load(from: store) == nil)
        }
        var missing = original.raw
        missing["2"] = nil
        precondition(ShortcutBindings(raw: missing) == nil)
        missing["99"] = "⌃⌥⇧X"
        precondition(ShortcutBindings(raw: missing) == nil)
        store.set(false, forKey: ShortcutBindings.storageKey)
        precondition(ShortcutBindings.load(from: store) == nil)
        original.save(to: store)
        precondition(ShortcutBindings.load(from: store) == original)
        print("OK: 130 shortcut choices, duplicate rejection, malformed settings, persistence and defaults")
    }
}
