import AppKit
import QuartzCore

/// Draws the "laser" dot in a transparent, click-through window above everything
/// (including full-screen Keynote / PowerPoint). It never moves the real mouse
/// pointer, so it needs no extra permission and works inside the App Sandbox.
///
/// The dot is a bright core inside a colored glow with a thin ring, and leaves a short
/// fading tail when it moves (the tail folds back into the dot when it stops).
final class LaserOverlay {
    enum Tint: String, CaseIterable, Identifiable {
        case red, green, cyan, violet
        var id: String { rawValue }

        var color: NSColor {
            switch self {
            case .red: return NSColor(red: 1, green: 0.16, blue: 0.26, alpha: 1)
            case .green: return NSColor(red: 0.22, green: 1, blue: 0.5, alpha: 1)
            case .cyan: return NSColor(red: 0.22, green: 0.86, blue: 1, alpha: 1)
            case .violet: return NSColor(red: 0.72, green: 0.46, blue: 1, alpha: 1)
            }
        }

        var name: String {
            switch self {
            case .red: return L("אדום", "Red")
            case .green: return L("ירוק", "Green")
            case .cyan: return L("תכלת", "Cyan")
            case .violet: return L("סגול", "Violet")
            }
        }
    }

    /// 0 = automatic (an external display if there is one, otherwise the main screen).
    var preferredDisplayID: CGDirectDisplayID = 0
    var tint: Tint = .red { didSet { applyStyle() } }
    /// 1 = normal; 0.75 small, 1.35 large.
    var scale: CGFloat = 1 { didSet { applyStyle() } }

    private var window: NSPanel?
    private let dot = CALayer()
    private let glow = CALayer()
    private let ring = CALayer()
    private let core = CALayer()
    private var trail: [CALayer] = []
    private var trailTimer: Timer?
    private var target = CGPoint.zero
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
        target = point

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.position = point
        if !isVisible { trail.forEach { $0.position = point } }
        CATransaction.commit()

        if !isVisible {
            isVisible = true
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; window.animator().alphaValue = 1 }
            popIn()
            startTrail()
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
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.18; window.animator().alphaValue = 0 }) { [weak self] in
            guard let self, !self.isVisible else { return }
            window.orderOut(nil)
            self.trailTimer?.invalidate()
            self.trailTimer = nil
        }
    }

    /// Shows the dot in the middle of the screen for a moment (preview after changing the style).
    func preview() {
        show(x: 0.5, y: 0.5)
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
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

    // MARK: Animation

    private func popIn() {
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.3
        pop.toValue = 1
        pop.duration = 0.22
        pop.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.4, 0.4, 1)
        dot.add(pop, forKey: "pop")

        let flare = CABasicAnimation(keyPath: "transform.scale")
        flare.fromValue = 1
        flare.toValue = 2.6
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.9
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [flare, fade]
        group.duration = 0.45
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(group, forKey: "flare")
    }

    /// Each tail segment chases the one in front of it, so the tail folds in when the dot stops.
    private func startTrail() {
        trailTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            var leader = self.target
            for layer in self.trail {
                let p = layer.position
                let next = CGPoint(x: p.x + (leader.x - p.x) * 0.55, y: p.y + (leader.y - p.y) * 0.55)
                layer.position = next
                leader = next
            }
            CATransaction.commit()
        }
        RunLoop.main.add(timer, forMode: .common)
        trailTimer = timer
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

        trail = (0..<10).map { _ in CALayer() }
        trail.reversed().forEach { view.layer?.addSublayer($0) }
        dot.addSublayer(glow)
        dot.addSublayer(ring)
        dot.addSublayer(core)
        view.layer?.addSublayer(dot)
        applyStyle()

        window = panel
        return panel
    }

    private func applyStyle() {
        let color = tint.color.cgColor
        let d = 26 * scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        dot.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        let center = CGPoint(x: d / 2, y: d / 2)

        glow.bounds = dot.bounds
        glow.position = center
        glow.cornerRadius = d / 2
        glow.backgroundColor = color.copy(alpha: 0.75)
        glow.shadowColor = color
        glow.shadowOpacity = 1
        glow.shadowRadius = 16 * scale
        glow.shadowOffset = .zero

        let ringSize = d * 1.55
        ring.bounds = CGRect(x: 0, y: 0, width: ringSize, height: ringSize)
        ring.position = center
        ring.cornerRadius = ringSize / 2
        ring.borderWidth = 1.5
        ring.borderColor = color.copy(alpha: 0.55)
        ring.backgroundColor = nil

        let c = d * 0.38
        core.bounds = CGRect(x: 0, y: 0, width: c, height: c)
        core.position = center
        core.cornerRadius = c / 2
        core.backgroundColor = NSColor.white.cgColor
        core.shadowColor = NSColor.white.cgColor
        core.shadowOpacity = 0.9
        core.shadowRadius = 3
        core.shadowOffset = .zero

        for (i, layer) in trail.enumerated() {
            let f = 1 - CGFloat(i + 1) / CGFloat(trail.count + 1)
            let s = d * (0.35 + 0.5 * f)
            layer.bounds = CGRect(x: 0, y: 0, width: s, height: s)
            layer.cornerRadius = s / 2
            layer.backgroundColor = color.copy(alpha: 0.5 * f)
            layer.shadowColor = color
            layer.shadowOpacity = Float(0.8 * f)
            layer.shadowRadius = 8 * scale
            layer.shadowOffset = .zero
        }
        CATransaction.commit()
    }
}
