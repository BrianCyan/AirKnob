import Foundation
import ServiceManagement
import os

// macOS is the source of truth. Never re-register a login item disabled in System Settings.
enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            if service.status == .notRegistered || service.status == .notFound { try service.register() }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }

    static func commandLine() {
        let args = CommandLine.arguments.dropFirst()
        guard args.count == 1, let action = args.first else { return }
        if ["--permission-status", "--check-airplay", "--check-player"].contains(action) {
            let pid = MusicCommand.runningMusic?.processIdentifier
            let access = checkMusicAccess(pid)
            if action == "--permission-status" {
                print("Music Automation: \(access.rawValue)")
                print("Input Monitoring: \(KnobInput.access.rawValue)")
                exit(0)
            }
            // Exercise the actual decoder without changing speakers, launching
            // Music, prompting for access, or printing names and identifiers.
            guard access == .allowed, let pid, MusicCommand.runningMusic?.processIdentifier == pid else {
                print(tr("Open Music and connect it to AirKnob first.", "请先打开「音乐」并在 AirKnob 中连接。"))
                exit(2)
            }
            if action == "--check-player" {
                var player = NowPlaying()
                player.refresh()
                // Only indicate which controls are available, never the track or its state.
                print("Track available: \(player.song != nil)")
                print("Favorites available: \(player.favorite != nil)")
                print("Shuffle available: \(player.shuffle != nil)")
                exit(player.shuffle != nil || player.song != nil ? 0 : 1)
            }
            do {
                let outputs = try AirPlay.snapshot(pid: pid)
                let count = outputs.connectedOutputs.count
                let adjustable = AirPlay.adjustableIDs(outputs).count
                print(tr("AirPlay outputs \(outputs.count), connected \(count), adjustable \(adjustable)",
                         "AirPlay 输出 \(outputs.count) 台，已连接 \(count) 台，可调音量 \(adjustable) 台"))
                exit(0)
            } catch {
                print((error as? AirPlay.Failure)?.message ?? tr("Music didn’t respond.", "「音乐」未响应。"))
                exit(1)
            }
        }
        guard action == "--enable-login" || action == "--login-status" else { return }
        if action == "--enable-login" {
            do { try setEnabled(true) }
            catch {
                print(tr("Unable to register login item", "无法注册登录项"), (error as NSError).code)
                exit(1)
            }
        }
        switch status {
        case .enabled: print(tr("Open at login enabled", "登录时启动已开启"))
        case .requiresApproval: print(tr("Allow AirKnob in Login Items", "请在登录项中允许 AirKnob"))
        case .notRegistered: print(tr("Open at login disabled", "登录时启动已关闭"))
        case .notFound: print(tr("AirKnob login item not found", "找不到 AirKnob 登录项"))
        @unknown default: print(tr("Unknown login item status", "无法确定登录项状态"))
        }
        let bound = KnobDevice.boundLocation != nil
        let mode = InputMode.initial(saved: UserDefaults.standard.string(forKey: InputMode.key), bound: bound)
        print(mode.shouldStart(automatic: TakeoverPreference.enabled, bound: bound)
              ? tr("Automatic HID connection enabled", "已开启 HID 自动接管")
              : tr("Automatic HID connection disabled", "未开启 HID 自动接管"))
        exit(status == .enabled ? 0 : 2)
    }

    // Only the short-lived diagnostic process waits. Bound a stalled Apple Event
    // check, and never treat a timeout as either consent or denial.
    private static func checkMusicAccess(_ pid: pid_t?) -> MusicCommand.Access {
        guard let pid else { return .notRunning }
        let result = OSAllocatedUnfairLock(initialState: MusicCommand.Access.unknown)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            let access = MusicCommand.access(pid)
            result.withLock { $0 = access }
            done.signal()
        }
        guard done.wait(timeout: .now() + 6) == .success else { return .unknown }
        return result.withLock { $0 }
    }
}

enum TakeoverPreference {
    static let key = "autoTakeover"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}
