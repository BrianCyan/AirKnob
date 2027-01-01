import SwiftUI
import Combine

/// Own the status item so a hardware gesture and a pointer click can present
/// the same native panel without simulating a click or requesting Accessibility.
@MainActor final class MenuController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    lazy var model = Model()
    private var item: NSStatusItem?
    private let panel = FloatingPanel(.menu)
    private let initialOutputs = AirPlaySync()
    private lazy var hud = VolumeHUDController()
    private var observers: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        UpdateCenter.shared.start()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        item.autosaveName = "AirKnob"
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: .leftMouseDown)
        panel.delegate = self
        model.showPanel = { [weak self] in self?.present() }
        model.$reading.removeDuplicates().sink { [weak button] reading in
            let image = reading.menuImage
            button?.image = image
            button?.setAccessibilityLabel(image.accessibilityDescription ?? "AirKnob")
        }.store(in: &observers)
        // One read when Music connects, without polling while the menu is closed.
        model.$reading.map { $0.volume != nil }.removeDuplicates().sink { [weak self] connected in
            guard let self else { return }
            self.initialOutputs.cancel()
            self.model.outputEdits.reset()
            guard connected, !self.panel.isVisible,
                  let pid = MusicCommand.runningMusic?.processIdentifier else { return }
            self.initialOutputs.request(pid, volumeChanged: false) { [weak self] result in
                guard let self, !self.panel.isVisible, case .success(let rows) = result,
                      MusicCommand.runningMusic?.processIdentifier == pid else { return }
                self.model.outputEdits.cache.remember(rows, pid: pid)
            }
        }.store(in: &observers)
        model.$feedback.removeDuplicates().sink { [weak self] state in
            guard let self else { return }
            guard let state, self.model.showHUD, !self.panel.isVisible, let button = self.item?.button else {
                self.hud.hide()
                return
            }
            self.hud.present(state, under: button)
        }.store(in: &observers)

        let defaults = UserDefaults.standard
        if LaunchGuide.shouldPresent(defaults: defaults, bound: model.binding != nil,
                                     loginItem: LoginItem.status == .enabled) {
            // Wait for AppKit to position the menu extra. Opening this panel is passive.
            DispatchQueue.main.async { [weak self] in
                self?.present()
                if self?.panel.isVisible == true { defaults.set(true, forKey: LaunchGuide.key) }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        present()
        return false
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        if panel.isVisible && NSApp.currentEvent?.clickCount != 2 {
            dismiss()
        } else {
            present()
        }
    }

    func present() {
        guard let button = item?.button, !panel.isVisible else { return }
        hud.hide(immediately: true)
        initialOutputs.cancel()
        model.refresh()
        let content = KnobPanel(model: model, closePanel: { [weak self] in self?.dismiss() })
            .fixedSize(horizontal: true, vertical: true)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
                guard let self, self.panel.isVisible else { return }
                self.panel.position(size)
            }
        let host = NSHostingController(rootView: content)
        host.sizingOptions = []
        let frame = button.window?.screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 350, height: 720)
        panel.present(host, size: host.sizeThatFits(in: frame.size), under: button)
        button.highlight(true)
    }

    private func dismiss() {
        item?.button?.highlight(false)
        model.volumeSession.menuOrder = nil
        panel.hide()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.panel.isKeyWindow else { return }
            self.dismiss()
        }
    }
}
