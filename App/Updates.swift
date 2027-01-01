import SwiftUI
import Sparkle
import Combine

/// The same Sparkle controller handles scheduled checks, the menu reminder
/// and manual checks. No second timer or independent update installer.
@MainActor final class UpdateCenter: NSObject, ObservableObject, SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
    static let shared = UpdateCenter()
    private var controller: SPUStandardUpdaterController?
    @Published private(set) var automatic = false
    @Published private(set) var canCheck = false
    @Published private(set) var preflighting = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var reminder: String?
    @Published private(set) var status: Status?
    private var statusTimeout: Task<Void, Never>?

    enum Status {
        case unpublished, unavailable, offline
        var text: String {
            switch self {
            case .unpublished: return tr("No releases yet.", "暂时没有已发布的版本。")
            case .unavailable: return tr("Updates are unavailable in this build.", "此版本无法启动更新服务。")
            case .offline: return tr("Couldn’t reach GitHub. Try again later.", "暂时无法连接 GitHub，请稍后重试。")
            }
        }
    }

    @discardableResult
    func start() -> SPUUpdater? {
        if let controller { return controller.updater }
        let driver = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        let updater = driver.updater
        do { try updater.start() }
        catch { status = .unavailable; return nil }
        controller = driver
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
        return updater
    }

    func setAutomatic(_ on: Bool) {
        controller?.updater.automaticallyChecksForUpdates = on
    }

    private func showBriefly(_ result: Status) {
        statusTimeout?.cancel()
        status = result
        statusTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.status = nil
        }
    }

    func check() {
        guard let updater = controller?.updater, updater.canCheckForUpdates, !preflighting else { return }
        status = nil
        // A gentle reminder already has a verified update waiting to be shown.
        guard !updater.sessionInProgress, reminder == nil,
              let url = updater.feedURL, url.host == "github.com" else {
            updater.checkForUpdates()
            return
        }
        // Before the first GitHub Release the stable attachment URL is a 404.
        // A manual check should distinguish that from "you're up to date".
        preflighting = true
        Task {
            defer { preflighting = false }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.httpMethod = "HEAD"
            request.httpShouldHandleCookies = false
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                if (response as? HTTPURLResponse)?.statusCode == 404 {
                    showBriefly(.unpublished)
                    return
                }
            } catch {
                showBriefly(.offline)
                return
            }
            if updater.canCheckForUpdates { updater.checkForUpdates() }
        }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                             andInImmediateFocus immediateFocus: Bool) -> Bool {
        update.isCriticalUpdate
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                  state: SPUUserUpdateState) {
        status = nil
        reminder = handleShowingUpdate ? nil : update.displayVersionString
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        reminder = nil
    }

    func standardUserDriverWillFinishUpdateSession() { reminder = nil }
}

struct UpdateReminder: View {
    @ObservedObject private var updates = UpdateCenter.shared
    let closePanel: () -> Void

    var body: some View {
        if let version = updates.reminder {
            let title = tr("AirKnob \(version) available", "AirKnob \(version) 可用")
            Button {
                closePanel()
                NSApp.activate()
                updates.check()
            } label: {
                Circle().fill(.blue).frame(width: 8, height: 8)
                    .frame(width: 22, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(title).accessibilityLabel(title)
            .disabled(!updates.canCheck)
        }
    }
}

struct UpdateFooter: View {
    @ObservedObject private var updates = UpdateCenter.shared
    let version: String

    private var lastCheck: String {
        guard let date = updates.lastCheck else { return tr("Not checked yet", "尚未检查") }
        let format = DateFormatter()
        format.locale = KnobLanguage.current.usesChinese(preferred: Locale.preferredLanguages)
            ? Locale(identifier: "zh_Hans") : Locale(identifier: "en")
        format.doesRelativeDateFormatting = true
        format.dateStyle = .short
        format.timeStyle = .short
        return tr("Last checked ", "上次检查 ") + format.string(from: date)
    }

    private var buttonTitle: String {
        if let available = updates.reminder { return tr("Update to \(available)…", "更新至 \(available)…") }
        return tr("Check for Updates", "检查更新")
    }

    var body: some View {
        let automaticTitle = tr("Check Automatically", "自动检查更新")
        HStack(spacing: 10) {
            Text(updates.status?.text ?? tr("Version \(version)", "版本 \(version)"))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .help("AirKnob \(version) · " + lastCheck)
            Spacer(minLength: 0)
            if updates.preflighting { ProgressView().controlSize(.small) }
            Button(buttonTitle) { updates.check() }
                .fixedSize()
                .disabled(!updates.canCheck || updates.preflighting)
                .contextMenu {
                    Toggle(automaticTitle, isOn: Binding(get: { updates.automatic }, set: updates.setAutomatic))
                }
                .accessibilityAction(named: Text(updates.automatic
                    ? tr("Turn off automatic checks", "关闭自动检查更新")
                    : tr("Turn on automatic checks", "开启自动检查更新"))) {
                    updates.setAutomatic(!updates.automatic)
                }
                .help(lastCheck + tr("\nRight-click to change automatic checks.", "\n右键可设置自动检查更新。"))
        }
    }
}
