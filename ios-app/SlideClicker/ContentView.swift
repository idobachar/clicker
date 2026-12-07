import SwiftUI
import UIKit

enum AppLinks {
    /// Where people download the free Mac companion app.
    static let macDownload = URL(string: "https://idobachartau.github.io/clicker/")!
    static let macDownloadLabel = "idobachartau.github.io/clicker"
}

struct ContentView: View {
    @StateObject private var client = ClickerClient()
    @StateObject private var volume = VolumeButtonObserver()
    @StateObject private var laser = LaserPointer()
    #if PERSONAL_BUILD
    @StateObject private var lock = LockMonitor()
    @AppStorage("keepAliveWhenLocked") private var keepAliveWhenLocked = false
    #endif
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("volumeButtonsEnabled") private var volumeButtonsEnabled = false
    @AppStorage("laserSensitivity") private var laserSensitivity = 0.6
    @AppStorage("laserUseCalibration") private var laserUseCalibration = false
    @State private var commandCount = 0
    @State private var flash = false
    @State private var pocketMode = false
    @State private var savedBrightness: CGFloat?
    @State private var showSettings = false
    @State private var talkStart: Date?

    private let haptic = UIImpactFeedbackGenerator(style: .medium)
    private let warningHaptic = UINotificationFeedbackGenerator()

