import SwiftUI
import UIKit

enum AppLinks {
    /// Where people download the free Mac companion app.
    static let macDownload = URL(string: "https://idobachar.github.io/clicker/")!
    static let macDownloadLabel = "idobachar.github.io/clicker"
}

struct ContentView: View {
    @AppStorage(Lang.key) private var appLanguage = AppLanguage.system.rawValue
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
    @State private var showGestures = false
    @State private var talkStart: Date?

    private let haptic = UIImpactFeedbackGenerator(style: .medium)
    private let warningHaptic = UINotificationFeedbackGenerator()

    var body: some View {
        ZStack {
            AuroraBackground(first: showsLaser && laser.isPointing ? Theme.laser : .indigo)
                .animation(.easeInOut(duration: 0.6), value: laser.isPointing)

            Group {
            switch client.status {
            case .searching, .chooseMac, .noPermission:
                MacPickerView(client: client)
            case let .needsCode(name):
                CodeEntryView(client: client, macName: name)
            case .connecting, .connected:
                clicker
            }
            }
            .id(appLanguage)

            if pocketMode { pocketOverlay }

            // Must be in the hierarchy (not hidden) so iOS shows no volume HUD.
            VolumeViewHost(observer: volume)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .fullScreenCover(isPresented: $showGestures) {
            GestureControlView(isConnected: isConnected, macName: connectedName,
                               send: { command in fire(command, gesture: true) },
                               onClose: { showGestures = false })
        }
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
            if UserDefaults.standard.bool(forKey: "demoGestures") { showGestures = true }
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
    //
    // Two big zones: the top two thirds is "next", the bottom third is "previous".
    // The laser button floats on the seam between them, under the thumb.

    private var clicker: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let total = geo.size.height + insets.top + insets.bottom
            let gap: CGFloat = 6
            let split = (total - gap * 3) * 0.62
            ZStack(alignment: .top) {
                VStack(spacing: gap) {
                    nextZone(topInset: insets.top)
                        .frame(height: split)
                    prevZone(bottomInset: insets.bottom)
                }
                .padding(gap)
                if showsLaser {
                    laserTrigger
                        .offset(y: gap + split - 46)
                }
            }
            .ignoresSafeArea()
        }
    }

