import SwiftUI

/// Measure the rows at their natural height, independent of the animated clip.
/// The outer panel follows that clip while its top edge stays at the status item.
struct OutputReveal<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat?
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { next in
                guard height != next else { return }
                let animate = height != nil && !reduceMotion
                withAnimation(animate ? .easeOut(duration: 0.20) : nil) { height = next }
            }
            .modifier(RevealHeight(height: height))
            .clipped()
    }
}

// A plain animated frame reports only the destination to NSHostingController.
// Lay out each intermediate height so the native glass window follows the rows.
private struct RevealHeight: ViewModifier, Animatable {
    var height: CGFloat?
    var animatableData: CGFloat {
        get { height ?? 0 }
        set { if height != nil { height = newValue } }
    }

    func body(content: Content) -> some View {
        content.frame(height: height, alignment: .top)
    }
}
