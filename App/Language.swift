import Foundation

enum KnobLanguage: String, CaseIterable {
    case system, english = "en", chinese = "zh-Hans"
    static let key = "knobLanguage"
    static var current: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }
    var title: String {
        switch self {
        case .system: return tr("System", "跟随系统")
        case .english: return "English"
        case .chinese: return "简体中文"
        }
    }
    func usesChinese(preferred: [String]) -> Bool {
        switch self {
        case .system: return preferred.first?.lowercased().hasPrefix("zh") == true
        case .chinese: return true
        case .english: return false
        }
    }
}

// UserDefaults supports reads from the AirPlay worker as well as the main thread.
func tr(_ en: String, _ zh: String) -> String {
    KnobLanguage.current.usesChinese(preferred: Locale.preferredLanguages) ? zh : en
}
