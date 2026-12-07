import ServiceManagement
import SwiftUI

@main
struct MacClickerApp: App {
    @StateObject private var server = ClickerServer()

    var body: some Scene {
        // Shown at launch so first-time users see the code and the permission step.
        Window("קליקר", id: "main") {
            ServerPanel(server: server, showsQuit: false)
                .frame(width: 380)
                .environment(\.layoutDirection, .rightToLeft)
                .onAppear {
                    NSApp.activate(ignoringOtherApps: true)
                    #if DEBUG
                    DemoSnapshot.scheduleIfRequested()
                    DemoSnapshot.laserIfRequested(server.laser)
                    #endif
                }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
            ServerPanel(server: server, showsQuit: true)
                .frame(width: 360)
                .environment(\.layoutDirection, .rightToLeft)
        } label: {
            Image(nsImage: MenuBarIcon.image(attention: !server.accessibilityGranted))
        }
        .menuBarExtraStyle(.window)
    }

}

struct ServerPanel: View {
    @ObservedObject var server: ClickerServer
    let showsQuit: Bool
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !server.accessibilityGranted { accessibilityCard }
            pairingCard
            devicesSection
            laserCard
            footer
        }
        .padding(16)
        .background(AuroraBackground())
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark(size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("קליקר")
                    .font(.system(size: 17, weight: .bold))
                HStack(spacing: 2) {
                    PulseDot(color: statusColor, size: 6)
                    Text(statusText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
                .padding(.leading, -5)
            }
            Spacer()
            if server.commandCount > 0 {
                VStack(spacing: 0) {
                    Text("\(server.commandCount)")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("מעברים")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .help("שקופיות שהועברו מאז ההפעלה")
            }
        }
    }

    private var accessibilityCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("צריך הרשאת נגישות", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.amber)
            Text("בלי ההרשאה הזו אי אפשר להעביר שקופיות. בהגדרות המערכת ← פרטיות ואבטחה ← נגישות, מפעילים את \"קליקר\".")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            Button { server.requestAccessibility() } label: {
                Text("פתיחת ההגדרות")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .glassCapsule(tint: Theme.amber, strength: 0.5, interactive: true)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 18, tint: Theme.amber, strength: 0.25)
    }

    // MARK: Pairing code

    private var pairingCard: some View {
        VStack(spacing: 10) {
            HStack {
                Text("קוד חיבור לאייפון")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                Button { server.newPairingCode() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .glassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                .help("קוד חדש")
            }
            HStack(spacing: 6) {
                ForEach(Array(server.pairingCode.enumerated()), id: \.offset) { index, digit in
                    Text(String(digit))
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .frame(width: 38, height: 48)
                        .glass(radius: 12)
                    if index == server.pairingCode.count / 2 - 1 { Spacer().frame(width: 6) }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .textSelection(.enabled)
            Text("פותחים את \"קליקר\" באייפון, בוחרים את המק הזה ומקלידים את הקוד.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .glass(radius: 18)
    }

    // MARK: Devices

    @ViewBuilder
    private var devicesSection: some View {
        if !server.pairedDevices.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("מכשירים מוצמדים")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                ForEach(server.pairedDevices) { device in
                    let online = isOnline(device)
                    HStack(spacing: 10) {
                        Image(systemName: "iphone")
                            .font(.system(size: 14))
                            .frame(width: 30, height: 30)
                            .glassCircle(tint: online ? Theme.green : nil, strength: 0.4)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(device.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(online ? "מחובר עכשיו" : "לא מחובר")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(online ? Theme.green : .white.opacity(0.45))
                        }
                        Spacer()
                        Button(role: .destructive) { server.forget(device) } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 24, height: 24)
                                .glassCircle(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .help("ביטול ההצמדה")
                    }
                    .padding(8)
                    .glass(radius: 14)
                }
            }
        }
    }

    // MARK: Laser

    private var laserCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(server.laserTint.swiftUI.opacity(0.18))
                    Circle().fill(server.laserTint.swiftUI).frame(width: 8, height: 8)
                        .shadow(color: server.laserTint.swiftUI, radius: 5)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("מצביע לייזר").font(.system(size: 13, weight: .semibold))
                    Text("מחזיקים \"לייזר\" באייפון ומכוונים למסך")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Toggle("", isOn: $server.laserEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            if server.laserEnabled {
                HStack(spacing: 8) {
                    ForEach(LaserOverlay.Tint.allCases) { tint in
                        Button { server.laserTint = tint } label: {
                            Circle()
                                .fill(tint.swiftUI)
                                .frame(width: 18, height: 18)
                                .shadow(color: tint.swiftUI.opacity(0.8), radius: server.laserTint == tint ? 6 : 0)
                                .padding(3)
                                .overlay(Circle().strokeBorder(.white.opacity(server.laserTint == tint ? 0.9 : 0), lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        .help(tint.name)
                    }
                    Spacer()
                    Picker("", selection: $server.laserSize) {
                        Text("קטן").tag(0)
                        Text("בינוני").tag(1)
                        Text("גדול").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 150)
                }
                if NSScreen.screens.count > 1 {
                    Picker("מסך", selection: $server.laserDisplayID) {
                        Text("אוטומטי (מסך חיצוני)").tag(CGDirectDisplayID(0))
                        ForEach(NSScreen.screens, id: \.self) { screen in
                            Text(screen.localizedName).tag(LaserOverlay.displayID(of: screen))
                        }
                    }
                    .font(.system(size: 11))
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .glass(radius: 18, tint: server.laserEnabled ? server.laserTint.swiftUI : nil, strength: 0.15)
        .animation(.easeOut(duration: 0.2), value: server.laserEnabled)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Toggle("הפעלה עם הכניסה למחשב", isOn: $launchAtLogin)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.7))
                .onChange(of: launchAtLogin) { _, enabled in
                    do {
                        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            Spacer()
            if showsQuit {
                footerButton("חלון", icon: "macwindow") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
                footerButton("יציאה", icon: "power") { NSApp.terminate(nil) }
            }
        }
        .padding(.top, 2)
    }

    private func footerButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .glassCapsule(interactive: true)
        }
        .buttonStyle(.plain)
    }

    // MARK: Helpers

    private func isOnline(_ device: ClickerServer.PairedDevice) -> Bool {
        server.sessions.contains { $0.authenticated && $0.name == device.name }
    }

    private var statusColor: Color {
        switch server.listenerState {
        case .ready: return server.accessibilityGranted ? Theme.green : Theme.amber
        case .starting: return Theme.amber
        case .failed: return Theme.laser
        }
    }

    private var statusText: String {
        switch server.listenerState {
        case .starting: return "מתחיל..."
        case .failed: return "שגיאת רשת, מנסה שוב..."
        case .ready:
            let live = server.sessions.filter(\.authenticated).count
            if live > 0 { return live == 1 ? "אייפון מחובר" : "\(live) מכשירים מחוברים" }
            return "ממתין לאייפון · \"\(server.serviceName)\""
        }
    }
}

/// The brand mark as a menu bar template image (a "C" ring with a dot; a gap in the dot when attention is needed).
enum MenuBarIcon {
    static func image(attention: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let ring = NSBezierPath()
            ring.appendArc(withCenter: center, radius: 6.2, startAngle: 36, endAngle: 324)
            ring.lineWidth = 2.4
            ring.lineCapStyle = .round
            NSColor.black.setStroke()
            ring.stroke()
            NSColor.black.setFill()
            if attention {
                NSBezierPath(rect: NSRect(x: center.x - 0.9, y: center.y - 0.5, width: 1.8, height: 4)).fill()
                NSBezierPath(ovalIn: NSRect(x: center.x - 0.9, y: center.y - 3, width: 1.8, height: 1.8)).fill()
            } else {
                NSBezierPath(ovalIn: NSRect(x: center.x - 1.7, y: center.y - 1.7, width: 3.4, height: 3.4)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

extension LaserOverlay.Tint {
    var swiftUI: Color { Color(nsColor: color) }
}

#if DEBUG
/// App Store screenshots: `open Clicker.app --args -demoServiceName "MacBook Pro" -demoSnapshot 1`
/// writes the main window as PNG into the app's temporary directory.
enum DemoSnapshot {
    /// `-demoLaserDot 1`: sweeps the dot across the screen, then saves the overlay as laser-dot.png.
    static func laserIfRequested(_ laser: LaserOverlay) {
        guard UserDefaults.standard.bool(forKey: "demoLaserDot") else { return }
        var t = 0.0
        Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
            t += 1.0 / 60
            laser.show(x: 0.3 + 0.25 * t, y: 0.45 + 0.08 * sin(t * 4))
            if t > 1.6 {
                timer.invalidate()
                if let window = NSApp.windows.first(where: { $0.level == .screenSaver }) { save(window, as: "laser-dot.png") }
            }
        }
    }

    private typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    static func scheduleIfRequested() {
        guard UserDefaults.standard.bool(forKey: "demoSnapshot") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.level == .normal }) else { return }
            save(window, as: "clicker-window.png")
        }
    }

    static func save(_ window: NSWindow, as name: String) {
        do {
            // Capture the real composited window (Liquid Glass does not render through cacheDisplay).
            // An app may capture its own windows without the screen recording permission.
            guard let handle = dlopen(nil, RTLD_NOW), let sym = dlsym(handle, "CGWindowListCreateImage") else { return }
            let capture = unsafeBitCast(sym, to: WindowImage.self)
            // .null rect, optionIncludingWindow (8), boundsIgnoreFraming (1) | bestResolution (8)
            guard let image = capture(.null, 8, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue() else { return }
            let rep = NSBitmapImageRep(cgImage: image)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            NSLog("demo snapshot: %@", url.path)
        }
    }
}
#endif
