import SwiftUI

private struct LevelSlider: View {
    let title: String
    let level: Int
    var stops: Set<Int> = []
    var aligned = false
    var alignmentChanged: ((Int?) -> Void)?
    let commit: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft: Int?
    @State private var dragging = false
    @State private var snapped: Int?

    var body: some View {
        let highlighted = snapped != nil || (!dragging && aligned)
        HStack(spacing: 8) {
            Slider(value: Binding(
                get: { Double(draft ?? level) },
                set: { track(Int($0.rounded())) }
            ), in: 0...100) {
                Text(title)
            } onEditingChanged: { active in
                dragging = active
                if !active { apply() }
            }
            .labelsHidden()
            .accessibilityValue("\(draft ?? level)%" + (highlighted ? tr(", same volume", "，音量已对齐") : ""))
            Text("\(draft ?? level)%")
                .monospacedDigit().foregroundStyle(Color.primary.opacity(highlighted ? 1 : 0.72))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: highlighted)
                .frame(width: 40, alignment: .trailing)
        }
        // Keyboard and accessibility adjustments can arrive outside a drag.
        .onChange(of: draft) { _, value in
            if value != nil && !dragging { apply() }
        }
        .onChange(of: snapped) { _, value in alignmentChanged?(value) }
        .onDisappear { if snapped != nil { alignmentChanged?(nil) } }
    }

    private func track(_ raw: Int) {
        let stop = dragging ? SpeakerSnap.drag(raw, toward: stops, holding: snapped) : nil
        if stop != nil && snapped != stop {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        snapped = stop
        draft = stop ?? raw
    }

    private func apply() {
        if let draft, draft != level { commit(draft) }
        draft = nil
        snapped = nil
    }
}

