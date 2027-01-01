import SwiftUI

@MainActor final class Model: ObservableObject {
    @Published var language = KnobLanguage.current {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: KnobLanguage.key)
            problem = nil
            reading = MusicReading(message: musicAccess.hint)
            refresh()
        }
    }
    @Published var step = min(10, max(1, UserDefaults.standard.object(forKey: "step") as? Int ?? 3)) {
        didSet { UserDefaults.standard.set(step, forKey: "step") }
    }
    @Published var pressPlays = UserDefaults.standard.object(forKey: "pressPlays") as? Bool ?? true {
        didSet { UserDefaults.standard.set(pressPlays, forKey: "pressPlays") }
    }
    @Published var doublePress = UserDefaults.standard.object(forKey: "doublePressPanel") as? Bool ?? true {
        didSet { UserDefaults.standard.set(doublePress, forKey: "doublePressPanel"); cancelPress() }
    }
    @Published var showHUD = UserDefaults.standard.object(forKey: "volumeHUD") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showHUD, forKey: "volumeHUD"); volumeSession.cancel() }
    }
    @Published var numberKeys = UserDefaults.standard.object(forKey: "numberedOutputs") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(numberKeys, forKey: "numberedOutputs")
            volumeSession.cancel()
            refreshSpeakerKeys()
        }
    }
    @Published var snapping = UserDefaults.standard.object(forKey: "speakerSnapping") as? Bool ?? true {
        didSet { UserDefaults.standard.set(snapping, forKey: "speakerSnapping"); volumeSession.cancel() }
    }
    @Published private(set) var speakerKeyIssue: String?
    var speakerKeysActive: Bool {
        mode == .hid && connected && numberKeys && lesson == nil && speakerKeyIssue == nil
    }
    @Published private(set) var feedback: VolumeFeedback?
    let volumeSession = VolumeSession()
    let outputEdits = OutputEdits(history: RecentOutputGroup())
    var showPanel: (() -> Void)?
    private var gestures = KnobGestures()
    private var pressTask: Task<Void, Never>?
    @Published private(set) var reading = MusicReading(message: MusicCommand.Access.unknown.hint)
    @Published private(set) var musicAccess: MusicCommand.Access = .unknown
    @Published private(set) var openingMusic = false
    @Published private var launchFailed = false
    var status: String {
        launchFailed ? tr("Couldn’t open Music. Open it from Applications, then try again.",
                          "无法打开「音乐」。请从「应用程序」打开，再试一次。") : reading.message
    }
    var musicButtonTitle: String { openingMusic ? tr("Opening…", "正在打开…") : musicAccess.buttonTitle }
    @Published var showNowPlaying = UserDefaults.standard.bool(forKey: "showNowPlaying") {
        didSet {
            UserDefaults.standard.set(showNowPlaying, forKey: "showNowPlaying")
            if !showNowPlaying { reading.nowPlaying = "" }
            refresh()
        }
    }
    @Published private(set) var problem: String?
    @Published private(set) var lastAction: Turn?
    @Published private(set) var eventCount = 0
    @Published private(set) var received: [Turn:Int] = [:]
    @Published private(set) var mode = InputMode.initial(
        saved: UserDefaults.standard.string(forKey: InputMode.key), bound: KnobDevice.boundLocation != nil)
    @Published private(set) var autoTakeover = TakeoverPreference.enabled
    @Published private(set) var active = false
    @Published private(set) var awaiting = false
    @Published private(set) var inputAccess: KnobInput.Access = .unknown
    @Published private(set) var connected = false
    @Published private(set) var candidates: [KnobDevice] = []
    @Published private(set) var binding = KnobDevice.boundLocation
    @Published private(set) var layout = KnobLayout.load(location: KnobDevice.boundLocation)
    @Published private(set) var lesson: KnobLesson?
    private var lessonTimeout: Timer?
    private var input: KnobInput?
    private let connectionEvents = KnobConnection()
    private let keys = Shortcuts()
    private let speakerKeys = SpeakerKeys()
    private var map: KnobMapping?
    private var timer: Timer?
    private var volumeTimer: Timer?
    private var checkingAccess = false
    private var termination: NSObjectProtocol?

    init() {
        volumeSession.changed = { [weak self] in self?.feedback = $0 }
        keys.perform = { [weak self] action in
            guard let self, self.active, self.connected, self.mode == .combo || self.mode == .mapped else { return }
            self.send(action, received: true)
        }
        termination = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.volumeTimer?.invalidate()
                    self?.restore()
                }
            }
        refresh()
        let updates = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        updates.tolerance = 0.25
        volumeTimer = updates
        if mode.shouldStart(automatic: autoTakeover, bound: binding != nil) { start(requestAccess: false) }
    }

    private func cancelPress() {
        pressTask?.cancel()
        pressTask = nil
        gestures.cancel()
    }

    private func refreshSpeakerKeys() {
        if active && mode == .hid && connected && numberKeys && lesson == nil {
            speakerKeyIssue = speakerKeys.start()
        } else {
            speakerKeys.stop()
            speakerKeyIssue = nil
        }
    }

    private func handleKnob(_ action: Turn) {
        eventCount += 1
        lastAction = action
        received[action, default: 0] += 1
        pressTask?.cancel()
        pressTask = nil
        let now = ProcessInfo.processInfo.systemUptime
        let target: VolumeTarget = numberKeys && (action == .left || action == .right)
            ? speakerKeys.target() : .master
        for event in gestures.receive(action, at: now, doublePress: doublePress) {
            switch event {
            case .showPanel:
                volumeSession.cancel()
                showPanel?()
            case .control(let turn):
                guard turn == .left || turn == .right else { send(turn); continue }
                if target == .master {
                    perform(MusicCommand.from(turn, step: step, pressPlays: pressPlays), startingTurn: true)
                    guard showHUD else { continue }
                } else if reading.volume == nil {
                    // A device command cannot be routed until Music is available.
                    showPanel?()
                    continue
                }
                volumeSession.adjust(target: target, delta: turn == .right ? step : -step,
                                     reading: reading, numbered: speakerKeysActive, snapping: snapping)
                if target != .master, feedback?.notice == nil { read() }
            }
        }
        guard let deadline = gestures.deadline else { return }
        pressTask = Task { [weak self] in
            let remaining = max(0, deadline - ProcessInfo.processInfo.systemUptime)
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            guard let self, self.active, self.mode == .hid, self.connected, self.input?.isLive == true,
                  self.lesson == nil, self.gestures.expire(at: deadline) != nil else { return }
            self.send(.press)
        }
    }

    func send(_ action: Turn, received: Bool = false) {
        if received {
            eventCount += 1
            lastAction = action
            self.received[action, default: 0] += 1
        }
        perform(MusicCommand.from(action, step: step, pressPlays: pressPlays))
    }
    func perform(_ command: MusicCommand, startingTurn: Bool = false) {
        // After an identity change, a hardware input must not trigger an
        // authorization dialog or run a queued command after consent.
        if command != .read, reading.volume == nil {
            showPanel?()
            return
        }
        let update = command.execute(includeTrack: showNowPlaying, previous: reading)
        if reading != update { reading = update }
        if !startingTurn { volumeSession.updateReading(update) }
    }
    func read() { perform(.read) }
    func requestKnobAccess() {
        guard mode == .hid, active, awaiting else { return }
        if KnobInput.access == .denied {
            openPrivacyPane("ListenEvent")
        } else {
            KnobInput.ask()
        }
        poll()
    }

    func connectMusic() {
        guard !openingMusic else { return }
        // Opening Music is distinct from asking macOS to control it. Even a stale
        // Open button cannot submit the user's consent request.
        if musicAccess == .notRunning || MusicCommand.runningMusic == nil {
            openMusic()
        } else if musicAccess == .denied {
            openPrivacyPane("Automation")
        } else {
            read()
            refresh()
        }
    }

    private func openMusic() {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.Music") else {
            launchFailed = true
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        launchFailed = false
        openingMusic = true
        Task {
            defer { openingMusic = false }
            do {
                _ = try await workspace.openApplication(at: url, configuration: config)
                refresh()
            } catch {
                launchFailed = true
            }
        }
    }

    private func openPrivacyPane(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    func refresh() {
        guard !checkingAccess, !outputEdits.busy else { return }
        guard let pid = MusicCommand.runningMusic?.processIdentifier else {
            if musicAccess != .notRunning { musicAccess = .notRunning }
            if reading.volume != nil || reading.message != musicAccess.hint {
                reading = MusicReading(message: musicAccess.hint)
                volumeSession.cancel()
            }
            return
        }
        if launchFailed { launchFailed = false }
        checkingAccess = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let access = MusicCommand.access(pid)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.checkingAccess = false
                guard !self.outputEdits.busy, MusicCommand.runningMusic?.processIdentifier == pid else { return }
                if self.musicAccess != access { self.musicAccess = access }
                if access == .allowed { self.read() }
                else {
                    let message = access.hint
                    if self.reading.volume != nil || self.reading.message != message {
                        self.reading = MusicReading(message: message)
                        self.volumeSession.cancel()
                    }
                }
            }
        }
    }

    var pressLabel: String { pressPlays ? tr("Play / Pause", "播放 / 暂停") : tr("Mute / Unmute", "静音 / 恢复") }
    private var mismatch: String {
        tr("Can't identify this knob safely. Disconnect duplicates, then select it again.",
           "无法唯一识别这颗旋钮。请断开冲突设备后重新选择。")
    }
    var connection: String {
        if mode == .none { return mode.title }
        if mode.needsDevice && binding == nil { return tr("Select a knob in Settings", "请在设置中选择旋钮") }
        guard active else { return tr("Paused", "已暂停") }
        if awaiting { return tr("Needs access", "等待授权") }
        if !connected { return tr("Waiting for knob", "等待旋钮连接") }
        switch mode {
        case .none: return mode.title
        case .hid: return tr("Knob connected", "HID 直读中")
        case .mapped: return tr("Mapping enabled", "功能键已启用")
        case .combo: return tr("Shortcuts enabled", "快捷键已启用")
        }
    }
    var toggleText: String {
        if active { return awaiting ? tr("Cancel", "取消等待") : tr("Pause", "暂停接管") }
        if mode.needsDevice && binding == nil { return tr("Select knob", "选择旋钮") }
        return mode.action
    }
    var canToggle: Bool { mode != .none && (!mode.needsDevice || binding != nil) }

    func chooseMode(_ newMode: InputMode) {
        guard mode != newMode else { return }
        problem = nil
        guard restore() else { return }
        mode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: InputMode.key)
        refreshDevices()
    }
    func refreshDevices() {
        let matches = mode.needsDevice ? KnobDevice.candidates() : []
        if candidates != matches { candidates = matches }
    }
    func selectDevice(_ device: KnobDevice) {
        guard !active, mode.needsDevice else { return }
        guard KnobDevice.bind(device) else {
            refreshDevices()
            problem = tr("This knob is no longer available. Refresh the list.", "设备已变化，请刷新后重新选择。")
            return
        }
        binding = KnobDevice.boundLocation
        layout = KnobLayout.load(location: binding)
        problem = nil
    }
    func forgetKnob() {
        guard !active else { return }
        KnobDevice.forget()
        KnobLayout.clear()
        binding = nil
        layout = .standard
        problem = nil
        refreshDevices()
    }
    func setAutoTakeover(_ enabled: Bool) {
        guard mode == .hid else { return }
        autoTakeover = enabled
        UserDefaults.standard.set(enabled, forKey: TakeoverPreference.key)
        if enabled && !active && binding != nil { start(requestAccess: false) }
    }

    func beginLesson() {
        guard connected, mode == .hid, active, binding != nil else { return }
        cancelLesson()
        cancelPress()
        volumeSession.cancel()
        lesson = KnobLesson()
        refreshSpeakerKeys()
        lessonTimeout = Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancelLesson() }
        }
    }
    func retrySample() { lesson?.retry() }
    func confirmSample() { lesson?.confirm() }
    func saveLesson() {
        guard mode == .hid, active, connected, let binding, let lesson, lesson.complete,
              let newLayout = KnobLayout(signals: lesson.accepted) else { return }
        newLayout.save(location: binding)
        layout = newLayout
        cancelLesson()
    }
    func cancelLesson() {
        lessonTimeout?.invalidate()
        lessonTimeout = nil
        if lesson != nil { lesson = nil; refreshSpeakerKeys() }
    }
    func resetLayout() { cancelLesson(); KnobLayout.clear(); layout = .standard }

    @discardableResult
    func restore() -> Bool {
        active = false
        cancelPress()
        volumeSession.cancel()
        cancelLesson()
        refreshSpeakerKeys()
        timer?.invalidate()
        timer = nil
        connectionEvents.stop()
        input?.stop()
        input = nil
        let restored = map?.disable() ?? true
        if restored { map = nil }
        else { problem = tr("Couldn't restore keys. Disconnect and reconnect the knob.", "未能还原按键，请断开旋钮后再连接。") }
        keys.stop()
        connected = false
        awaiting = false
        return restored
    }
    func toggle() {
        problem = nil
        if active { restore(); return }
        start(requestAccess: true)
    }
    private func start(requestAccess: Bool) {
        guard !active, canToggle else { return }
        if map != nil && !restore() { return }
        problem = nil
        active = true
        received.removeAll()
        lastAction = nil
        eventCount = 0
        var watching = false
        switch mode {
        case .none: active = false; return
        case .hid:
            let reader = KnobInput()
            reader.perform = { [weak self] signal in
                guard let self, self.active, self.mode == .hid, self.connected else { return }
                if self.lesson != nil { self.lesson?.receive(signal); return }
                self.handleKnob(self.layout.action(for: signal))
            }
            input = reader
            watching = connectionEvents.start { [weak self] in
                guard let self, self.active, self.mode == .hid else { return }
                self.poll()
            }
        case .mapped: map = KnobMapping()
        case .combo:
            if let failure = keys.start() { problem = failure; restore() }
            else { connected = true }
            return
        }
        poll()
        // Ask only after verifying that the selected device is actually present.
        if requestAccess && awaiting && mode == .hid && inputAccess == .unknown { KnobInput.ask() }
        if active {
            let t = Timer.scheduledTimer(withTimeInterval: watching ? 3 : 1.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
            t.tolerance = 0.20
            timer = t
        }
    }
    private func poll() {
        guard active else { return }
        if mode == .hid, let input {
            let result = input.update()
            if result == .permission {
                let access = KnobInput.access
                if inputAccess != access { inputAccess = access }
            }
            if awaiting != (result == .permission) { awaiting = result == .permission }
            if connected != (result == .live) {
                connected = result == .live
                if !connected { cancelPress(); volumeSession.cancel(); cancelLesson() }
                refreshSpeakerKeys()
            }
            switch result {
            case .live, .absent, .permission:
                if problem != nil { problem = nil }
                return
            case .ambiguous: problem = mismatch
            case .refused(let code):
                let hex = String(format: "0x%08X", UInt32(bitPattern: code))
                problem = tr("Can't open the knob (\(hex)). Try Function keys.", "直读失败（\(hex)），可改用功能键。")
            }
            if !autoTakeover { restore() }
            return
        }
        guard mode == .mapped, let map else { return }
        var registrationProblem: String?
        let state = map.enable {
            if !connected { registrationProblem = keys.start(bluetooth: true) }
            return registrationProblem == nil
        }
        switch state {
        case .missing:
            if connected { keys.stop(); connected = false }
            return
        case .applied:
            if !connected { connected = true }
            return
        case .ambiguous: problem = mismatch
        case .conflict: problem = tr("Existing key mapping left unchanged.", "检测到其他按键设置，未覆盖。")
        case .cannotUndo: problem = tr("Reconnect the knob to restore its keys.", "请断开旋钮后再连接以还原按键。")
        case .refused: problem = registrationProblem ?? tr("macOS rejected this mapping.", "系统没有接受按键映射。")
        }
        restore()
    }
}
