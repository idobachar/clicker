import AppKit
import SwiftUI

/// A small, short-lived confirmation at the bottom of the slides screen when a hand gesture
/// on the iPhone changed the slide. The presenter is facing away from the phone, so this is
/// how they know the gesture was read. Click-through, never takes focus from the presentation.
final class GestureToast {
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?
    private let size = CGSize(width: 132, height: 64)

    func show(next: Bool, on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main else { return }
        let panel = self.panel ?? makePanel()
        panel.contentView = NSHostingView(rootView: ToastView(next: next))
        let frame = screen.frame
        panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.minY + frame.height * 0.06,
                              width: size.width, height: size.height), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; panel.animator().alphaValue = 0 },
                                                 completionHandler: { panel.orderOut(nil) })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func makePanel() -> NSPanel {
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
        self.panel = panel
        return panel
    }
}

private struct ToastView: View {
    let next: Bool

    var body: some View {
        HStack(spacing: 10) {
            if !next { chevron }
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 22, weight: .semibold))
            if next { chevron }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Capsule().fill(.black.opacity(0.55)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
        .environment(\.layoutDirection, .leftToRight)
    }

    private var chevron: some View {
        Image(systemName: next ? "chevron.right" : "chevron.left")
            .font(.system(size: 24, weight: .bold))
    }
}