private struct PanelAnchor: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct KnobPanel: View {
    @ObservedObject var model: Model
    let closePanel: () -> Void
    @Environment(\.openSettings) private var openSettings
    @State private var anchor = NSView(frame: .zero)
    @State private var outputSync = AirPlaySync()
    @State private var playback = NowPlaying()
    @State private var outputs: [MusicOutput] = []
    @State private var sourcePID: pid_t?
    @State private var matching: Task<Void, Never>?
    @State private var matched = false
    @State private var dragAlignment: (id: Int, level: Int)?
    @State private var issue: String?
    @State private var loading = true
    private var music: MusicReading { model.reading }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            player
            if music.volume != nil {
                Divider()
                destinations
            }
            Divider()
            options
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10).frame(width: 350)
        .background(PanelAnchor(view: anchor).frame(width: 0, height: 0))
        .task(id: music.volume != nil) {
            model.refresh()
            guard music.volume != nil else {
                outputSync.cancel()
                cancelMatch()
                playback = NowPlaying()
                outputs = []
                issue = nil
                sourcePID = nil
                loading = true
                return
            }
            await Task.yield()
            while !Task.isCancelled {
                if anchor.window?.isVisible == true { refreshPanel() }
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            guard let window = note.object as? NSWindow, window === anchor.window else { return }
            model.refresh()
            if music.volume != nil { refreshPanel(opening: true) }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification))
            .filter { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.apple.Music" }
            .receive(on: RunLoop.main)) { _ in
            model.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            guard let window = note.object as? NSWindow, window === anchor.window else { return }
            outputSync.cancel()
        }
        .onDisappear { outputSync.cancel(); cancelMatch() }
        .onChange(of: displayedOrder) { _, order in
            guard anchor.window?.isVisible == true else { return }
            model.volumeSession.menuOrder = order
        }
        .onChange(of: model.feedback) { _, state in
            guard let state, anchor.window?.isVisible == true else { return }
            cancelMatch()
            if state.target != .master { requestOutputs(volumeChanged: true) }
        }
        .onChange(of: music.volume) { old, new in
            // A new turn takes precedence over an earlier matching request.
            cancelMatch()
            guard old != nil, new != nil, anchor.window?.isVisible == true else { return }
            requestOutputs(volumeChanged: true)
        }
        .onChange(of: music.playing) { _, playing in
            if !playing { playback = NowPlaying() }
            else if anchor.window?.isVisible == true { playback.refresh() }
        }
        .onChange(of: music.nowPlaying) { _, _ in
            if music.playing && anchor.window?.isVisible == true { playback.refresh() }
        }
        .onReceive(DistributedNotificationCenter.default().publisher(for: .init("com.apple.Music.playerInfo"))
            .debounce(for: .milliseconds(180), scheduler: RunLoop.main)) { _ in
            guard anchor.window?.isVisible == true, music.volume != nil else { return }
            model.read()
            if music.playing { playback.refresh() }
        }
    }

    private var displayedOrder: OutputSelection? {
        sourcePID.map { OutputSelection(pid: $0, outputs: outputs) }
    }

    private func refreshPanel(opening: Bool = false) {
        requestOutputs()
        if music.playing {
            playback.refresh(minimumInterval: opening ? 0.25 : 12)
        } else if playback.song != nil {
            playback = NowPlaying()
        }
    }

    private func requestOutputs(volumeChanged: Bool = false) {
        guard matching == nil, music.volume != nil, let pid = MusicCommand.runningMusic?.processIdentifier else { return }
        outputSync.request(pid, volumeChanged: volumeChanged) { result in
            guard anchor.window?.isVisible == true, music.volume != nil,
                  MusicCommand.runningMusic?.processIdentifier == pid else { return }
            if loading { loading = false }
            switch result {
            case .success(let fresh):
                if sourcePID != pid { sourcePID = pid }
                if fresh != outputs { outputs = fresh; matched = false }
                if !volumeChanged && issue != nil { issue = nil }
            case .failure(let error):
                // Preserve the last good levels when Music briefly stops responding.
                if sourcePID != pid { outputs = [] }
                if !volumeChanged {
                    issue = (error as? AirPlay.Failure)?.message ?? tr("Couldn’t refresh AirPlay.", "无法刷新 AirPlay 设备。")
                }
            }
        }
    }

    private var trackHeader: some View {
        let song = music.playing ? playback.song : nil
        let heading = song?.lines.first ?? (music.playing ? tr("Now Playing", "正在播放") : "Apple Music")
        let detail = song.map { $0.lines.dropFirst().joined(separator: " · ") }
            ?? (music.playing ? "" : music.volume != nil ? tr("Not playing", "未播放") :
                model.musicAccess != .notRunning ? tr("Not connected", "尚未连接") : tr("Music is closed", "音乐未打开"))
        return HStack(spacing: 12) {
            Group {
                if let cover = playback.artwork, song != nil {
                    Image(nsImage: cover).resizable().interpolation(.high).scaledToFill()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.10)))
                } else {
                    Image(nsImage: NowPlaying.musicIcon).resizable().interpolation(.high)
                        .scaledToFit().frame(width: 61, height: 61)
                }
            }
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(heading).font(.system(size: 15, weight: .semibold))
                if !detail.isEmpty {
                    Text(detail).font(.callout).foregroundStyle(.primary.opacity(0.74))
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(song?.help ?? music.message)
            if music.volume == nil {
                Button(model.musicButtonTitle, action: model.connectMusic)
                    .buttonStyle(.borderedProminent).fixedSize().disabled(model.openingMusic)
            }
        }
    }

    private var player: some View {
        VStack(spacing: 8) {
            trackHeader
            if let level = music.volume {
                HStack(spacing: 16) {
                    icon("backward.fill", tr("Previous track", "上一首"), size: 17, side: 36) {
                        model.perform(.previous)
                    }
                    icon(music.playing ? "pause.fill" : "play.fill",
                         music.playing ? tr("Pause", "暂停") : tr("Play", "播放"), size: 22, side: 38) {
                        model.perform(.playPause)
                    }
                    icon("forward.fill", tr("Next track", "下一首"), size: 17, side: 36) {
                        model.perform(.next)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityElement(children: .contain)
                HStack(spacing: 8) {
                    icon(music.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                         music.muted ? tr("Unmute", "取消静音") : tr("Mute", "静音")) { model.perform(.mute) }
                        .foregroundStyle(music.muted ? Color.accentColor : .primary)
                    LevelSlider(title: tr("Apple Music volume", "Apple Music 音量"), level: level) { value in
                        model.perform(.setVolume(value))
                    }
                }
            } else {
                Text(model.status).font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var destinations: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: "airplayaudio").accessibilityHidden(true)
                Text("AirPlay").font(.headline)
                Spacer()
                Button(action: matchVolumes) {
                    Text(matching != nil ? tr("Matching…", "同步中…") : matched ? tr("Matched", "已同步") : tr("Match volumes", "音量同步"))
                        .frame(minWidth: 48)
                }
                .controlSize(.small)
                .disabled(matching != nil || !canMatch)
                .help(canMatch
                      ? tr("Raise quieter speakers to the loudest selected output, up to the Music volume. Readings may differ slightly.", "保持主音量，按当前最高输出对齐已选音箱。设备读数可能有取整差异。")
                      : tr("Select at least two outputs with adjustable volume.", "请先选择至少两台音量可调的输出设备。"))
                .accessibilityLabel(tr("Match volumes", "音量同步"))
                .accessibilityValue(matching != nil ? tr("Matching", "同步中") : matched ? tr("Matched", "已同步") : "")
                .task(id: matched) {
                    guard matched else { return }
                    do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
                    matched = false
                }
                icon("arrow.clockwise", tr("Refresh outputs", "刷新输出设备"), size: 12) { issue = nil; requestOutputs() }
                    .disabled(matching != nil)
            }
            if let issue = model.feedback?.notice ?? issue {
                Text(issue).foregroundStyle(.orange).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if outputs.isEmpty && issue == nil {
                Text(loading ? tr("Checking for outputs…", "正在读取输出设备…") : tr("No outputs found. Check AirPlay in Music, then refresh.", "暂无可用输出。请检查「音乐」中的隔空播放，再点刷新。"))
                    .font(.callout).foregroundStyle(.secondary).padding(.vertical, 6)
            } else if !outputs.isEmpty {
                let maxHeight = max(96, min(340, (anchor.window?.screen?.visibleFrame.height ?? NSScreen.main?.visibleFrame.height ?? 720) - 366))
                ViewThatFits(in: .vertical) {
                    rows.fixedSize(horizontal: false, vertical: true)
                    ScrollView { rows }.frame(height: maxHeight)
                }.frame(maxHeight: maxHeight).fixedSize(horizontal: false, vertical: true)
                    .disabled(matching != nil)
            }
        }
    }

    private var rows: some View {
        VStack(spacing: 2) {
            ForEach(outputs) { output in
                outputRow(output)
            }
        }
    }

    private func outputRow(_ output: MusicOutput) -> some View {
        let enabled = output.canToggle(in: outputs)
        let slot = model.speakerKeysActive ? outputs.slot(of: output) : nil
        let targeted = slot.map { model.feedback?.target == .output($0) && model.feedback?.notice == nil } ?? false
        let alignment = dragAlignment?.level ?? model.feedback?.alignedLevel
        let aligned = model.snapping && output.canMatchVolume && alignment == output.volume
        let hint = slot.map { tr("Hold ⌥\($0) and turn to adjust", "按住 ⌥\($0) 旋转调节") }
        return VStack(spacing: 0) {
            Button {
                guard enabled else {
                    issue = tr("Select another available output first.", "请先选中另一台可用设备。")
                    return
                }
                update(.select(output.id, !output.selected))
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: output.symbol).font(.system(size: 15))
                        .symbolRenderingMode(.monochrome)
                        .frame(width: 22).foregroundStyle(output.selected ? Color.accentColor : .secondary)
                        .accessibilityHidden(true)
                    Text(output.name).lineLimit(1)
                    if let slot {
                        Text("⌥\(slot)").font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(targeted ? Color.accentColor : .primary.opacity(0.70))
                            .fixedSize()
                            .accessibilityLabel(tr("Option \(slot)", "Option 加 \(slot)"))
                    }
                    Spacer(minLength: 2)
                    if !output.available {
                        Text(tr("Unavailable", "不可用")).font(.caption).foregroundStyle(.secondary).fixedSize()
                    } else if output.selected && output.volume == nil {
                        Text(tr("Fixed volume", "音量不可调")).font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                    Image(systemName: output.selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16)).foregroundStyle(output.selected ? Color.accentColor : Color.secondary.opacity(0.65))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 31).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(!output.available && !output.selected)
            .accessibilityValue(output.selected ? (output.active ? tr("Selected and playing", "已选中，正在输出") : tr("Selected", "已选中")) : tr("Not selected", "未选中"))
            .help(!enabled && output.selected ? tr("Select another available output first", "请先选择另一台可用输出") :
                    [output.name, hint].compactMap { $0 }.joined(separator: " · "))
            if output.selected, output.available, let level = output.volume {
                LevelSlider(title: output.name + tr(" volume", " 音量"), level: level,
                            stops: model.snapping ? SpeakerSnap.levels(for: output.id, in: outputs) : [],
                            aligned: aligned, alignmentChanged: { mark in
                    if let mark { dragAlignment = (output.id, mark) }
                    else if dragAlignment?.id == output.id { dragAlignment = nil }
                }) { newLevel in
                    update(.volume(output.id, newLevel))
                }
                .controlSize(.small).font(.caption)
                .padding(.leading, 30).padding(.bottom, 6)
            }
        }
        .padding(.horizontal, 4)
        .background(targeted ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
    }

    private func presentSettings() {
        closePanel()
        NSApp.activate()
        openSettings()
    }

    private var options: some View {
        VStack(spacing: 7) {
            if let problem = model.problem ?? model.speakerKeyIssue {
                Text(problem).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if model.awaiting && model.inputAccess == .denied {
                Text(model.inputAccess.hint).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    icon("gearshape", tr("AirKnob Settings…", "AirKnob 设置…"), size: 15, action: presentSettings)
                        .keyboardShortcut(",")
                    UpdateReminder(closePanel: closePanel)
                }
                .frame(width: 50, alignment: .leading)
                Spacer(minLength: 0)
                if model.awaiting {
                    Button(model.inputAccess == .denied ? tr("Input Monitoring…", "输入监控…") : tr("Allow Input Monitoring…", "允许输入监控…")) {
                        closePanel()
                        model.requestKnobAccess()
                    }.controlSize(.small)
                } else if model.mode != .none {
                    HStack(spacing: 6) {
                        Circle().fill(model.connected ? Color.green : Color.secondary.opacity(0.55))
                            .frame(width: 7, height: 7).accessibilityHidden(true)
                        Text(model.connection).font(.callout).foregroundStyle(.primary.opacity(0.74))
                            .lineLimit(1).help(model.connection)
                        if model.canToggle {
                            Button(model.toggleText) { model.toggle() }.controlSize(.small).fixedSize()
                        }
                    }
                }
                Spacer(minLength: 0)
                icon("power", tr("Quit AirKnob", "退出 AirKnob")) { NSApp.terminate(nil) }.keyboardShortcut("q")
                    .frame(width: 50, alignment: .trailing)
            }
        }
    }

    private func icon(_ name: String, _ title: String, size: CGFloat = 14, side: CGFloat = 28,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: size, weight: .medium))
                .frame(width: side, height: side).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .modifier(PanelButtonFeedback())
        .help(title)
        .accessibilityLabel(title)
    }

    private func cancelMatch() {
        matching?.cancel()
        matching = nil
        matched = false
    }

    private var canMatch: Bool { AirPlay.adjustableIDs(outputs).count >= 2 }

    private func matchVolumes() {
        let selected = outputs.filter(\.selected)
        guard matching == nil, music.volume != nil, canMatch else { return }
        guard let pid = sourcePID, MusicCommand.runningMusic?.processIdentifier == pid else {
            issue = tr("Music restarted. Refresh the outputs.", "「音乐」已重新打开，请刷新。")
            outputs = []
            return
        }
        model.volumeSession.cancel()
        outputSync.cancel()
        matched = false
        issue = nil
        matching = Task {
            let result: Result<(Int, [MusicOutput]), Error>
            do { result = .success(try await AirPlay.matchVolumes(pid: pid, selected: selected)) }
            catch { result = .failure(error) }
            guard !Task.isCancelled else { return }
            matching = nil
            guard MusicCommand.runningMusic?.processIdentifier == pid else {
                outputs = []
                requestOutputs()
                return
            }
            switch result {
            case let .success((level, fresh)):
                outputs = fresh
                matched = AirPlay.matched(selected.filter(\.canMatchVolume), with: fresh, level: level)
                if !matched { issue = tr("Some outputs could not be matched. Actual levels are shown.", "部分设备未能同步，已显示实际音量。") }
            case .failure(let error):
                issue = (error as? AirPlay.Failure)?.message ?? tr("Could not verify levels. Refresh and try again.", "未能确认同步结果，请刷新后重试。")
                requestOutputs(volumeChanged: true)
            }
            model.read()
        }
    }

    private func update(_ request: AirPlay) {
        guard matching == nil, music.volume != nil else { return }
        matched = false
        let pid = MusicCommand.runningMusic?.processIdentifier
        guard pid != nil && sourcePID == pid else {
            issue = tr("Music restarted. Refresh the outputs.", "「音乐」已重新打开，请刷新。")
            outputs = []
            return
        }
        // A snapshot started before the edit must not overwrite its result.
        model.volumeSession.cancel()
        outputSync.cancel()
        do {
            let refreshed = try request.execute()
            sourcePID = pid
            if refreshed != outputs { outputs = refreshed }
            switch request {
            case .list: issue = nil
            case let .select(id, on):
                issue = refreshed.first(where: { $0.id == id })?.selected == on
                    ? nil : tr("Music did not confirm the change. Refresh or check AirPlay.", "「音乐」还未确认切换，请刷新或检查隔空播放。")
            case let .volume(id, value):
                issue = refreshed.first(where: { $0.id == id })?.volume == value
                    ? nil : tr("The device adjusted the volume. Its actual level is shown.", "音量由设备决定，已显示「音乐」返回的值。")
            }
            model.read()
        } catch {
            issue = error.localizedDescription
        }
    }
}

private struct PanelButtonFeedback: ViewModifier {
    @Environment(\.accessibilityShowBorders) private var showBorders
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .background(hovered ? Color.primary.opacity(0.09) : .clear, in: Circle())
            .overlay { if showBorders { Circle().strokeBorder(.secondary) } }
            .onHover { hovered = $0 }
    }
}
