import SwiftUI
import UIKit

/// Saved gesture-control choices.
enum GestureDefaults {
    static let style = "gestureStyle"
    static let swap = "gestureSwap"
    static let camera = "gestureCamera"
    static let zoom = "gestureZoom"
    static let hold = "gestureHold"
    static let stats = "gestureShowStats"
}

/// Hands-free mode: the iPhone stands to the side, watches the presenter and changes slides
/// when they hold a gesture. Everything is analysed on the phone; nothing is recorded.
struct GestureControlView: View {
    @AppStorage(Lang.key) private var appLanguage = AppLanguage.system.rawValue
    @AppStorage(GestureDefaults.style) private var style = GestureStyle.swipe.rawValue
    @AppStorage(GestureDefaults.swap) private var swapSides = false
    @AppStorage(GestureDefaults.camera) private var cameraPosition = GestureCamera.CameraPosition.back.rawValue
    @AppStorage(GestureDefaults.zoom) private var zoom = 1.0
    @AppStorage(GestureDefaults.hold) private var hold = 0.5
    @AppStorage(GestureDefaults.stats) private var showStats = false

    let isConnected: Bool
    let macName: String?
    /// Sends "next" / "prev"; returns false if it could not be sent.
    let send: (String) -> Bool
    let onClose: () -> Void

    @StateObject private var camera = GestureCamera()
    @Environment(\.scenePhase) private var scenePhase
    @State private var dark = false
    @State private var savedBrightness: CGFloat?
    @State private var flash: GestureCommand?
    @State private var count = 0
    @State private var failedSend = false

    private let haptic = UIImpactFeedbackGenerator(style: .heavy)
    private let tick = UISelectionFeedbackGenerator()
    private let warning = UINotificationFeedbackGenerator()

