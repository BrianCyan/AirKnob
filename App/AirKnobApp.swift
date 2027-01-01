import SwiftUI

// One template image follows the menu bar’s
// light, dark and selected appearances without a separate background.
extension MusicReading {
    var menuImage: NSImage {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let text = NSAttributedString(string: nowPlaying, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.black, .paragraphStyle: style
        ])
        let width = min(160, ceil(text.size().width))
        let size = NSSize(width: 18 + (width > 0 ? 5 + width : 0), height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            Dial.draw(volume, muted: muted, ink: .black)
            if width > 0 {
                text.draw(in: NSRect(x: 23, y: floor((18 - text.size().height) / 2),
                                     width: width, height: ceil(text.size().height)))
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = (["AirKnob", message, nowPlaying].filter { !$0.isEmpty }).joined(separator: tr(", ", "，"))
        return image
    }
}

@main
struct AirKnobApp: App {
    @NSApplicationDelegateAdaptor(MenuController.self) private var menu
    init() { LoginItem.commandLine() }
    var body: some Scene {
        Settings { Setup(model: menu.model) }
            .windowResizability(.contentSize)
    }
}