    var body: some View {
        ZStack {
            AuroraBackground(first: showsLaser && laser.isPointing ? Theme.laser : .indigo)
                .animation(.easeInOut(duration: 0.6), value: laser.isPointing)

            switch client.status {
            case .searching, .chooseMac, .noPermission:
                MacPickerView(client: client)
            case let .needsCode(name):
                CodeEntryView(client: client, macName: name)
            case .connecting, .connected:
                clicker
            }

            if pocketMode { pocketOverlay }

            // Must be in the hierarchy (not hidden) so iOS shows no volume HUD.
            VolumeViewHost(observer: volume)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            volume.onPress = { direction in fire(direction == .up ? "next" : "prev") }
            #if PERSONAL_BUILD
            volume.keepAliveWhenLocked = keepAliveWhenLocked
            lock.appBecameActive()
            #endif
            volume.activate()
            client.start()
            haptic.prepare()
            laser.send = { [weak client] line in client?.sendLaser(line) }
            configureLaser()
            updateArming()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "demoPointing") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { laser.begin() }
            }
            if UserDefaults.standard.bool(forKey: "demoTimer") {
                talkStart = Date().addingTimeInterval(-754); commandCount = 14
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                UIApplication.shared.isIdleTimerDisabled = true
                #if PERSONAL_BUILD
                lock.appBecameActive()
                #endif
                volume.activate()
                client.refresh()
                if pocketMode { dimScreen() }
            case .background:
                restoreBrightness()
                #if PERSONAL_BUILD
                lock.appEnteredBackground()
                #endif
                // Make sure the user's volume is restored before iOS suspends us.
                let task = UIApplication.shared.beginBackgroundTask()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    UIApplication.shared.endBackgroundTask(task)
                }
            default:
                break
            }
            updateArming()
            updateLaser()
        }
        .onChange(of: volumeButtonsEnabled) { _, _ in updateArming() }
        .onChange(of: client.status) { _, _ in updateArming(); updateLaser() }
        .onChange(of: client.laserSupported) { _, _ in updateLaser() }
        .onChange(of: pocketMode) { _, _ in updateLaser() }
        .onChange(of: client.screenAspect) { _, _ in configureLaser() }
        .onChange(of: laserSensitivity) { _, _ in configureLaser() }
        .onChange(of: laserUseCalibration) { _, _ in configureLaser() }
        #if PERSONAL_BUILD
        .onChange(of: keepAliveWhenLocked) { _, newValue in
            volume.keepAliveWhenLocked = newValue
            updateArming()
        }
        .onChange(of: lock.mayBeLocked) { _, _ in updateArming() }
        #endif
        .statusBarHidden(pocketMode)
        .persistentSystemOverlays(pocketMode ? .hidden : .automatic)
    }

    // MARK: Main clicker screen

    private var clicker: some View {
        VStack(spacing: 14) {
            statusBar
            hud
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            nextPad
            HStack(spacing: 14) {
                prevPad
                if showsLaser { laserTrigger }
            }
            .frame(height: 128)
            footer
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                PulseDot(color: isConnected ? Theme.green : Theme.amber)
                VStack(alignment: .leading, spacing: 0) {
                    Text(statusTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(statusSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 6)
            .padding(.trailing, 16)
            .frame(height: 48)
            .glassCapsule()
            Spacer(minLength: 0)
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 48, height: 48)
                    .glassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("הגדרות")
        }
    }

    // MARK: HUD (timer, or the live laser preview)

    @ViewBuilder
    private var hud: some View {
        if laser.isPointing {
            LaserPreview(position: laser.position, aspect: client.screenAspect)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        } else {
            sessionHUD
                .transition(.opacity)
        }
    }

    private var sessionHUD: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 4) {
                Text(isConnected ? (talkStart == nil ? "מוכן להתחיל" : "זמן מצגת") : "מתחבר...")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(elapsedText(at: context.date))
                    .font(.system(size: 72, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .environment(\.layoutDirection, .leftToRight)
                Text("\(commandCount) מעברים")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .scaleEffect(flash ? 1.06 : 1)
                    .animation(.spring(duration: 0.25), value: flash)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.6) {
            withAnimation { talkStart = nil; commandCount = 0 }
            haptic.impactOccurred()
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("לחיצה ארוכה מאפסת את הטיימר")
    }

    private func elapsedText(at date: Date) -> String {
        let seconds = Int(talkStart.map { date.timeIntervalSince($0) } ?? 0)
        let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    // MARK: Pads

    private var nextPad: some View {
        Button { fire("next") } label: {
            VStack(spacing: 8) {
                Image(systemName: "chevron.forward")
                    .font(.system(size: 56, weight: .medium))
                Text("הבא")
                    .font(.title.weight(.semibold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPadStyle(tint: Theme.accent, strength: 0.55, radius: 38))
        .disabled(!isConnected)
        .accessibilityLabel("השקופית הבאה")
    }

    private var prevPad: some View {
        Button { fire("prev") } label: {
            VStack(spacing: 6) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 28, weight: .medium))
                Text("הקודם")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPadStyle(tint: nil, radius: 32))
        .disabled(!isConnected)
        .accessibilityLabel("השקופית הקודמת")
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Button { enterPocketMode() } label: {
                Label("מצב כיס", systemImage: "moon.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .frame(height: 40)
                    .glassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            Text(hint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(minHeight: 30)
        }
    }

    // MARK: Laser pointer

    private var showsLaser: Bool { client.laserSupported && laser.isAvailable }

    /// Hold to show the dot on the Mac, move the phone to move it, let go to hide it.
    private var laserTrigger: some View {
        let on = laser.isPointing
        return VStack(spacing: 6) {
            ZStack {
                Circle().stroke(.white.opacity(on ? 0.9 : 0.5), lineWidth: 2).frame(width: 34, height: 34)
                Circle().fill(on ? .white : Theme.laser).frame(width: 12, height: 12)
            }
            .scaleEffect(on ? 1.12 : 1)
            .frame(height: 40)
            Text(on ? "מצביע" : "לייזר")
                .font(.headline)
            Text("להחזיק ולכוון")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.65))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glass(radius: 32, tint: Theme.laser, strength: on ? 0.75 : 0.35, interactive: true)
        .scaleEffect(on ? 0.97 : 1)
        .animation(.spring(duration: 0.25, bounce: 0.35), value: on)
        .opacity(isConnected ? 1 : 0.4)
        .contentShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard isConnected, !laser.isPointing else { return }
                    withAnimation(.spring(duration: 0.3)) { laser.begin() }
                    haptic.impactOccurred()
                    haptic.prepare()
                }
                .onEnded { _ in withAnimation(.easeOut(duration: 0.2)) { laser.end() } }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("מצביע לייזר")
        .accessibilityHint("להחזיק ולהזיז את האייפון כדי להזיז נקודה על המסך של המק")
        .accessibilityAddTraits(.isButton)
    }

    private func configureLaser() {
        laser.aspect = client.screenAspect
        laser.span = 75 - 50 * laserSensitivity   // 25°…75° across the screen
        laser.useCalibration = laserUseCalibration
    }

    /// The sensors run only while the laser can actually be used.
    private func updateLaser() {
        if showsLaser && isConnected && scenePhase == .active && !pocketMode {
            laser.activate()
        } else {
            laser.deactivate()
        }
    }

    private var hint: String {
        if !isConnected { return "מחפש את המק..." }
        if showsLaser {
            return laser.isPointing
                ? "מזיזים את האייפון והנקודה זזה על המסך. עוזבים כדי להסתיר"
                : "מכוונים את ראש האייפון למסך ומחזיקים את \"לייזר\""
        }
        return volumeButtonsEnabled
            ? "אפשר גם בכפתורי הווליום: למעלה = הבא, למטה = הקודם"
            : "במק: מסך מלא במצגת ולחיצה אחת בתוכה"
    }

    // MARK: Settings

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("שליטה בכפתורי הווליום", isOn: $volumeButtonsEnabled)
                } footer: {
                    Text("כשהאפשרות פועלת והאפליקציה פתוחה ומחוברת, עוצמה למעלה = הבא ועוצמה למטה = הקודם. כשיוצאים מהאפליקציה הכפתורים חוזרים לפעול כרגיל.")
                }
                #if PERSONAL_BUILD
                Section {
                    Toggle("גם כשהאייפון נעול (ניסיוני)", isOn: $keepAliveWhenLocked)
                        .disabled(!volumeButtonsEnabled)
                } footer: {
                    Text("גרסה אישית בלבד, לא קיים בגרסת האפסטור.")
                }
                #endif
                if showsLaser {
                    Section {
                        VStack(alignment: .leading) {
                            Text("רגישות")
                            HStack {
                                Image(systemName: "tortoise")
                                Slider(value: $laserSensitivity, in: 0...1)
                                Image(systemName: "hare")
                            }
                        }
                        Toggle("מצב מכויל", isOn: $laserUseCalibration)
                        if laserUseCalibration {
                            Button {
                                laser.calibrate()
                                haptic.impactOccurred()
                            } label: {
                                Label(laser.isCalibrated ? "כיול מחדש" : "כיול עכשיו", systemImage: "scope")
                            }
                        }
                    } header: {
                        Text("מצביע לייזר")
                    } footer: {
                        Text(laserUseCalibration
                             ? "מכוונים את ראש האייפון למרכז המסך ולוחצים \"כיול\". מעכשיו הנקודה מופיעה איפה שמכוונים. אם היא זזה עם הזמן, מכיילים שוב."
                             : "בכל לחיצה הנקודה מתחילה במרכז המסך וזזה יחד עם האייפון.")
                    }
                }
                Section {
                    if case let .connected(name) = client.status {
                        LabeledContent("מחובר ל", value: name)
                    }
                    Button("החלפת מק") { showSettings = false; client.showMacList() }
                    Button("ביטול ההצמדה למק הזה", role: .destructive) { showSettings = false; client.unpairCurrent() }
                }
                Section("איך משתמשים") {
                    Text("1. מתקינים במק את \"קליקר למק\" (חינם) ומאשרים לו הרשאת נגישות.")
                    Text("2. האייפון והמק על אותה רשת Wi‑Fi, או ש-Wi‑Fi ו-Bluetooth דלוקים בשניהם.")
                    Text("3. במצגת: מסך מלא ולחיצה אחת בתוכה כדי שהחלון יהיה בפוקוס.")
                    Link("להורדת האפליקציה למק", destination: AppLinks.macDownload)
                }
            }
            .navigationTitle("הגדרות")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("סיום") { showSettings = false } }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    // MARK: Pocket mode

    /// Black overlay at minimum brightness.
    /// With volume control on: touches are ignored (buttons do the work).
    /// Without it: tap = next, swipe = previous. Long press exits in both cases.
    private var pocketOverlay: some View {
        ZStack {
            Color.black
            VStack(spacing: 8) {
                Text("\(commandCount)")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                Circle().fill((isConnected ? Theme.green : Theme.amber).opacity(0.35)).frame(width: 10, height: 10)
                Text(volumeButtonsEnabled
                     ? "לחיצה ארוכה ליציאה"
                     : "הקשה = הבא · החלקה = הקודם\nלחיצה ארוכה ליציאה")
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white.opacity(0.18))
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.8) { exitPocketMode() }
        .gesture(
            DragGesture(minimumDistance: 40).onEnded { value in
                guard !volumeButtonsEnabled, abs(value.translation.width) > abs(value.translation.height) else { return }
                fire("prev")
            }
        )
        .onTapGesture { if !volumeButtonsEnabled { fire("next") } }
        .transition(.opacity)
    }

    private var screen: UIScreen? {
        (UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)?.screen
    }

    private func enterPocketMode() {
        withAnimation(.easeInOut(duration: 0.25)) { pocketMode = true }
        haptic.impactOccurred()
        dimScreen()
    }

    private func exitPocketMode() {
        withAnimation(.easeInOut(duration: 0.25)) { pocketMode = false }
        restoreBrightness()
        haptic.impactOccurred()
    }

    private func dimScreen() {
        guard let screen else { return }
        if savedBrightness == nil { savedBrightness = screen.brightness }
        screen.brightness = 0
    }

    private func restoreBrightness() {
        guard let screen, let saved = savedBrightness else { return }
        screen.brightness = saved
        savedBrightness = nil
    }

    // MARK: Arming

    /// The volume buttons control the slides only if the user turned that on, while connected,
    /// and while this app is on screen (personal build: also while locked).
    private func updateArming() {
        guard volumeButtonsEnabled else { return volume.setArmed(false) }
        let foreground = scenePhase == .active
        #if PERSONAL_BUILD
        let lockedMode = keepAliveWhenLocked && !foreground && lock.mayBeLocked
        #else
        let lockedMode = false
        #endif
        volume.setArmed(isConnected && (foreground || lockedMode))
    }

    // MARK: Logic

    private func fire(_ command: String) {
        if client.send(command) {
            if talkStart == nil { talkStart = Date() }
            withAnimation { commandCount += 1 }
            haptic.impactOccurred()
            haptic.prepare()
            flash.toggle()
        } else {
            warningHaptic.notificationOccurred(.error)
        }
    }

    private var isConnected: Bool {
        if case .connected = client.status { return true }
        return false
    }

    private var statusSubtitle: String {
        switch client.status {
        case .connected:
            if volumeButtonsEnabled { return volume.isArmed ? "מחובר · כפתורי הווליום פעילים" : "מחובר" }
            return "מחובר ומוכן"
        default: return "רגע..."
        }
    }

    private var statusTitle: String {
        switch client.status {
        case let .connected(name): return name
        case let .connecting(name): return "מתחבר ל-\(name)"
        default: return "מחפש מק"
        }
    }
}

