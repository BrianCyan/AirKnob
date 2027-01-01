import AppKit
import Sparkle

/// Compiled into an isolated accessory application by check.sh, never into AirKnob.
@main @MainActor final class FeedProbe: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = FeedProbe()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let expected = CommandLine.arguments[1]
        let updates = UpdateCenter.shared
        // Simulate an existing installation that had automatic downloads on.
        guard Bundle.main.bundleIdentifier?.hasPrefix("local.airknob.probe.") == true else { exit(6) }
        UserDefaults.standard.set(true, forKey: "SUAutomaticallyUpdate")
        guard let driver = updates.start(), driver.feedURL?.host == "127.0.0.1",
              driver.updateCheckInterval == 86400, !driver.allowsAutomaticUpdates,
              !driver.automaticallyDownloadsUpdates, !driver.automaticallyChecksForUpdates,
              !driver.sendsSystemProfile else { print("Unexpected Sparkle configuration"); exit(1) }
        updates.setAutomatic(true)
        guard driver.automaticallyChecksForUpdates, !driver.allowsAutomaticUpdates,
              !driver.automaticallyDownloadsUpdates else { exit(7) }
        updates.setAutomatic(false)
        guard !driver.automaticallyChecksForUpdates else { exit(8) }
        driver.checkForUpdatesInBackground()
        Task {
            for _ in 0..<150 {
                try? await Task.sleep(for: .milliseconds(40))
                if let version = updates.reminder {
                    guard expected == version && driver.canCheckForUpdates else {
                        print("Unexpected reminder", version); exit(2)
                    }
                    updates.standardUserDriverWillFinishUpdateSession()
                    guard updates.reminder == nil else { exit(3) }
                    print("OK: signed \(version) update selected, gentle reminder ready and cleared")
                    exit(0)
                }
                if !driver.sessionInProgress, driver.lastUpdateCheckDate != nil {
                    if expected == "reject" { print("OK: no reminder for invalid feed"); exit(0) }
                    print("Missing reminder for \(expected)"); exit(4)
                }
            }
            print("Timed out waiting for Sparkle")
            exit(5)
        }
    }
}
