import SwiftUI
import ServiceManagement

struct Setup: View {
    @ObservedObject var model: Model
    @State private var loginStatus = LoginItem.status
    @State private var loginError: Int?
    @State private var confirmForget = false
    @State private var testing = false
    private var version: String {
        let info = Bundle.main.infoDictionary
        let release = info?["CFBundleShortVersionString"] as? String ?? ""
        guard let build = info?["CFBundleVersion"] as? String else { return release }
        return "\(release) (\(build))"
    }

    private func changeLogin(_ enabled: Bool) {
        loginError = nil
        do { try LoginItem.setEnabled(enabled) }
        catch { loginError = (error as NSError).code }
        loginStatus = LoginItem.status
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage).resizable()
                    .frame(width: 36, height: 36).accessibilityHidden(true)
                Text("AirKnob").font(.title2.weight(.semibold))
                Spacer()
                Picker(selection: $model.language) {
                    ForEach(KnobLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Label(tr("Language", "语言"), systemImage: "globe").labelStyle(.iconOnly)
                }.fixedSize().help(tr("Language", "语言"))
            }
            .padding(.horizontal, 20).padding(.top, 7)
            if let lesson = model.lesson {
                LessonView(model: model, lesson: lesson)
            } else {
                settingsForm
                UpdateFooter(version: version)
                    .padding(.horizontal, 20).padding(.bottom, 17)
            }
        }
        .frame(width: 520, height: min(preferredHeight, (NSScreen.main?.visibleFrame.height ?? 800) - 64))
        .onAppear { loginStatus = LoginItem.status; model.refreshDevices() }
        .onDisappear { model.cancelLesson() }
        .onChange(of: model.mode) { _, _ in testing = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = LoginItem.status
            model.refreshDevices()
        }
        .alert(tr("Forget this knob?", "忘记这颗旋钮？"), isPresented: $confirmForget) {
            Button(tr("Cancel", "取消"), role: .cancel) {}
            Button(tr("Forget", "忘记旋钮"), role: .destructive) { model.forgetKnob() }
        } message: {
            Text(tr("This clears the saved gestures and keeps Bluetooth pairing.",
                    "清除本机绑定和学习结果，保留蓝牙配对。"))
        }
    }

    private var loginNeedsHelp: Bool { loginStatus == .requiresApproval || loginStatus == .notFound || loginError != nil }
    private var preferredHeight: CGFloat {
        if let lesson = model.lesson { return lesson.complete ? 396 : 294 }
        var height: CGFloat = 325
        if model.reading.volume == nil { height += 58 }
        if loginNeedsHelp { height += 48 }
        if model.mode.needsDevice {
            height += 46
            if model.candidates.isEmpty && !model.connected { height += 36 }
        }
        if model.mode == .mapped || model.mode == .combo { height += 30 }
        if model.canToggle {
            if model.mode == .combo { height += 44 }
            if model.mode == .hid { height += 140 }
            if model.awaiting { height += 58 }
            height += model.mode == .combo && !model.active ? 294 : (testing ? 261 : 110)
        }
        if model.problem != nil { height += 44 }
        if model.speakerKeyIssue != nil { height += 44 }
        return height
    }

    private var settingsForm: some View {
        Form {
            Section {
                if model.reading.volume == nil {
                    HStack {
                        Image(systemName: "music.note").foregroundStyle(.secondary)
                        Text(model.status).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(model.musicButtonTitle, action: model.connectMusic)
                            .fixedSize().disabled(model.openingMusic)
                    }
                }
                Toggle(tr("Show song and artist in menu bar", "菜单栏显示歌名和歌手"), isOn: $model.showNowPlaying)
                Toggle(tr("Snap to other speakers’ volume", "靠近其他音箱音量时吸附"), isOn: $model.snapping)
                    .help(tr("Applies to speaker sliders and the knob. Keep turning to move past a match.",
                             "对音箱滑块和旋钮生效。对齐后继续旋转即可越过。"))
                Toggle(tr("Open at login", "登录时启动"), isOn: Binding(get: { loginStatus == .enabled }, set: changeLogin))
                if loginNeedsHelp {
                    HStack {
                        Text(loginMessage).foregroundStyle(.orange)
                        Spacer()
                        Button(tr("Open Login Items…", "打开登录项…")) { SMAppService.openSystemSettingsLoginItems() }
                    }.font(.callout)
                }
            }

            Section {
                VStack(spacing: 9) {
                    Text(tr("Controls", "控制方式")).font(.headline).accessibilityAddTraits(.isHeader)
                    Picker(tr("Controls", "控制方式"), selection: Binding(get: { model.mode }, set: model.chooseMode)) {
                        ForEach(InputMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                    }
                    .labelsHidden().pickerStyle(.segmented).help(model.mode.hint)
                    if model.mode == .combo || model.mode == .mapped {
                        Text(model.mode.hint).font(.callout).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 4)
                if model.mode.needsDevice { devices }
                if model.mode == .combo && model.canToggle {
                    HStack {
                        Label(model.connection, systemImage: "keyboard")
                        Spacer()
                        toggleButton
                    }
                }
                if let issue = model.problem {
                    Text(issue).foregroundStyle(.orange).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                if model.mode == .hid && model.canToggle {
                    Toggle(tr("Reconnect at launch", "启动时自动接管旋钮"),
                           isOn: Binding(get: { model.autoTakeover }, set: model.setAutoTakeover))
                    Toggle(tr("Show volume when turning", "旋转时显示音量浮窗"), isOn: $model.showHUD)
                    Toggle(tr("Hold ⌥ + 1–9 to adjust a speaker", "按住 ⌥ + 1–9 调节对应音箱"), isOn: $model.numberKeys)
                        .help(tr("Reserves Option-number shortcuts while connected. Turn off to type their special characters.",
                                 "仅在旋钮连接时占用 Option 加数字。关闭后可以输入对应特殊字符。"))
                    if let issue = model.speakerKeyIssue {
                        Text(issue).foregroundStyle(.orange).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                    Toggle(tr("Double-press to open the panel", "双击旋钮打开菜单栏面板"), isOn: $model.doublePress)
                        .help(tr("Single presses wait briefly for a second press.", "单按会稍等片刻，以识别双击。"))
                }
            }
            if model.canToggle {
                Section {
                    HStack(spacing: 8) {
                        Text(tr("Volume step", "每格音量")).fixedSize()
                        Text("\(model.step)%").monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        Stepper(tr("Volume step", "每格音量"), value: $model.step, in: 1...10)
                            .labelsHidden().fixedSize().accessibilityValue("\(model.step)%")
                        Spacer()
                        Text(tr("Press", "单按")).fixedSize().accessibilityHidden(true)
                        Picker(tr("Press", "单按"), selection: $model.pressPlays) {
                            Text(tr("Play / Pause", "播放 / 暂停")).tag(true)
                            Text(tr("Mute / Unmute", "静音 / 恢复")).tag(false)
                        }.labelsHidden().fixedSize()
                    }
                    if model.mode == .combo && !model.active {
                        ShortcutEditor(pressLabel: model.pressLabel)
                    } else {
                        HStack(spacing: 8) {
                            Button {
                                testing.toggle()
                            } label: {
                                Label(tr("Test controls", "测试动作"), systemImage: testing ? "chevron.down" : "chevron.right")
                            }.buttonStyle(.plain)
                            Spacer()
                            if model.mode == .hid && model.connected {
                                if model.layout != .standard {
                                    Button(tr("Reset", "恢复默认")) { model.resetLayout() }
                                }
                                Button(tr("Learn gestures…", "学习动作…")) { model.beginLesson() }
                            }
                        }
                        if testing { actionRows }
                    }
                }
            }
        }
        .formStyle(.grouped).toggleStyle(.switch)
    }

    private var loginMessage: String {
        if let code = loginError { return tr("Login item update failed (\(code)).", "无法更新登录项（\(code)）。") }
        return loginStatus == .requiresApproval
            ? tr("Allow AirKnob in Login Items.", "请在登录项中允许 AirKnob。")
            : tr("AirKnob wasn't found in Login Items.", "找不到 AirKnob 登录项。")
    }

    @ViewBuilder private var toggleButton: some View {
        if model.active {
            Button(model.toggleText) { model.toggle() }
        } else {
            Button(model.toggleText) { model.toggle() }.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder private var devices: some View {
        HStack(spacing: 8) {
            if model.active {
                Circle().fill(model.connected ? Color.green : .secondary).frame(width: 7, height: 7)
                Text(KnobDevice.boundDeviceName?.components(separatedBy: " · ").first ?? model.mode.title)
                    .lineLimit(1).help(KnobDevice.boundDeviceName ?? model.connection)
                Text(model.connection).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if model.awaiting {
                    Button(model.inputAccess.buttonTitle) { model.requestKnobAccess() }
                        .fixedSize()
                }
            } else {
                Menu {
                    ForEach(model.candidates) { device in
                        Button { model.selectDevice(device) } label: {
                            if device.location == model.binding {
                                Label(device.displayName, systemImage: "checkmark")
                            } else { Text(device.displayName) }
                        }
                    }
                    if model.binding != nil {
                        Divider()
                        Button(tr("Forget…", "忘记旋钮…"), role: .destructive) { confirmForget = true }
                    }
                } label: { Text(KnobDevice.boundDeviceName ?? tr("Choose a knob…", "选择旋钮…")) }
                .menuStyle(.borderedButton)
                .disabled(model.binding == nil && model.candidates.isEmpty)
                Button { model.refreshDevices() } label: {
                    Image(systemName: "arrow.clockwise")
                }.help(tr("Refresh devices", "刷新设备")).accessibilityLabel(tr("Refresh devices", "刷新设备"))
                Spacer()
            }
            if model.canToggle { toggleButton }
        }
        if model.awaiting {
            Text(model.inputAccess.hint)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if model.candidates.isEmpty && !model.connected && !model.active {
            Text(tr("Connect an ANTICATER MINI over Bluetooth, then refresh.",
                    "请通过蓝牙连接 ANTICATER MINI，再点刷新。"))
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func inputLabel(_ action: Turn) -> String {
        switch model.mode {
        case .hid: return String(format: "HID 0x%02X", Int(model.layout.signal(for: action).consumerUsage))
        case .mapped: return action.functionKey.0
        case .combo: return action.shortcutLabel
        case .none: return ""
        }
    }
    private var actionRows: some View {
        VStack(spacing: 5) {
            ForEach(KnobLesson.steps, id: \.self) { action in
                HStack(spacing: 6) {
                    Image(systemName: action.symbol).frame(width: 20)
                        .foregroundStyle(model.lastAction == action ? Color.accentColor : Color.secondary)
                    Text(action.label)
                    Text("×\(model.received[action, default: 0])").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    Text(inputLabel(action)).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
                        .padding(.trailing, 10)
                    Button { model.send(action) } label: {
                        Text(action == .press ? model.pressLabel : action.commandLabel).frame(width: 110)
                    }.controlSize(.small)
                }
            }
        }
    }
}
