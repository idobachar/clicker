import AppKit
import QuartzCore

/// Draws the "laser" dot in a transparent, click-through window above everything
/// (including full-screen Keynote / PowerPoint). It never moves the real mouse
/// pointer, so it needs no extra permission and works inside the App Sandbox.
final class LaserOverlay {
    /// 0 = automatic (an external display if there is one, otherwise the main screen).
    var preferredDisplayID: CGDirectDisplayID = 0

    private var window: NSPanel?
    private let dot = CALayer()
    private let core = CALayer()
    private var hideWork: DispatchWorkItem?
    private var visibleScreenID: CGDirectDisplayID?
    private(set) var isVisible = false

    /// Width / height of the screen the dot will be drawn on.
    var aspect: Double {
        let frame = targetScreen()?.frame ?? CGRect(x: 0, y: 0, width: 16, height: 10)
        return frame.height > 0 ? frame.width / frame.height : 1.6
    }

    /// x, y in 0…1 from the top-left corner of the target screen.
    func show(x: Double, y: Double) {
        guard x.isFinite, y.isFinite, let screen = targetScreen() else { return }
        let window = window ?? makeWindow()
        let id = Self.displayID(of: screen)
        if visibleScreenID != id || window.frame != screen.frame {
            window.setFrame(screen.frame, display: false)
            visibleScreenID = id
        }
        let size = window.frame.size
        let point = CGPoint(x: min(max(x, 0), 1) * size.width, y: (1 - min(max(y, 0), 1)) * size.height)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.position = point
        CATransaction.commit()

        if !isVisible {
            isVisible = true
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; window.animator().alphaValue = 1 }
        }
        // If the iPhone goes quiet (connection lost, app closed), hide the dot by itself.
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        hideWork = nil
        guard isVisible, let window else { return }
        isVisible = false
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; window.animator().alphaValue = 0 }) { [weak self] in
            guard let self, !self.isVisible else { return }
            window.orderOut(nil)
        }
    }

    // MARK: Screens

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        if preferredDisplayID != 0, let chosen = screens.first(where: { Self.displayID(of: $0) == preferredDisplayID }) {
            return chosen
        }
        // Slides usually go to the projector / external display.
        if screens.count > 1, let external = screens.first(where: { CGDisplayIsBuiltin(Self.displayID(of: $0)) == 0 }) {
            return external
        }
        return NSScreen.main ?? screens.first
    }

    // MARK: Window

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let view = NSView()
        view.wantsLayer = true
        panel.contentView = view

        let red = NSColor(red: 1, green: 0.12, blue: 0.1, alpha: 1).cgColor
        let diameter: CGFloat = 26
        dot.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        dot.cornerRadius = diameter / 2
        dot.backgroundColor = red.copy(alpha: 0.85)
        dot.shadowColor = red
        dot.shadowOpacity = 1
        dot.shadowRadius = 14
        dot.shadowOffset = .zero

        let coreSize: CGFloat = 10
        core.bounds = CGRect(x: 0, y: 0, width: coreSize, height: coreSize)
        core.cornerRadius = coreSize / 2
        core.position = CGPoint(x: diameter / 2, y: diameter / 2)
        core.backgroundColor = NSColor(red: 1, green: 0.85, blue: 0.8, alpha: 1).cgColor
        dot.addSublayer(core)
        view.layer?.addSublayer(dot)

        window = panel
        return panel
    }
}
