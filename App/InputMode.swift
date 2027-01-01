import Foundation

enum InputMode: String, CaseIterable {
    case none, hid, mapped, combo
    static let key = "knobInputMode"
    var needsDevice: Bool { self == .hid || self == .mapped }

    static func initial(saved: String?, bound: Bool) -> Self {
        if let saved { return Self(rawValue: saved) ?? .none }
        // Carry forward a saved binding. Fresh installations are menu-only.
        return bound ? .hid : .none
    }
    func shouldStart(automatic: Bool, bound: Bool) -> Bool {
        self == .hid && automatic && bound
    }
    var title: String {
        switch self {
        case .none: return tr("Menu only", "无硬件")
        case .hid: return tr("HID knob", "HID 直读")
        case .mapped: return tr("Function keys", "功能键")
        case .combo: return tr("Shortcuts", "快捷键")
        }
    }
    var hint: String {
        switch self {
        case .none: return tr("Use the menu bar for Apple Music and AirPlay. No knob or Input Monitoring access required.",
                               "直接在菜单栏控制 Apple Music 和 AirPlay，无需旋钮或输入监控权限。")
        case .hid: return tr("Only the selected knob is captured. Input Monitoring is required. Option-number shortcuts are optional.",
                              "直读只接管选中的旋钮，需要输入监控权限。可单独关闭 ⌥ 加数字的音箱快捷键。")
        case .mapped: return tr("F16–F20 control Music on all keyboards.",
                                 "启用后，所有键盘的 F16–F20 都会控制「音乐」。")
        case .combo: return tr("Global shortcuts. Pause to edit.",
                                "快捷键全局生效，暂停后可编辑。")
        }
    }
    var action: String {
        switch self {
        case .none: return ""
        case .hid: return tr("Enable knob", "启用直读")
        case .mapped: return tr("Enable mapping", "启用映射")
        case .combo: return tr("Enable shortcuts", "启用快捷键")
        }
    }
}
