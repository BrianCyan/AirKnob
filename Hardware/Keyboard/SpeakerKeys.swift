import AppKit
import Carbon.HIToolbox

/// These are the only shortcuts reserved by direct HID mode. macOS delivers
/// a shortcut ID instead of typing a character into the focused application.
struct SpeakerChord {
    static let codes = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
        kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4,
        kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9
    ]
    static let modifiers = UInt32(optionKey)
    // Shared registrations can succeed even when an exclusive owner would
    // prevent delivery. Fail this whole set if macOS denies any one slot.
    static let options = UInt32(kEventHotKeyExclusive)
    private var held = Set<Int>()

    mutating func receive(index: Int, down: Bool) {
        guard Self.codes.indices.contains(index) else { return }
        if down { held.insert(index) } else { held.remove(index) }
    }

    mutating func target(flags: CGEventFlags) -> VolumeTarget {
        // A sleep or session switch can swallow the hotkey release. Never let
        // an old selection affect an unmodified turn or the next chord.
        guard flags.contains(.maskAlternate) else {
            held.removeAll()
            return .master
        }
        guard flags.intersection([.maskShift, .maskCommand, .maskControl]).isEmpty,
              let first = held.first else { return .needsNumber }
        let slot = first % 9
        return held.allSatisfy { $0 % 9 == slot } ? .output(slot + 1) : .multiple
    }
}

private let speakerSignature: OSType = 0x414B5350 // AKSP
private let speakerKeyHandler: EventHandlerUPP = { _, event, context in
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
    guard status == noErr, key.signature == speakerSignature else { return OSStatus(eventNotHandledErr) }
    let owner = Unmanaged<SpeakerKeys>.fromOpaque(context).takeUnretainedValue()
    owner.chord.receive(index: Int(key.id) - 1, down: GetEventKind(event) == UInt32(kEventHotKeyPressed))
    return noErr
}

/// Registered only while a bound knob is live. No keyboard listener, event tap,
/// synthetic typing, or access to the frontmost application is needed.
final class SpeakerKeys {
    fileprivate var chord = SpeakerChord()
    private var refs: [EventHotKeyRef] = []
    private var listener: EventHandlerRef?

    func target() -> VolumeTarget {
        chord.target(flags: CGEventSource.flagsState(.combinedSessionState))
    }

    func start() -> String? {
        stop()
        let target = GetEventDispatcherTarget()
        var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(target, speakerKeyHandler, 2, &events,
            Unmanaged.passUnretained(self).toOpaque(), &listener)
        guard status == noErr else {
            stop()
            return tr("Speaker shortcuts unavailable.", "无法启用音箱快捷键。")
        }
        for (index, code) in SpeakerChord.codes.enumerated() {
            let hotKey = EventHotKeyID(signature: speakerSignature, id: UInt32(index + 1))
            var ref: EventHotKeyRef?
            let result = RegisterEventHotKey(UInt32(code), SpeakerChord.modifiers, hotKey,
                                             target, SpeakerChord.options, &ref)
            guard result == noErr, let ref else {
                stop()
                let key = "⌥\(index % 9 + 1)"
                return tr("\(key) unavailable. Speaker shortcuts are off. Check for conflicts.",
                          "\(key) 不可用，音箱快捷键已停用，请检查按键冲突。")
            }
            refs.append(ref)
        }
        return nil
    }

    func stop() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        if let listener { RemoveEventHandler(listener) }
        listener = nil
        chord = SpeakerChord()
    }

    deinit { stop() }
}