// MARK: - Live laser preview

/// A small glass copy of the Mac's screen with the dot where it is right now.
struct LaserPreview: View {
    let position: CGPoint?
    let aspect: Double

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let width = min(geo.size.width, height * aspect)
            let frame = CGSize(width: width, height: width / aspect)
            ZStack {
                if let p = position {
                    let point = CGPoint(x: p.x * frame.width, y: p.y * frame.height)
                    Circle()
                        .fill(RadialGradient(colors: [Theme.laser.opacity(0.7), .clear], center: .center,
                                             startRadius: 0, endRadius: 22))
                        .frame(width: 44, height: 44)
                        .position(point)
                    Circle()
                        .fill(.white)
                        .frame(width: 9, height: 9)
                        .position(point)
                } else {
                    ProgressView()
                }
            }
            .frame(width: frame.width, height: frame.height)
            .glass(radius: 18)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityLabel("תצוגה חיה של מיקום הנקודה על המסך")
    }
}

/// Rings that keep expanding outwards, like a radar looking for the Mac.
struct RadarSearch: View {
    var color: Color = Theme.accent
    var symbol = "laptopcomputer"
    @State private var animate = false

    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle()
                    .stroke(color.opacity(animate ? 0 : 0.5), lineWidth: 1.5)
                    .scaleEffect(animate ? 1 : 0.35)
                    .animation(.easeOut(duration: 2.6).repeatForever(autoreverses: false).delay(Double(i) * 0.85), value: animate)
            }
            Image(systemName: symbol)
                .font(.system(size: 36, weight: .regular))
                .frame(width: 96, height: 96)
                .glassCircle(tint: color, strength: 0.3)
        }
        .frame(width: 220, height: 220)
        .onAppear { animate = true }
    }
}

