import Foundation
import IOKit.hidsystem

enum PreferenceChecks {
    static func run() {
        precondition(MusicCommand.Access(status: 0) == .allowed)
        precondition(MusicCommand.Access(status: -1744) == .needsConsent)
        precondition(MusicCommand.Access(status: -1743) == .denied)
        precondition(MusicCommand.Access(status: -600) == .notRunning)
        precondition(MusicCommand.Access(status: -1712) == .unknown)
        precondition(KnobInput.Access(kIOHIDAccessTypeGranted) == .allowed)
        precondition(KnobInput.Access(kIOHIDAccessTypeDenied) == .denied)
        precondition(KnobInput.Access(kIOHIDAccessTypeUnknown) == .unknown)
        print("OK: independent Music and HID permission states, including unavailable targets")
        precondition(InputMode.initial(saved: nil, bound: false) == .none)
        precondition(InputMode.initial(saved: nil, bound: true) == .hid)
        precondition(InputMode.initial(saved: "unexpected", bound: true) == .none)
        for mode in InputMode.allCases {
            for bound in [true, false] {
                precondition(InputMode.initial(saved: mode.rawValue, bound: bound) == mode)
                for auto in [true, false] {
                    precondition(mode.shouldStart(automatic: auto, bound: bound) == (mode == .hid && auto && bound))
                }
            }
        }
        precondition(!InputMode.none.needsDevice && !InputMode.combo.needsDevice)
        precondition(KnobLanguage.system.usesChinese(preferred: ["zh-Hans-CN", "en-GB"]))
        precondition(!KnobLanguage.system.usesChinese(preferred: ["en-US", "zh-Hans-CN"]))
        precondition(KnobLanguage.chinese.usesChinese(preferred: ["de"]))
        precondition(!KnobLanguage.english.usesChinese(preferred: ["zh-Hant"]))
        let chinese = KnobLanguage.current == .chinese
        precondition(InputMode.none.title == (chinese ? "无硬件" : "Menu only"))
        precondition(Turn.left.label == (chinese ? "左转" : "Turn left"))
        print("OK: language switching, launch safety, menu-only mode and binding migration")

        let name = "AirKnob.Tests." + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        precondition(LaunchGuide.shouldPresent(defaults: store, bound: false, loginItem: false))
        precondition(!LaunchGuide.shouldPresent(defaults: store, bound: true, loginItem: false))
        precondition(!LaunchGuide.shouldPresent(defaults: store, bound: false, loginItem: true))
        store.set(InputMode.none.rawValue, forKey: InputMode.key)
        precondition(!LaunchGuide.shouldPresent(defaults: store, bound: false, loginItem: false))
        store.removeObject(forKey: InputMode.key)
        store.set(true, forKey: LaunchGuide.key)
        precondition(!LaunchGuide.shouldPresent(defaults: store, bound: false, loginItem: false))
        precondition(MusicCommand.Access.notRunning.buttonTitle == (chinese ? "打开「音乐」" : "Open Music"))
        precondition(MusicCommand.Access.needsConsent.buttonTitle == (chinese ? "连接" : "Connect"))
        precondition(MusicCommand.Access.denied.buttonTitle == (chinese ? "自动化…" : "Automation…"))
        precondition(KnobInput.Access.denied.hint.contains(chinese ? "重新添加" : "add it again"))
        precondition(KnobInput.Access.unknown.buttonTitle != KnobInput.Access.denied.buttonTitle)
        print("OK: first open, quiet relaunch, separate Music and Input Monitoring recovery")
        var lesson = KnobLesson()
        lesson.receive(.left)
        lesson.retry()
        precondition(lesson.sample == nil)
        lesson.receive(.right)
        lesson.receive(.left)
        precondition(lesson.sample == .right)
        lesson.confirm()
        lesson.receive(.right)
        precondition(lesson.duplicate && lesson.sample == nil)
        lesson.confirm()
        precondition(lesson.accepted.count == 1)
        precondition(KnobLayout(signals: lesson.accepted) == nil)
        for input: Turn in [.left, .press, .next, .previous] {
            lesson.receive(input)
            lesson.confirm()
        }
        precondition(lesson.complete && lesson.current == nil)
        lesson.receive(.left)
        precondition(lesson.sample == nil)
        let custom = KnobLayout(signals: lesson.accepted)!
        precondition(custom.action(for: .right) == .left && custom.action(for: .previous) == .next)
        for signal in Turn.allCases {
            precondition(custom.signal(for: custom.action(for: signal)) == signal)
        }
        precondition(KnobLayout.load(location: 22, defaults: store) == .standard)
        custom.save(location: 22, defaults: store)
        precondition(KnobLayout.load(location: 22, defaults: store) == custom)
        precondition(KnobLayout.load(location: 23, defaults: store) == .standard)
        precondition(KnobLayout.load(location: nil, defaults: store) == .standard)
        for bad in [[22,1,1,3,4,5], [22,1,3,4,5], [22,0,3,2,4,5], [22,-1,3,2,4,5]] {
            store.set(bad, forKey: KnobLayout.key)
            precondition(KnobLayout.load(location: 22, defaults: store) == .standard)
        }
        KnobLayout.clear(defaults: store)
        precondition(store.object(forKey: KnobLayout.key) == nil)
        print("OK: gesture confirmation, retry, duplicate rejection, isolation and safe fallback")
    }
}