    private func nextZone(topInset: CGFloat) -> some View {
        Button { fire("next") } label: {
            VStack(spacing: 0) {
                topBar
                    .padding(.top, max(topInset - 4, 12))
                    .padding(.horizontal, 22)
                Spacer(minLength: 0)
                if laser.isPointing {
                    LaserPreview(position: laser.position, aspect: client.screenAspect)
                        .frame(height: 170)
                        .padding(.horizontal, 36)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 96, weight: .light))
                        Text(L("הבא", "Next"))
                            .font(.title2.weight(.semibold))
                    }
                    .transition(.opacity)
                }
                Spacer(minLength: 0)
                Spacer(minLength: 0).frame(height: showsLaser ? 50 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlassPadStyle(tint: laser.isPointing ? Theme.laser : Theme.accent, strength: 0.72, radius: 50))
        .disabled(!isConnected)
        .accessibilityLabel(L("השקופית הבאה", "Next slide"))
    }

    private func prevZone(bottomInset: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Button { fire("prev") } label: {
                VStack(spacing: 4) {
                    Spacer(minLength: 0).frame(height: showsLaser ? 40 : 0)
                    Image(systemName: "chevron.left")
                        .font(.system(size: 40, weight: .light))
                    Text(L("הקודם", "Back"))
                        .font(.headline)
                }
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(GlassPadStyle(tint: nil, radius: 50))
            .disabled(!isConnected)
            .accessibilityLabel(L("השקופית הקודמת", "Previous slide"))

            HStack {
                cornerButton("gearshape.fill", label: L("הגדרות", "Settings")) { showSettings = true }
                Spacer()
                cornerButton("hand.raised.fill", label: L("תנועות ידיים", "Hand gestures")) { showGestures = true }
                Spacer()
                cornerButton("moon.fill", label: L("מצב כיס", "Pocket mode")) { enterPocketMode() }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, max(bottomInset - 6, 16))
        }
    }

    private func cornerButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .glassCircle(interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Connected Mac on one side, the talk timer on the other.
    private var topBar: some View {
        HStack(spacing: 4) {
            PulseDot(color: isConnected ? Theme.green : Theme.amber, size: 7)
            Text(statusTitle)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            Spacer(minLength: 12)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(talkStart == nil ? "--:--" : elapsedText(at: context.date))
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .monospacedDigit()
                    .environment(\.layoutDirection, .leftToRight)
            }
            .opacity(isConnected ? 1 : 0)
        }
        .foregroundStyle(.white.opacity(0.85))
        .accessibilityElement(children: .combine)
    }

    // MARK: Laser pointer

    private var showsLaser: Bool { client.laserSupported && laser.isAvailable }

    /// Hold to show the dot on the Mac, move the phone to move it, let go to hide it.
    private var laserTrigger: some View {
        let on = laser.isPointing
        return ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(red: 1, green: 0.32, blue: 0.36), Color(red: 0.86, green: 0.1, blue: 0.2)],
                                     startPoint: .top, endPoint: .bottom))
            Circle().stroke(.white.opacity(0.95), lineWidth: 2.5).frame(width: on ? 40 : 30)
            Circle().fill(.white).frame(width: on ? 14 : 11)
        }
        .frame(width: 92, height: 92)
        .overlay(Circle().stroke(Theme.ink, lineWidth: 6))
        .shadow(color: Theme.laser.opacity(on ? 0.8 : 0.45), radius: on ? 30 : 18)
        .scaleEffect(on ? 1.08 : 1)
        .animation(.spring(duration: 0.3, bounce: 0.4), value: on)
        .opacity(isConnected ? 1 : 0.4)
        .contentShape(Circle())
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
        .accessibilityLabel(L("מצביע לייזר", "Laser pointer"))
        .accessibilityHint(L("להחזיק ולהזיז את האייפון כדי להזיז נקודה על המסך של המק", "Hold and move the iPhone to move a dot on the Mac screen"))
        .accessibilityAddTraits(.isButton)
    }

    private func elapsedText(at date: Date) -> String {
        let seconds = Int(talkStart.map { date.timeIntervalSince($0) } ?? 0)
        let h = seconds / 3600, m = seconds / 60 % 60, sec = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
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
        if !isConnected { return L("מחפש את המק...", "Looking for the Mac...") }
        if showsLaser {
            return laser.isPointing
                ? L("מזיזים את האייפון והנקודה זזה על המסך. עוזבים כדי להסתיר", "Move the iPhone and the dot follows. Let go to hide it")
                : L("מכוונים את ראש האייפון למסך ומחזיקים את \"לייזר\"", "Point the top of the iPhone at the screen and hold \"Laser\"")
        }
        return volumeButtonsEnabled
            ? L("אפשר גם בכפתורי הווליום: למעלה = הבא, למטה = הקודם", "Volume buttons work too: up = next, down = back")
            : L("במק: מסך מלא במצגת ולחיצה אחת בתוכה", "On the Mac: start the slideshow full screen and click inside it once")
    }

    // MARK: Settings

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $appLanguage) {
                        ForEach(AppLanguage.allCases) { Text($0.title).tag($0.rawValue) }
                    } label: {
                        Label(L("שפה", "Language"), systemImage: "globe")
                    }
                }
                Section {
                    Toggle(L("שליטה בכפתורי הווליום", "Volume button control"), isOn: $volumeButtonsEnabled)
                } footer: {
                    Text(L("כשהאפשרות פועלת והאפליקציה פתוחה ומחוברת, עוצמה למעלה = הבא ועוצמה למטה = הקודם. כשיוצאים מהאפליקציה הכפתורים חוזרים לפעול כרגיל.", "While this is on and the app is open and connected, volume up = next and volume down = back. Outside the app the buttons work as usual."))
                }
                #if PERSONAL_BUILD
                Section {
                    Toggle(L("גם כשהאייפון נעול (ניסיוני)", "Also when the iPhone is locked (experimental)"), isOn: $keepAliveWhenLocked)
                        .disabled(!volumeButtonsEnabled)
                } footer: {
                    Text(L("גרסה אישית בלבד, לא קיים בגרסת האפסטור.", "Personal build only, not in the App Store version."))
                }
                #endif
                if showsLaser {
                    Section {
                        VStack(alignment: .leading) {
                            Text(L("רגישות", "Sensitivity"))
                            HStack {
                                Image(systemName: "tortoise")
                                Slider(value: $laserSensitivity, in: 0...1)
                                Image(systemName: "hare")
                            }
                        }
                        Toggle(L("מצב מכויל", "Calibrated mode"), isOn: $laserUseCalibration)
                        if laserUseCalibration {
                            Button {
                                laser.calibrate()
                                haptic.impactOccurred()
                            } label: {
                                Label(laser.isCalibrated ? L("כיול מחדש", "Recalibrate") : L("כיול עכשיו", "Calibrate now"), systemImage: "scope")
                            }
                        }
                    } header: {
                        Text(L("מצביע לייזר", "Laser pointer"))
                    } footer: {
                        Text(laserUseCalibration
                             ? L("מכוונים את ראש האייפון למרכז המסך ולוחצים \"כיול\". מעכשיו הנקודה מופיעה איפה שמכוונים. אם היא זזה עם הזמן, מכיילים שוב.", "Point the top of the iPhone at the center of the screen and tap \"Calibrate\". From then on the dot appears where you point. If it drifts, calibrate again.")
                             : L("בכל לחיצה הנקודה מתחילה במרכז המסך וזזה יחד עם האייפון.", "Each time you press, the dot starts at the center of the screen and moves with the iPhone."))
                    }
                }
                Section {
                    Button {
                        showSettings = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showGestures = true }
                    } label: {
                        Label(L("שליטה בתנועות ידיים", "Hand gesture control"), systemImage: "hand.raised")
                    }
                } header: {
                    Text(L("תנועות ידיים · בטא", "Hand gestures · beta"))
                } footer: {
                    Text(L("מעמידים את האייפון בצד כשהמצלמה מכוונת אליך, ומחליפים שקפים בתנועת יד. הזיהוי רץ רק על האייפון: שום תמונה לא נשמרת ולא נשלחת.", "Stand the iPhone to the side with the camera on you and change slides with a hand gesture. Detection runs only on the iPhone: no image is saved or sent."))
                }
                Section {
                    Button(L("איפוס טיימר המצגת", "Reset presentation timer")) { talkStart = nil; commandCount = 0 }
                } footer: {
                    Text(L("הטיימר מתחיל בלחיצה הראשונה על \"הבא\".", "The timer starts on the first \"Next\"."))
                }
                Section {
                    if case let .connected(name) = client.status {
                        LabeledContent(L("מחובר ל", "Connected to"), value: name)
                    }
                    Button(L("החלפת מק", "Switch Mac")) { showSettings = false; client.showMacList() }
                    Button(L("ביטול ההצמדה למק הזה", "Unpair this Mac"), role: .destructive) { showSettings = false; client.unpairCurrent() }
                }
                Section(L("איך משתמשים", "How to use")) {
                    Text(L("1. מתקינים במק את \"קליקר למק\" (חינם) ומאשרים לו הרשאת נגישות.", "1. Install \"Clicker for Mac\" (free) and give it Accessibility permission."))
                    Text(L("2. האייפון והמק על אותה רשת Wi‑Fi, או ש-Wi‑Fi ו-Bluetooth דלוקים בשניהם.", "2. Keep the iPhone and Mac on the same Wi‑Fi, or turn on Wi‑Fi and Bluetooth on both."))
                    Text(L("3. במצגת: מסך מלא ולחיצה אחת בתוכה כדי שהחלון יהיה בפוקוס.", "3. In the presentation: go full screen and click inside it once so it has focus."))
                    Link(L("להורדת האפליקציה למק", "Download the Mac app"), destination: AppLinks.macDownload)
                }
            }
            .navigationTitle(L("הגדרות", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("סיום", "Done")) { showSettings = false } }
            }
        }
        // Rebuild on language change: UIKit-backed lists keep a stale mirror transform otherwise.
        .id(appLanguage)
        .environment(\.layoutDirection, Lang.direction)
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
                     ? L("לחיצה ארוכה ליציאה", "Long press to exit")
                     : L("הקשה = הבא · החלקה = הקודם\nלחיצה ארוכה ליציאה", "Tap = next · Swipe = back\nLong press to exit"))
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

    @discardableResult
    private func fire(_ command: String, gesture: Bool = false) -> Bool {
        if client.send(command, gesture: gesture) {
            if talkStart == nil { talkStart = Date() }
            withAnimation { commandCount += 1 }
            haptic.impactOccurred()
            haptic.prepare()
            flash.toggle()
            return true
        } else {
            warningHaptic.notificationOccurred(.error)
            return false
        }
    }

    private var connectedName: String? {
        if case let .connected(name) = client.status { return name }
        return nil
    }

    private var isConnected: Bool {
        if case .connected = client.status { return true }
        return false
    }

    private var statusSubtitle: String {
        switch client.status {
        case .connected:
            if volumeButtonsEnabled { return volume.isArmed ? L("מחובר · כפתורי הווליום פעילים", "Connected · volume buttons on") : L("מחובר", "Connected") }
            return L("מחובר ומוכן", "Connected and ready")
        default: return L("רגע...", "One moment...")
        }
    }

    private var statusTitle: String {
        switch client.status {
        case let .connected(name): return name
        case let .connecting(name): return L("מתחבר ל-\(name)", "Connecting to \(name)")
        default: return L("מחפש מק", "Looking for a Mac")
        }
    }
}

