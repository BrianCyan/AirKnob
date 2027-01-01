import SwiftUI

/// A single native surface for each menu-bar window. The menu can become key
/// for keyboard navigation. The volume display is completely passive.
@MainActor final class FloatingPanel: NSPanel {
    enum Purpose { case menu, volume }
    private let purpose: Purpose
    private var hosted: NSViewController?
    private weak var anchor: NSStatusBarButton?
    private var requestedSize = NSSize.zero
    private var opaqueSurface = false
    private var radius: CGFloat { purpose == .menu ? 23 : 24 }
    private var transition: UInt64 = 0
    private var fading = false
    override var canBecomeKey: Bool { purpose == .menu }
    override var canBecomeMain: Bool { false }

    init(_ purpose: Purpose) {
        self.purpose = purpose
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        ignoresMouseEvents = purpose == .volume
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateMaterial),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    private var needsOpaqueSurface: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ||
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    @objc private func updateMaterial() {
        guard let hosted, opaqueSurface != needsOpaqueSurface else { return }
        install(hosted)
    }

    private func install(_ controller: NSViewController) {
        hosted = controller
        opaqueSurface = needsOpaqueSurface
        let body = controller.view
        body.removeFromSuperview()
        body.translatesAutoresizingMaskIntoConstraints = false
        let surface: NSView
        if #available(macOS 26, *), !opaqueSurface {
            let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: requestedSize))
            // The menu can overlap dense documents. Use the system's stronger
            // diffusion here and reserve clear glass for transient feedback.
            glass.style = purpose == .menu ? .regular : .clear
            glass.cornerRadius = radius
            if #available(macOS 27, *) {
                glass.effectIsInteractive = purpose == .menu
            }
            // Tint the backdrop independently of the controls and labels.
            if purpose == .volume { glass.appearance = NSAppearance(named: .darkAqua) }
            let contrast = GlassContrast(frame: glass.bounds)
            contrast.isHUD = purpose == .volume
            contrast.wantsLayer = true
            contrast.layer?.cornerRadius = radius
            contrast.layer?.cornerCurve = .continuous
            contrast.layer?.masksToBounds = true
            contrast.addSubview(body)
            glass.contentView = contrast
            surface = glass
        } else {
            let fallback = PanelBackground(frame: NSRect(origin: .zero, size: requestedSize))
            fallback.opaqueFill = opaqueSurface
            fallback.material = purpose == .menu ? .popover : .hudWindow
            fallback.blendingMode = .behindWindow
            fallback.state = .active
            fallback.wantsLayer = true
            fallback.layer?.cornerRadius = radius
            fallback.layer?.cornerCurve = .continuous
            fallback.layer?.masksToBounds = true
            fallback.addSubview(body)
            surface = fallback
        }
        contentView = surface
        let container = body.superview ?? surface
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            body.topAnchor.constraint(equalTo: container.topAnchor),
            body.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        surface.layoutSubtreeIfNeeded()
    }

    func present(_ controller: NSViewController, size: NSSize, under button: NSStatusBarButton) {
        anchor = button
        requestedSize = size
        if hosted !== controller { install(controller) }
        position(size)
        if purpose == .menu {
            makeKeyAndOrderFront(nil)
        } else if !isVisible || fading {
            transition &+= 1
            fading = false
            let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !opaqueSurface
            if !isVisible {
                contentView?.layoutSubtreeIfNeeded()
                alphaValue = animate ? 0 : 1
                orderFrontRegardless()
            }
            if animate {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.10
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    animator().alphaValue = 1
                }
            } else { alphaValue = 1 }
        }
    }

    /// Keep the top edge pinned while artwork, volume or speaker rows change.
    func position(_ size: NSSize? = nil) {
        if let size { requestedSize = size }
        guard requestedSize.width > 0, requestedSize.height > 0,
              let anchor, let screen = anchor.window?.screen ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let rect = anchor.window?.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let center = rect?.midX ?? bounds.maxX
        let width = ceil(requestedSize.width)
        let height = ceil(requestedSize.height)
        let x = min(max(bounds.minX, center - width / 2), bounds.maxX - width)
        let next = NSRect(x: x.rounded(), y: bounds.maxY - height, width: width, height: height)
        if frame != next {
            setFrame(next, display: true)
            invalidateShadow()
        }
    }

    func hide(immediately: Bool = true) {
        transition &+= 1
        let token = transition
        if !immediately && purpose == .volume && isVisible && !opaqueSurface &&
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            fading = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, token == self.transition else { return }
                    self.hide()
                }
            }
            return
        }
        fading = false
        if isVisible { orderOut(nil) }
        alphaValue = 1
        hosted = nil
        contentView = nil
    }

    override func cancelOperation(_ sender: Any?) {
        if purpose == .menu { orderOut(nil) }
    }
}

private final class GlassContrast: NSView {
    var isHUD = false
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        let tint = isHUD ? NSColor.black.withAlphaComponent(0.34)
                         : NSColor.windowBackgroundColor.withAlphaComponent(0.48)
        layer?.backgroundColor = tint.cgColor
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

private final class PanelBackground: NSVisualEffectView {
    var opaqueFill = false
    override func updateLayer() {
        super.updateLayer()
        if opaqueFill {
            layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(1).cgColor
            layer?.borderWidth = 1
            layer?.borderColor = NSColor.secondaryLabelColor.cgColor
        }
    }
}
