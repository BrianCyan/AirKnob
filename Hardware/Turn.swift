/// The five gestures shared by HID adapters, shortcuts, and Music.
enum Turn: UInt32, CaseIterable {
    case left = 1, press, right, previous, next
    var commandLabel: String {
        switch self {
        case .left: return tr("Volume −", "音量 −")
        case .right: return tr("Volume +", "音量 +")
        case .press: return tr("Play / Pause", "播放 / 暂停")
        case .previous: return tr("Previous", "上一首")
        case .next: return tr("Next", "下一首")
        }
    }
    var label: String {
        switch self {
        case .left: return tr("Turn left", "左转")
        case .press: return tr("Press", "按下")
        case .right: return tr("Turn right", "右转")
        case .previous: return tr("Hold + left", "按住左转")
        case .next: return tr("Hold + right", "按住右转")
        }
    }
    var symbol: String {
        switch self {
        case .left: return "arrow.counterclockwise"
        case .press: return "button.programmable"
        case .right: return "arrow.clockwise"
        case .previous: return "backward.end.fill"
        case .next: return "forward.end.fill"
        }
    }
}
