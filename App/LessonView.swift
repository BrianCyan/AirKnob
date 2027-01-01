import SwiftUI

struct LessonView: View {
    @ObservedObject var model: Model
    let lesson: KnobLesson

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(tr("Learn gestures", "学习动作"), systemImage: "dial.medium").font(.headline)
                Spacer()
                Text("\(min(lesson.accepted.count + 1, KnobLesson.steps.count)) / \(KnobLesson.steps.count)")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(lesson.accepted.count), total: Double(KnobLesson.steps.count))
            ScrollView {
                VStack(alignment: .leading, spacing: 10) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button(tr("Cancel", "取消")) { model.cancelLesson() }.keyboardShortcut(.cancelAction)
                Spacer()
                if lesson.complete {
                    Button(tr("Save gestures", "保存动作")) { model.saveLesson() }.buttonStyle(.borderedProminent)
                } else {
                    Button(tr("Retry", "重试")) { model.retrySample() }.disabled(lesson.sample == nil)
                    Button(tr("Confirm", "确认")) { model.confirmSample() }
                        .buttonStyle(.borderedProminent).disabled(lesson.sample == nil)
                }
            }
        }.padding(20)
    }

    @ViewBuilder private var content: some View {
        if let gesture = lesson.current {
            Label(gesture.label, systemImage: gesture.symbol).font(.title3.bold())
            if let sample = lesson.sample {
                let code = String(format: "0x%02X", Int(sample.consumerUsage))
                Text(tr("Received \(code). Confirm or try this gesture again.",
                        "收到 \(code)，请确认或重试这个动作。"))
            } else if lesson.duplicate {
                Text(tr("That signal is already assigned. Try a different gesture.", "这个信号已经分配，请尝试其他动作。"))
                    .foregroundStyle(.orange)
            } else {
                Text(tr("Perform the gesture on the selected knob. Music controls are paused for up to three minutes.",
                        "请在已选旋钮上执行上方动作。学习时旋钮不会控制音乐，三分钟后自动退出。"))
            }
        } else {
            Text(tr("Review your gestures before saving.", "保存前请核对动作和信号。"))
            ForEach(Array(lesson.accepted.enumerated()), id: \.offset) { index, signal in
                HStack {
                    Image(systemName: KnobLesson.steps[index].symbol).frame(width: 20).foregroundStyle(.secondary)
                    Text(KnobLesson.steps[index].label)
                    Spacer()
                    Text(String(format: "HID 0x%02X", Int(signal.consumerUsage))).monospaced()
                }
            }
        }
    }
}