// MARK: - Choose a Mac

struct MacPickerView: View {
    @ObservedObject var client: ClickerClient

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 20)
            RadarSearch(color: client.status == .noPermission ? Theme.amber : Theme.accent)

            if client.status == .noPermission {
                VStack(spacing: 14) {
                    Text("צריך גישה לרשת המקומית")
                        .font(.system(size: 26, weight: .bold))
                    Text("בלי ההרשאה הזו האייפון לא יכול למצוא את המק.\nהגדרות ← פרטיות ואבטחה ← רשת מקומית ← \"קליקר\"")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        Text("פתיחת ההגדרות")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(GlassPadStyle(tint: Theme.amber, strength: 0.5, radius: 27))
                }
            } else if client.macs.isEmpty {
                VStack(spacing: 12) {
                    Text("מחפש את המק שלך")
                        .font(.system(size: 26, weight: .bold))
                    Text("פותחים במק את אפליקציית \"קליקר\" (חינם).\nהאייפון והמק צריכים להיות על אותה רשת Wi‑Fi.")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                    Link(destination: AppLinks.macDownload) {
                        Label("אין לך עדיין? להורדה למק", systemImage: "arrow.down.circle")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 18)
                            .frame(height: 42)
                            .glassCapsule(interactive: true)
                    }
                    .padding(.top, 6)
                }
            } else {
                VStack(spacing: 10) {
                    Text("בוחרים מק")
                        .font(.system(size: 26, weight: .bold))
                        .padding(.bottom, 6)
                    ForEach(client.macs) { mac in
                        Button { client.choose(mac) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "laptopcomputer")
                                    .font(.system(size: 20))
                                    .frame(width: 46, height: 46)
                                    .glassCircle(tint: Theme.accent, strength: 0.4)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mac.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                                    Text(mac.isPaired ? "מוכר · מתחבר אוטומטית" : "חדש · צריך קוד מהמק")
                                        .font(.system(size: 12))
                                        .foregroundStyle(mac.isPaired ? Theme.green : .white.opacity(0.5))
                                }
                                Spacer()
                                Image(systemName: "chevron.forward").foregroundStyle(.white.opacity(0.4))
                            }
                            .padding(12)
                            .glass(radius: 26, interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer()
            Spacer()
        }
        .padding(24)
    }
}