// MARK: - Live laser preview

/// A small glass copy of the Mac's screen with the dot where it is right now.
struct LaserPreview: View {
    @AppStorage(Lang.key) private var appLanguage = AppLanguage.system.rawValue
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
        .accessibilityLabel(L("תצוגה חיה של מיקום הנקודה על המסך", "Live preview of the dot position on screen"))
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
    @AppStorage(Lang.key) private var appLanguage = AppLanguage.system.rawValue
    @ObservedObject var client: ClickerClient

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 20)
            RadarSearch(color: client.status == .noPermission ? Theme.amber : Theme.accent)

            if client.status == .noPermission {
                VStack(spacing: 14) {
                    Text(L("צריך גישה לרשת המקומית", "Local network access needed"))
                        .font(.system(size: 26, weight: .bold))
                    Text(L("בלי ההרשאה הזו האייפון לא יכול למצוא את המק.\nהגדרות ← פרטיות ואבטחה ← רשת מקומית ← \"קליקר\"", "Without it the iPhone cannot find the Mac.\nSettings → Privacy & Security → Local Network → \"Clicker\""))
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        Text(L("פתיחת ההגדרות", "Open Settings"))
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(GlassPadStyle(tint: Theme.amber, strength: 0.5, radius: 27))
                }
            } else if client.macs.isEmpty {
                VStack(spacing: 12) {
                    Text(L("מחפש את המק שלך", "Looking for your Mac"))
                        .font(.system(size: 26, weight: .bold))
                    Text(L("פותחים במק את אפליקציית \"קליקר\" (חינם).\nהאייפון והמק צריכים להיות על אותה רשת Wi‑Fi.", "Open the \"Clicker\" app on your Mac (free).\nThe iPhone and Mac need to be on the same Wi‑Fi."))
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                    Link(destination: AppLinks.macDownload) {
                        Label(L("אין לך עדיין? להורדה למק", "Don't have it yet? Get it for Mac"), systemImage: "arrow.down.circle")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 18)
                            .frame(height: 42)
                            .glassCapsule(interactive: true)
                    }
                    .padding(.top, 6)
                }
            } else {
                VStack(spacing: 10) {
                    Text(L("בוחרים מק", "Choose a Mac"))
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
                                    Text(mac.isPaired ? L("מוכר · מתחבר אוטומטית", "Known · connects automatically") : L("חדש · צריך קוד מהמק", "New · needs the code from the Mac"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(mac.isPaired ? Theme.green : .white.opacity(0.5))
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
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
    @AppStorage(Lang.key) private var appLanguage = AppLanguage.system.rawValue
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
                Text(L("חיבור אל", "Connect to"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Text(macName)
                    .font(.system(size: 26, weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(L("מקלידים את הקוד שמופיע בחלון של קליקר במק", "Enter the code shown in the Clicker window on your Mac"))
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
            Button(L("מק אחר", "Other Mac")) { client.showMacList() }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Spacer()
            Spacer()
        }
        .padding(24)
        .onAppear {
            focused = true
            #if DEBUG
            // Simulator screenshots: launch with -demoPairCode <code shown on the Mac>.
            if let demo = UserDefaults.standard.string(forKey: "demoPairCode") { code = demo }
            #endif
        }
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
        .environment(\.layoutDirection, Lang.direction)
}
