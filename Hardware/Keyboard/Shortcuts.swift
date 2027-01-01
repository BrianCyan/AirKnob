import AppKit
import Carbon.HIToolbox

extension Turn {
    // Default letter assignments are kept independent of user edits.
    var key: (String, Int) {
        switch self {
        case .left: return ("J", kVK_ANSI_J)
        case .press: return ("K", kVK_ANSI_K)
        case .right: return ("L", kVK_ANSI_L)
        case .previous: return ("U", kVK_ANSI_U)
        case .next: return ("O", kVK_ANSI_O)
        }
    }
    var shortcutLabel: String { ShortcutBindings.load()?[self].label ?? "—" }
    var functionKey: (String, Int) {
        switch self {
        case .left: return ("F18", kVK_F18)
        case .press: return ("F19", kVK_F19)
        case .right: return ("F20", kVK_F20)
        case .previous: return ("F16", kVK_F16)
        case .next: return ("F17", kVK_F17)
        }
    }
}

// Picker choices encode physical ANSI keys. AirKnob never records arbitrary key presses.
enum ShortcutModifiers: String, CaseIterable {
    case controlOptionShift = "⌃⌥⇧"
    case controlOptionCommand = "⌃⌥⌘"
    case controlShiftCommand = "⌃⇧⌘"
    case optionShiftCommand = "⌥⇧⌘"
    case all = "⌃⌥⇧⌘"

    var flags: UInt32 {
        switch self {
        case .controlOptionShift: return UInt32(controlKey | optionKey | shiftKey)
        case .controlOptionCommand: return UInt32(controlKey | optionKey | cmdKey)
        case .controlShiftCommand: return UInt32(controlKey | shiftKey | cmdKey)
        case .optionShiftCommand: return UInt32(optionKey | shiftKey | cmdKey)
        case .all: return UInt32(controlKey | optionKey | shiftKey | cmdKey)
        }
    }
}

struct ShortcutChord: Equatable {
    static let keys = [
        "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D, "E": kVK_ANSI_E,
        "F": kVK_ANSI_F, "G": kVK_ANSI_G, "H": kVK_ANSI_H, "I": kVK_ANSI_I, "J": kVK_ANSI_J,
        "K": kVK_ANSI_K, "L": kVK_ANSI_L, "M": kVK_ANSI_M, "N": kVK_ANSI_N, "O": kVK_ANSI_O,
        "P": kVK_ANSI_P, "Q": kVK_ANSI_Q, "R": kVK_ANSI_R, "S": kVK_ANSI_S, "T": kVK_ANSI_T,
        "U": kVK_ANSI_U, "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X, "Y": kVK_ANSI_Y,
        "Z": kVK_ANSI_Z
    ]
    let modifiers: ShortcutModifiers
    let letter: String
    let code: Int
    var label: String { modifiers.rawValue + letter }

    init?(modifiers: ShortcutModifiers, letter: String) {
        guard let code = Self.keys[letter] else { return nil }
        self.modifiers = modifiers
        self.letter = letter
        self.code = code
    }
}

/// A complete set of unique, supported shortcuts. Stored as one preference so an
/// interrupted edit can't leave a partially updated registration.
struct ShortcutBindings: Equatable {
    static let storageKey = "knob.shortcuts.v1"
    private let chords: [Turn: ShortcutChord]
    subscript(turn: Turn) -> ShortcutChord { chords[turn]! }

    static let defaults = ShortcutBindings(raw: Dictionary(uniqueKeysWithValues:
        Turn.allCases.map { (String($0.rawValue), ShortcutModifiers.controlOptionShift.rawValue + $0.key.0) }
    ))!

    var raw: [String: String] {
        Dictionary(uniqueKeysWithValues: chords.map { (String($0.key.rawValue), $0.value.label) })
    }

    init?(raw: [String: String]) {
        guard raw.count == Turn.allCases.count, Set(raw.values).count == raw.count else { return nil }
        var result = [Turn: ShortcutChord]()
        for turn in Turn.allCases {
            guard let label = raw[String(turn.rawValue)],
                  let mods = ShortcutModifiers(rawValue: String(label.dropLast())),
                  let chord = ShortcutChord(modifiers: mods, letter: String(label.suffix(1))) else { return nil }
            result[turn] = chord
        }
        chords = result
    }

    func replacing(_ turn: Turn, modifiers: ShortcutModifiers, letter: String) -> Self? {
        guard let chord = ShortcutChord(modifiers: modifiers, letter: letter) else { return nil }
        var values = raw
        values[String(turn.rawValue)] = chord.label
        return Self(raw: values)
    }

    static func load(from store: UserDefaults = .standard) -> Self? {
        guard let object = store.object(forKey: storageKey) else { return defaults }
        guard let values = object as? [String: String] else { return nil }
        return Self(raw: values)
    }

    func save(to store: UserDefaults = .standard) {
        store.set(raw, forKey: Self.storageKey)
    }
}

private let signature: OSType = 0x4D4B4E42 // MKNB
private let handler: EventHandlerUPP = { _, event, context in
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
    guard status == noErr, key.signature == signature, let action = Turn(rawValue: key.id)
        else { return OSStatus(eventNotHandledErr) }
    let receiver = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
    let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    let token = receiver.generation
    DispatchQueue.main.async {
        if token == receiver.generation { receiver.receive(action, down: down) }
    }
    return noErr
}

final class Shortcuts {
    private var refs: [EventHotKeyRef] = []
    private var listener: EventHandlerRef?
    var perform: ((Turn) -> Void)?
    fileprivate private(set) var generation: UInt64 = 0
    private var held = Set<Turn>()
    func receive(_ action: Turn, down: Bool) {
        // One action per press-release pair, without guessing from the timing.
        if down {
            if held.insert(action).inserted { perform?(action) }
        } else {
            held.remove(action)
        }
    }
    func start(bluetooth: Bool = false) -> String? {
        stop()
        // A damaged shortcut preference must not activate unexpected keys. The
        // separate F16–F20 compatibility mode never consults this preference.
        let custom = bluetooth ? nil : ShortcutBindings.load()
        guard bluetooth || custom != nil else {
            return tr("Invalid shortcuts. Restore defaults before enabling.",
                      "快捷键配置无效，请先恢复默认设置。")
        }
        var bindings = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let target = GetEventDispatcherTarget()
        let err = InstallEventHandler(target, handler, 2, &bindings,
            Unmanaged.passUnretained(self).toOpaque(), &listener)
        guard err == noErr else {
            stop()
            return tr("Couldn’t register shortcuts (\(err)).", "快捷键注册失败（\(err)）。")
        }
        for turn in Turn.allCases {
            let id = EventHotKeyID(signature: signature, id: turn.rawValue)
            var ref: EventHotKeyRef?
            let code = custom?[turn].code ?? turn.functionKey.1
            let flags = custom?[turn].modifiers.flags ?? 0
            let err = RegisterEventHotKey(UInt32(code), flags,
                                          id, target, 0, &ref)
            guard err == noErr, let ref else {
                stop()
                let key = custom?[turn].label ?? turn.functionKey.0
                return tr("Couldn’t register \(key) (\(err)). Check for a shortcut conflict.",
                          "\(key) 注册失败（\(err)），请检查快捷键冲突。")
            }
            refs.append(ref)
        }
        return nil
    }
    func stop() {
        generation &+= 1
        held.removeAll()
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        if let listener { RemoveEventHandler(listener) }
        listener = nil
    }
    deinit { stop() }
}
