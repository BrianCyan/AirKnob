import SwiftUI

/// Partial segments preserve small knob steps between the 16 reference marks.
private struct VolumeMeter: View {
    let level: Int
    let segments: Int
    let emphasized: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let fraction = CGFloat(min(100, max(0, level))) / 100
            let gap: CGFloat = segments > 1 ? 1.5 : 0
            let width = max(0, (proxy.size.width - gap * CGFloat(segments - 1)) / CGFloat(segments))
            HStack(spacing: gap) {
                ForEach(0..<segments, id: \.self) { index in
                    let part = min(1, max(0, fraction * CGFloat(segments) - CGFloat(index)))
                    ZStack(alignment: .leading) {
                        Color.primary.opacity(0.18)
                        Color.primary.opacity(emphasized ? 1 : 0.65)
                            .frame(width: width * part)
                    }
                    .frame(width: width)
                    .clipShape(RoundedRectangle(cornerRadius: segments == 1 ? 2 : 0.8, style: .continuous))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: level)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: emphasized)
        }
        .accessibilityHidden(true)
    }
}

struct VolumeHUD: View {
    let feedback: VolumeFeedback
    let maximumHeight: CGFloat
    private var compact: Bool { CGFloat(feedback.outputs.count) * 33 + 90 > maximumHeight }
    private var speakerIcon: String {
        if feedback.muted || feedback.level == 0 { return "speaker.slash.fill" }
        if feedback.level < 34 { return "speaker.wave.1.fill" }
        return feedback.level < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    var body: some View {
        let master = feedback.target == .master
        let percentage = "\(feedback.level)%"
        let aligned = feedback.alignedLevel
        let expanded = !feedback.outputs.isEmpty || feedback.notice != nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: speakerIcon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 26, height: 22)
                    .opacity(master ? 1 : 0.75)
                VolumeMeter(level: feedback.level, segments: 16, emphasized: master && !feedback.muted)
                    .frame(height: 4)
                Text(percentage)
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .frame(width: 36, alignment: .trailing)
                    .opacity(master && !feedback.muted ? 1 : 0.75)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Music volume", "音乐主音量"))
            .accessibilityValue(feedback.muted ? tr("Muted", "已静音") : percentage)
            if !feedback.outputs.isEmpty {
                VStack(spacing: compact ? 3 : 9) {
                    ForEach(Array(feedback.outputs.enumerated()), id: \.element.id) { index, output in
                        outputRow(output, slot: index + 1, aligned: aligned)
                    }
                }
            }
            if let notice = feedback.notice {
                Text(notice).font(.callout).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 13).padding(.bottom, expanded ? 17 : 13)
        .frame(width: 266)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func outputRow(_ row: MusicOutput, slot: Int, aligned: Int?) -> some View {
        let selected = feedback.target == .output(slot) && feedback.notice == nil
        let matched = aligned != nil && aligned == row.volume
        let numbered = feedback.numbered && slot <= 9
        return HStack(spacing: 10) {
            Group {
                if numbered {
                    Text("⌥\(slot)").font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(selected ? Color(nsColor: .windowBackgroundColor) : .primary)
                        .frame(width: 26, height: 18)
                        .background(selected ? Color.primary : Color.primary.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else {
                    Image(systemName: row.symbol).font(.callout)
                }
            }
            .frame(width: 26)
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Text(row.name).font(.callout).fontWeight(selected ? .semibold : .medium)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    if row.volume == nil {
                        Text(tr("Fixed", "固定")).font(.caption).fixedSize()
                    }
                }
                .opacity(selected || matched ? 1 : 0.78)
                if let volume = row.volume, !compact || selected {
                    VolumeMeter(level: volume, segments: 1, emphasized: selected || matched).frame(height: 3)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(numbered ? "Option \(slot), \(row.name)" : row.name)
        .accessibilityValue((row.volume.map { "\($0)%" } ?? tr("Fixed", "固定")) +
            (matched ? tr(", same volume", "，音量已对齐") : ""))
    }
}

/// A clear, click-through surface that never takes keyboard focus.
@MainActor final class VolumeHUDController {
    private let window = FloatingPanel(.volume)
    private var content: NSHostingController<VolumeHUD>?

    var isVisible: Bool { window.isVisible }

    func hide(immediately: Bool = false) {
        window.hide(immediately: immediately)
        content = nil
    }

    func present(_ feedback: VolumeFeedback, under button: NSStatusBarButton) {
        guard let screen = button.window?.screen ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let meter = VolumeHUD(feedback: feedback, maximumHeight: bounds.height)
        let host: NSHostingController<VolumeHUD>
        if let content {
            host = content
            host.rootView = meter
        } else {
            host = NSHostingController(rootView: meter)
            host.sizingOptions = []
            content = host
        }
        window.present(host, size: host.sizeThatFits(in: bounds.size), under: button)
    }
}