// MARK: - Enter the Mac's code

struct CodeEntryView: View {
    @ObservedObject var client: ClickerClient
    let macName: String
    @State private var code = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 20)
            Image(systemName: "lock.shield")
                .font(.system(size: 36))
                .frame(width: 96, height: 96)
                .glassCircle(tint: Theme.secondary, strength: 0.35)
            VStack(spacing: 8) {
                Text("חיבור אל")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Text(macName)
                    .font(.system(size: 26, weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text("מקלידים את הקוד שמופיע בחלון של קליקר במק")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
            }
            digitBoxes
                .onTapGesture { focused = true }
            if let error = client.pairingError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.laser)
                    .multilineTextAlignment(.center)
            }
            Button("מק אחר") { client.showMacList() }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Spacer()
            Spacer()
        }
        .padding(24)
        .onAppear { focused = true }
        .onChange(of: client.pairingError) { _, error in if error != nil { code = "" } }
    }

    private var digitBoxes: some View {
        let digits = Array(code)
        return ZStack {
            // The real input, invisible; the boxes only show what was typed.
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($focused)
                .opacity(0.02)
                .onChange(of: code) { _, newValue in
                    let clean = String(newValue.filter(\.isNumber).prefix(ClickerProtocol.codeLength))
                    if clean != newValue { code = clean }
                    if clean.count == ClickerProtocol.codeLength { client.submitCode(clean) }
                }
            HStack(spacing: 8) {
                ForEach(0..<ClickerProtocol.codeLength, id: \.self) { i in
                    let active = focused && i == min(digits.count, ClickerProtocol.codeLength - 1)
                    Text(i < digits.count ? String(digits[i]) : "")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .frame(width: 46, height: 60)
                        .glass(radius: 14, tint: active ? Theme.accent : nil, strength: 0.4)
                        .animation(.easeOut(duration: 0.15), value: active)
                    if i == ClickerProtocol.codeLength / 2 - 1 { Spacer().frame(width: 6) }
                }
            }
            .allowsHitTesting(false)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

#Preview {
    ContentView()
        .environment(\.layoutDirection, .rightToLeft)
}
