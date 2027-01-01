import Foundation

enum LaunchGuide {
    static let key = "hasOpenedAirKnob"

    // Login items and existing hardware setups should keep starting quietly.
    static func shouldPresent(defaults: UserDefaults, bound: Bool, loginItem: Bool) -> Bool {
        !defaults.bool(forKey: key) && !bound && !loginItem &&
            defaults.object(forKey: InputMode.key) == nil
    }
}

extension MusicCommand.Access {
    var buttonTitle: String {
        switch self {
        case .notRunning: return tr("Open Music", "打开「音乐」")
        case .denied: return tr("Automation…", "自动化…")
        case .allowed: return tr("Try Again", "重试")
        case .needsConsent, .unknown: return tr("Connect", "连接")
        }
    }
    var hint: String {
        switch self {
        case .notRunning: return tr("Open Music, then click Connect to get started.", "打开「音乐」后，点「连接」完成设置。")
        case .denied: return tr("In Privacy & Security → Automation, allow AirKnob to control Music.",
                                "请在「隐私与安全性 → 自动化」中允许 AirKnob 控制「音乐」。")
        default: return tr("Allow AirKnob to control playback and volume in Music.",
                           "允许 AirKnob 控制「音乐」的播放和音量。")
        }
    }
}

extension KnobInput.Access {
    var buttonTitle: String {
        self == .denied ? tr("Open Settings…", "打开系统设置…") : tr("Request Access", "请求授权")
    }
    var hint: String {
        if self == .denied {
            return tr("Turn on AirKnob in Input Monitoring. If it’s already on after an update, remove only AirKnob (−), add it again from Applications (+), then reopen it.",
                      "请在「输入监控」中开启 AirKnob。若更新后开关已开仍无效，请仅移除 AirKnob（−），从「应用程序」重新添加（+），再重新打开它。")
        }
        return tr("To read the selected knob, allow AirKnob in Privacy & Security → Input Monitoring. Reopen if prompted.",
                  "直读所选旋钮需要在「隐私与安全性 → 输入监控」中允许 AirKnob。请按系统提示重新打开应用。")
    }
}
