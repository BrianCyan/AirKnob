import SwiftUI

/// Only shown when the shortcut mode is stopped. Edits never install a hotkey.
struct ShortcutEditor: View {
    var pressLabel: String? = nil
    @State private var bindings = ShortcutBindings.load()
    @State private var conflict: String?

    private func update(_ turn: Turn, modifiers: ShortcutModifiers, letter: String) {
        guard let updated = bindings?.replacing(turn, modifiers: modifiers, letter: letter) else {
            conflict = modifiers.rawValue + letter
            return
        }
        updated.save()
        bindings = updated
        conflict = nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let bindings {
                ForEach(Turn.allCases, id: \.self) { turn in
                    let chord = bindings[turn]
                    let action = turn == .press ? (pressLabel ?? turn.commandLabel) : turn.commandLabel
                    HStack(spacing: 8) {
                        Image(systemName: turn.symbol).frame(width: 20).foregroundStyle(.secondary)
                        Text(action)
                        Spacer()
                        Picker(tr("\(action) modifiers", "\(action) 修饰键"), selection: Binding(
                            get: { chord.modifiers },
                            set: { update(turn, modifiers: $0, letter: chord.letter) }
                        )) {
                            ForEach(ShortcutModifiers.allCases, id: \.self) { value in
                                Text(value.rawValue).tag(value)
                            }
                        }
                        .labelsHidden().frame(width: 112)
                        Picker(tr("\(action) key", "\(action) 字母键"), selection: Binding(
                            get: { chord.letter },
                            set: { update(turn, modifiers: chord.modifiers, letter: $0) }
                        )) {
                            ForEach(ShortcutChord.keys.keys.sorted(), id: \.self) { key in
                                Text(key).tag(key)
                            }
                        }
                        .labelsHidden().frame(width: 56)
                    }
                }
                if let conflict {
                    Text(tr("\(conflict) is already in use. Choose another shortcut.",
                            "\(conflict) 已用于其他动作，请换一组快捷键。"))
                        .foregroundStyle(.orange).font(.callout)
                }
            } else {
                Text(tr("Couldn’t load shortcuts. Restore defaults to continue.",
                        "无法读取快捷键，请恢复默认设置。"))
                    .foregroundStyle(.orange).font(.callout)
            }
            HStack {
                Text(tr("Keys use US keyboard positions.", "键位按美式键盘布局标示。"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Restore Defaults", "恢复默认")) {
                    ShortcutBindings.defaults.save()
                    bindings = .defaults
                    conflict = nil
                }
                .controlSize(.small)
                .disabled(bindings == .defaults && conflict == nil)
            }
        }
    }
}