    private var gestureStyle: GestureStyle { GestureStyle(rawValue: style) ?? .swipe }
    private var position: GestureCamera.CameraPosition { .init(rawValue: cameraPosition) ?? .back }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch camera.access {
            case .unknown:
                ProgressView()
            case .denied:
                deniedView
            case .granted:
                content
            }
            if dark { darkOverlay }
        }
        .environment(\.layoutDirection, Lang.direction)
        .statusBarHidden(dark)
        .persistentSystemOverlays(dark ? .hidden : .automatic)
        .onAppear {
            camera.onCommand = handle
            camera.apply(settings: settings)
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "demoGestures") { camera.runDemo(); return }
            #endif
            camera.requestAccess()
            haptic.prepare()
        }
        .onDisappear {
            camera.stop()
            restoreBrightness()
        }
        .onChange(of: camera.access) { _, access in if access == .granted { startCamera() } }
        .onChange(of: cameraPosition) { _, _ in startCamera() }
        .onChange(of: zoom) { _, value in camera.setZoom(value) }
        .onChange(of: settings) { _, value in camera.apply(settings: value) }
        .onChange(of: dark) { _, on in camera.setPreviewEnabled(!on) }
        .onChange(of: camera.update.phase) { old, new in
            // A light tick when a hold starts, so the presenter feels it is being read.
            if case .holding = new, !isHolding(old) { tick.selectionChanged() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                startCamera()
                if dark { dimScreen() }
            } else if phase == .background {
                restoreBrightness()
            }
        }
    }

    private var settings: GestureSettings {
        var s = GestureSettings()
        s.style = gestureStyle
        s.swapSides = swapSides
        s.holdDuration = hold
        return s
    }

    private func startCamera() {
        guard camera.access == .granted else { return }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "demoGestures") { return }
        #endif
        camera.start(position: position, zoom: zoom)
    }

    private func isHolding(_ phase: GesturePhase) -> Bool {
        if case .holding = phase { return true }
        return false
    }

    // MARK: Main screen

    private var content: some View {
        VStack(spacing: 12) {
            topBar
            ZStack {
                CameraStage(camera: camera)
                if let flash { flashBadge(flash) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(alignment: .top) { statusPill.padding(.top, 12) }
            .overlay {
                if let problem = camera.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .glassCapsule(tint: Theme.amber, strength: 0.5)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if showStats { statsPanel.padding(10) }
            }
            .overlay(alignment: .bottomTrailing) { stageButtons.padding(10) }
            instructions
            controls
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .glassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("סגירה", "Close"))
            VStack(alignment: .leading, spacing: 1) {
                Text(L("תנועות ידיים", "Hand gestures"))
                    .font(.headline)
                HStack(spacing: 5) {
                    PulseDot(color: isConnected ? Theme.green : Theme.amber, size: 6)
                    Text(isConnected ? (macName ?? L("מחובר", "Connected")) : L("לא מחובר למק", "Not connected to a Mac"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            Spacer()
            if camera.isRecording {
                HStack(spacing: 4) {
                    Circle().fill(Theme.laser).frame(width: 8, height: 8)
                    Text("REC \(camera.stats.recorded)").font(.caption2.weight(.bold)).monospacedDigit()
                }
                .foregroundStyle(Theme.laser)
                .accessibilityLabel(L("מקליט נקודות שלד", "Recording skeleton points"))
            }
            Text("\(count)")
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityLabel(L("פקודות שנשלחו: \(count)", "Commands sent: \(count)"))
            settingsMenu
        }
        .padding(.top, 6)
    }

    private var settingsMenu: some View {
        Menu {
            Picker(L("תנועה", "Gesture"), selection: $style) {
                Text(L("החלקת יד הצידה", "Hand swipe")).tag(GestureStyle.swipe.rawValue)
                Text(L("הרמת יד מעל הראש", "Hand above head")).tag(GestureStyle.raiseHand.rawValue)
                Text(L("יד ישרה הצידה", "Arm out to the side")).tag(GestureStyle.armOut.rawValue)
            }
            Toggle(L("החלפת צדדים", "Swap sides"), isOn: $swapSides)
            if gestureStyle != .swipe {
                Picker(L("זמן החזקה", "Hold time"), selection: $hold) {
                    Text(L("קצר (0.3 שנ׳)", "Short (0.3 s)")).tag(0.3)
                    Text(L("רגיל (0.5 שנ׳)", "Normal (0.5 s)")).tag(0.5)
                    Text(L("ארוך (0.8 שנ׳)", "Long (0.8 s)")).tag(0.8)
                }
            }
            if let url = camera.lastRecording, !camera.isRecording {
                Section(L("הקלטות: נקודות השלד בלבד, בלי תמונה", "Recordings: skeleton points only, no images")) {
                    ShareLink(item: url) {
                        Label(L("שיתוף ההקלטה האחרונה", "Share last recording"), systemImage: "square.and.arrow.up")
                    }
                }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 40, height: 40)
                .glassCircle(interactive: true)
        }
        .accessibilityLabel(L("הגדרות תנועות", "Gesture settings"))
    }

    private var statusPill: some View {
        let (text, color): (String, Color) = {
            switch camera.update.phase {
            case .noPerson: return (L("מחפש את המרצה...", "Looking for the presenter..."), Theme.amber)
            case .ready: return (L("רואה אותך · מוכן", "I see you · ready"), Theme.green)
            case let .holding(side, _):
                return (settings.swapSides == (side == .right) ? L("מחזיקים... הקודם", "Holding... back") : L("מחזיקים... הבא", "Holding... next"), Theme.accent)
            case .rearm:
                return gestureStyle == .swipe ? (L("נקלט", "Got it"), Theme.accent) : (L("להוריד את היד", "Lower your hand"), .white)
            }
        }()
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .glassCapsule()
        .animation(.easeOut(duration: 0.2), value: text)
    }

    private var instructions: some View {
        let nextSide = swapSides ? L("שמאל", "left") : L("ימין", "right")
        let prevSide = swapSides ? L("ימין", "right") : L("שמאל", "left")
        let pose: String
        switch gestureStyle {
        case .swipe: pose = L("מחליקים יד מהר לכיוון %@, בגובה החזה", "Swipe a hand quickly to your %@, at chest height")
        case .raiseHand: pose = L("מרימים יד %@ מעל הראש", "Raise your %@ hand above your head")
        case .armOut: pose = L("מותחים יד %@ ישרה הצידה", "Hold your %@ arm straight out to the side")
        }
        let hint = gestureStyle == .swipe
            ? L("תנועה אחת מהירה ורחבה, כמו לדפדף דף באוויר. תנועות ידיים רגילות בזמן דיבור לא נחשבות, ורק המרצה נחשב.", "One quick, wide sweep, like turning a page in the air. Normal hand movements while talking don't count, and only the presenter counts.")
            : L("מחזיקים רגע עד שהאייפון רוטט, ומורידים את היד. רק היד שלך נחשבת, לא של הקהל.", "Hold until the iPhone buzzes, then lower your hand. Only the presenter counts, not the audience.")
        return VStack(alignment: .leading, spacing: 6) {
            Label(String(format: pose, nextSide) + L(" = הבא", " = next"), systemImage: "forward.fill")
            Label(String(format: pose, prevSide) + L(" = הקודם", " = back"), systemImage: "backward.fill")
            Text(failedSend ? L("הפקודה לא נשלחה: אין חיבור למק", "Not sent: no connection to the Mac") : hint)
                .font(.caption)
                .foregroundStyle(failedSend ? Theme.laser : .white.opacity(0.55))
        }
        .font(.subheadline.weight(.medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glass(radius: 22)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button {
                cameraPosition = position == .back ? GestureCamera.CameraPosition.front.rawValue : GestureCamera.CameraPosition.back.rawValue
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .frame(width: 48, height: 48)
                    .glassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("החלפת מצלמה", "Switch camera"))

            HStack(spacing: 4) {
                ForEach([1.0, 1.5, 2.0, 3.0], id: \.self) { z in
                    Button { zoom = z } label: {
                        Text(z == 1.5 ? "1.5×" : "\(Int(z))×")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .frame(width: 40, height: 36)
                            .background(Capsule().fill(zoom == z ? Theme.accent.opacity(0.55) : .clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .glassCapsule()
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityLabel(L("זום", "Zoom"))

            Button { enterDark() } label: {
                Label(L("מסך כבוי", "Screen off"), systemImage: "moon.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(GlassPadStyle(tint: Theme.accent, strength: 0.5, radius: 24))
        }
    }

    /// Stats and pose recording, on screen so it is obvious whether they are on.
    private var stageButtons: some View {
        VStack(alignment: .trailing, spacing: 8) {
            stageButton(on: showStats, tint: Theme.accent,
                        title: L("נתונים", "Stats"), symbol: "chart.bar.fill") {
                showStats.toggle()
            }
            stageButton(on: camera.isRecording, tint: Theme.laser,
                        title: camera.isRecording ? L("עצירה", "Stop") : L("הקלטה", "Record"),
                        symbol: camera.isRecording ? "stop.fill" : "record.circle") {
                if camera.isRecording { camera.stopRecording() } else { camera.startRecording(settings: settings) }
            }
        }
    }

    private func stageButton(on: Bool, tint: Color, title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            tick.selectionChanged()
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Capsule().fill(on ? tint.opacity(0.85) : .black.opacity(0.45)))
                .overlay(Capsule().strokeBorder(.white.opacity(on ? 0.6 : 0.2), lineWidth: 1))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var statsPanel: some View {
        let s = camera.stats
        return VStack(alignment: .leading, spacing: 2) {
            Text(String(format: "%.0f fps · %.0f ms%@ · #%d", s.fps, s.analysisMs, s.throttled ? " · hot" : "", s.frames))
            Text(L("אנשים: \(s.people)", "People: \(s.people)"))
            if let size = s.presenterSize {
                Text(String(format: L("גודל מרצה: %.0f%% · %@", "Presenter size: %.0f%% · %@"), size * 100, distanceLabel(size)))
            }
            if let c = s.presenterConfidence {
                Text(String(format: L("ביטחון בזיהוי: %.0f%%", "Detection confidence: %.0f%%"), c * 100))
            }
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.55)))
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Shoulder width as a share of the frame height. Rough guide only; real limits are measured in a hall.
    private func distanceLabel(_ size: Double) -> String {
        switch size {
        case ..<0.035: return L("רחוק מדי, להגדיל זום", "too far, zoom in")
        case ..<0.06: return L("רחוק", "far")
        case ..<0.25: return L("טוב", "good")
        default: return L("קרוב מאוד", "very close")
        }
    }

    private func flashBadge(_ command: GestureCommand) -> some View {
        let next = command == .next
        // Forward points right in both languages, like the main screen.
        return VStack(spacing: 6) {
            Image(systemName: next ? "chevron.right" : "chevron.left")
                .font(.system(size: 80, weight: .light))
            Text(next ? L("הבא", "Next") : L("הקודם", "Back"))
                .font(.title2.weight(.semibold))
        }
        .padding(30)
        .glass(radius: 30, tint: Theme.accent, strength: 0.5)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }

    private var deniedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "video.slash")
                .font(.system(size: 34))
                .frame(width: 90, height: 90)
                .glassCircle(tint: Theme.amber, strength: 0.35)
            Text(L("צריך גישה למצלמה", "Camera access needed"))
                .font(.title2.weight(.bold))
            Text(L("המצלמה מנותחת רק על האייפון ושום דבר לא מוקלט או נשלח.\nהגדרות ← קליקר ← מצלמה", "The camera is analysed only on this iPhone. Nothing is recorded or sent.\nSettings → Clicker → Camera"))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
            Button(L("פתיחת ההגדרות", "Open Settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(GlassPadStyle(tint: Theme.amber, strength: 0.5, radius: 24))
            .frame(height: 50)
            Button(L("סגירה", "Close"), action: onClose)
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(28)
    }

    // MARK: Screen off

    /// Black screen at minimum brightness while the camera keeps watching. Long press to exit.
    private var darkOverlay: some View {
        ZStack {
            Color.black
            VStack(spacing: 10) {
                Text("\(count)")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                darkIndicator
                Text(L("לחיצה ארוכה ליציאה", "Long press to exit"))
                    .font(.caption)
            }
            .foregroundStyle(.white.opacity(0.2))
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.8) { exitDark() }
        .transition(.opacity)
    }

    private var darkIndicator: some View {
        let phase = camera.update.phase
        let progress: Double = { if case let .holding(_, p) = phase { return p }; return 0 }()
        let color: Color = phase == .noPerson ? Theme.amber : (isConnected ? Theme.green : Theme.amber)
        return ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 3)
            Circle().trim(from: 0, to: progress).stroke(Theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().fill(color.opacity(0.35)).frame(width: 10, height: 10)
        }
        .frame(width: 34, height: 34)
    }

    private var screen: UIScreen? {
        (UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)?.screen
    }

    private func enterDark() {
        withAnimation(.easeInOut(duration: 0.25)) { dark = true }
        haptic.impactOccurred()
        dimScreen()
    }

    private func exitDark() {
        withAnimation(.easeInOut(duration: 0.25)) { dark = false }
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

    // MARK: Commands

    private func handle(_ command: GestureCommand) {
        if send(command.rawValue) {
            failedSend = false
            count += 1
            haptic.impactOccurred()
            haptic.prepare()
            withAnimation(.spring(duration: 0.25)) { flash = command }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                withAnimation(.easeOut(duration: 0.3)) { if flash == command { flash = nil } }
            }
        } else {
            failedSend = true
            warning.notificationOccurred(.error)
        }
    }
}

// MARK: - Live picture with the detected skeletons

private struct CameraStage: View {
    @ObservedObject var camera: GestureCamera

    var body: some View {
        GeometryReader { geo in
            let rect = fitted(in: geo.size, aspect: camera.imageAspect)
            ZStack(alignment: .topLeading) {
                Color(white: 0.06)
                if let image = camera.preview {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .opacity(0.85)
                } else if !camera.isRunning {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                SkeletonCanvas(people: camera.people, update: camera.update)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            }
            // Camera space is not mirrored by language.
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func fitted(in size: CGSize, aspect: Double) -> CGRect {
        guard size.width > 0, size.height > 0, aspect > 0 else { return .zero }
        var w = size.width, h = size.width / aspect
        if h > size.height { h = size.height; w = h * aspect }
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}

private struct SkeletonCanvas: View {
    let people: [PersonPose]
    let update: GestureUpdate

    var body: some View {
        Canvas { context, size in
            for (i, person) in people.enumerated() {
                let tracked = i == update.trackedIndex
                draw(person, tracked: tracked, in: &context, size: size)
            }
        }
        .allowsHitTesting(false)
    }

    private func point(_ j: PoseJoint?, _ size: CGSize) -> CGPoint? {
        guard let j, j.confidence > 0.2 else { return nil }
        // Vision: origin bottom-left, y up.
        return CGPoint(x: j.x * size.width, y: (1 - j.y) * size.height)
    }

    private func draw(_ p: PersonPose, tracked: Bool, in context: inout GraphicsContext, size: CGSize) {
        let color: Color = tracked ? Theme.accent : .white.opacity(0.3)
        let width: CGFloat = tracked ? 4 : 2
        let bones: [(PoseJoint?, PoseJoint?)] = [
            (p.leftShoulder, p.rightShoulder),
            (p.rightShoulder, p.rightElbow), (p.rightElbow, p.rightWrist),
            (p.leftShoulder, p.leftElbow), (p.leftElbow, p.leftWrist),
            (p.neck, p.nose),
        ]
        for (a, b) in bones {
            guard let pa = point(a, size), let pb = point(b, size) else { continue }
            var path = Path()
            path.move(to: pa)
            path.addLine(to: pb)
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        for j in [p.nose, p.leftShoulder, p.rightShoulder, p.leftElbow, p.rightElbow, p.leftWrist, p.rightWrist] {
            guard let c = point(j, size) else { continue }
            context.fill(Path(ellipseIn: CGRect(x: c.x - width, y: c.y - width, width: width * 2, height: width * 2)), with: .color(.white))
        }

        // Progress ring around the wrist that is holding the gesture.
        guard tracked, case let .holding(side, progress) = update.phase,
              let wrist = point(side == .right ? p.rightWrist : p.leftWrist, size) else { return }
        let r: CGFloat = 26
        let rect = CGRect(x: wrist.x - r, y: wrist.y - r, width: r * 2, height: r * 2)
        context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.25)), lineWidth: 5)
        var arc = Path()
        arc.addArc(center: wrist, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * progress), clockwise: false)
        context.stroke(arc, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 5, lineCap: .round))
    }
}
