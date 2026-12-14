import AVFoundation
import CoreImage
import SwiftUI
import Vision

/// Camera + Vision body-pose detection for gesture control.
///
/// Privacy: frames are analysed in memory on this iPhone and dropped right away.
/// Nothing is recorded, saved or sent; only "next" / "prev" leave the phone (to the paired Mac).
final class GestureCamera: NSObject, ObservableObject {
    enum CameraPosition: String, CaseIterable, Identifiable {
        case back, front
        var id: String { rawValue }
    }

    enum Access: Equatable { case unknown, granted, denied }

    struct Stats: Equatable {
        var fps: Double = 0
        var analysisMs: Double = 0
        var people = 0
        /// Presenter's shoulder width as a fraction of the frame height: a distance proxy.
        var presenterSize: Double?
        /// Average confidence of the presenter's shoulders, elbows and wrists.
        var presenterConfidence: Double?
        var throttled = false
        /// Frames analysed since the camera started, and recorded in the current recording.
        var frames = 0
        var recorded = 0
    }

    @Published private(set) var access: Access = .unknown
    @Published private(set) var isRunning = false
    @Published private(set) var people: [PersonPose] = []
    @Published private(set) var update = GestureUpdate(phase: .noPerson, command: nil, trackedIndex: nil)
    @Published private(set) var preview: CGImage?
    @Published private(set) var imageAspect: Double = 9.0 / 16.0
    @Published private(set) var stats = Stats()
    @Published private(set) var isRecording = false
    /// Why the camera is not delivering frames, shown on screen.
    @Published private(set) var problem: String?
    /// The last saved pose recording (joints only), ready to share.
    @Published private(set) var lastRecording: URL?

    /// Called on the main queue when a gesture fires.
    var onCommand: ((GestureCommand) -> Void)?

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "gesture.session")
    private let videoQueue = DispatchQueue(label: "gesture.video", qos: .userInitiated)
    private let engine = GestureEngine()
    #if DEBUG
    fileprivate let demoEngine = GestureEngine(settings: { var s = GestureSettings(); s.style = .raiseHand; return s }())
    #endif
    private let request = VNDetectHumanBodyPoseRequest()
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private var device: AVCaptureDevice?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var configuredPosition: CameraPosition?

    // Read and written on videoQueue only.
    private var lastFrameTime: Double = 0
    private var frameTimes: [Double] = []
    private var analysisAverage: Double = 0
    private var wantsPreview = true
    private var previewTick = 0
    private var recording: PoseRecording?
    /// About 20 minutes at 15 fps; recording stops by itself after that.
    private let maxRecordedFrames = 18_000

    private var totalFrames = 0
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        lastRecording = Self.latestRecording()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] note in
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? Error
            Self.log("runtime error: \(String(describing: error))")
            self?.problem = L("שגיאת מצלמה. סוגרים ופותחים שוב.", "Camera error. Close and open again.")
        })
        observers.append(center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int).flatMap(AVCaptureSession.InterruptionReason.init(rawValue:))
            Self.log("interrupted: \(String(describing: reason?.rawValue))")
            self?.problem = reason == .videoDeviceInUseByAnotherClient
                ? L("המצלמה בשימוש של אפליקציה אחרת", "The camera is in use by another app")
                : L("המצלמה נעצרה זמנית", "The camera paused")
        })
        observers.append(center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main) { [weak self] _ in
            Self.log("interruption ended")
            self?.problem = nil
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    static func log(_ message: String) { print("[gestures] \(message)") }

    /// Where pose recordings are saved (also visible in the Files app under "Clicker").
    static var recordingsFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PoseRecordings", isDirectory: true)
    }

    /// Recordings outlive this screen, so the newest one can be shared next time it opens.
    private static func latestRecording() -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: recordingsFolder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.max { $0.lastPathComponent < $1.lastPathComponent }
    }

    // MARK: Control

    func requestAccess() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: access = .granted
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { self.access = granted ? .granted : .denied }
            }
        default: access = .denied
        }
    }

    func start(position: CameraPosition, zoom: Double) {
        guard access == .granted else { return }
        sessionQueue.async {
            if self.configuredPosition != position {
                self.configure(position: position)
                // After commitConfiguration: a preset change would reset the frame rate.
                if let device = self.device { self.configureCapture(device) }
            }
            self.applyZoom(zoom)
            if !self.session.isRunning { self.session.startRunning() }
            let running = self.session.isRunning
            Self.log("start \(position.rawValue): device=\(self.device?.localizedName ?? "none") inputs=\(self.session.inputs.count) running=\(running) preset=\(self.session.sessionPreset.rawValue)")
            let started = self.videoQueue.sync { self.totalFrames }
            DispatchQueue.main.async {
                self.isRunning = running
                if !running || self.device == nil { self.problem = L("לא הצלחתי להפעיל את המצלמה", "Couldn't start the camera") }
            }
            // Nothing arrived after a few seconds: say so on screen instead of looking idle.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                self.videoQueue.async {
                    let now = self.totalFrames
                    Self.log("frames after 3 s: \(now - started)")
                    if now == started {
                        DispatchQueue.main.async {
                            if self.problem == nil { self.problem = L("המצלמה לא שולחת תמונה", "The camera isn't sending frames") }
                        }
                    }
                }
            }
        }
    }

    func stop() {
        stopRecording()
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async {
                self.isRunning = false
                self.preview = nil
                self.people = []
            }
        }
        videoQueue.async { self.engine.reset() }
    }

    func setZoom(_ zoom: Double) {
        sessionQueue.async { self.applyZoom(zoom) }
    }

    func apply(settings: GestureSettings) {
        videoQueue.async {
            let aspect = self.engine.settings.aspect
            self.engine.settings = settings
            self.engine.settings.aspect = aspect
        }
    }

    /// The live picture is only rendered while it is on screen (setup), not in dark mode.
    func setPreviewEnabled(_ enabled: Bool) {
        videoQueue.async { self.wantsPreview = enabled }
        if !enabled { preview = nil }
    }

    // MARK: Pose recording (joints only, for tuning)

    func startRecording(settings: GestureSettings) {
        videoQueue.async {
            self.recording = PoseRecording(created: Date(), device: UIDevice.current.model,
                                           aspect: self.engine.settings.aspect, style: settings.style,
                                           swapSides: settings.swapSides, holdDuration: settings.holdDuration)
            DispatchQueue.main.async { self.isRecording = true }
        }
    }

    func stopRecording() {
        videoQueue.async { self.finishRecording() }
    }

    /// On videoQueue.
    private func finishRecording() {
        guard var recording else { return }
        self.recording = nil
        Self.log("recording stopped: \(recording.frames.count) frames")
        recording.aspect = engine.settings.aspect
        var url: URL?
        if !recording.frames.isEmpty {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd-HHmmss"
            let folder = Self.recordingsFolder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("gestures-\(formatter.string(from: recording.created)).json")
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(recording), (try? data.write(to: file, options: .atomic)) != nil {
                url = file
            }
        }
        DispatchQueue.main.async {
            self.isRecording = false
            if let url { self.lastRecording = url }
        }
    }

    // MARK: Session

    private func configure(position: CameraPosition) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach { session.removeInput($0) }

        let devicePosition: AVCaptureDevice.Position = position == .front ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: devicePosition),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        // Enough pixels to find a person several meters away, without wasting power.
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high

        if !session.outputs.contains(output) {
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            output.setSampleBufferDelegate(self, queue: videoQueue)
            if session.canAddOutput(output) { session.addOutput(output) }
        }
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            // Never mirror: Vision's left/right must match the person's real left/right.
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }

        // Keep frames upright however the phone is placed (portrait on a stand, landscape on a tripod).
        rotationObservation = nil
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        rotation = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] coordinator, _ in
            guard let self else { return }
            let angle = coordinator.videoRotationAngleForHorizonLevelCapture
            self.sessionQueue.async {
                let connection = self.output.connection(with: .video)
                let supported = connection?.isVideoRotationAngleSupported(angle) ?? false
                if supported { connection?.videoRotationAngle = angle }
                Self.log("rotation \(angle)° supported=\(supported) connection=\(connection != nil)")
            }
        }

        self.device = device
        configuredPosition = position
        videoQueue.async { self.engine.reset() }
    }

    /// 15 fps at the sensor: half the power of 30 fps, and longer exposures help in dark halls.
    private func configureCapture(_ device: AVCaptureDevice) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        defer { device.unlockForConfiguration() }
        let fifteen = CMTime(value: 1, timescale: 15)
        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }) {
            device.activeVideoMinFrameDuration = fifteen
            device.activeVideoMaxFrameDuration = fifteen
        }
        if device.isLowLightBoostSupported { device.automaticallyEnablesLowLightBoostWhenAvailable = true }
    }

    private func applyZoom(_ zoom: Double) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        let maxZoom = min(device.maxAvailableVideoZoomFactor, 6)
        device.videoZoomFactor = CGFloat(max(1, min(zoom, maxZoom)))
        device.unlockForConfiguration()
    }
}

// MARK: - Demo (simulator / screenshots)

#if DEBUG
extension GestureCamera {
    /// Feeds a synthetic presenter who raises a hand every few seconds, for the simulator
    /// (which has no camera) and for screenshots. Launch with -demoGestures YES.
    func runDemo() {
        access = .granted
        isRunning = true
        imageAspect = 9.0 / 16.0
        let start = CACurrentMediaTime()
        Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let t = CACurrentMediaTime() - start
            let cycle = t.truncatingRemainder(dividingBy: 4)
            let raising = cycle > 1.5 && cycle < 2.6
            let right = Int(t / 4) % 2 == 0
            let presenter = Self.demoPerson(cx: 0.42, scale: 1, rightUp: raising && right, leftUp: raising && !right)
            let audience = Self.demoPerson(cx: 0.85, scale: 0.45, rightUp: false, leftUp: false)
            let people = [audience, presenter]
            let result = self.demoEngine.process(people: people, time: t)
            self.people = people
            self.update = result
            self.stats = Stats(fps: 15, analysisMs: 12, people: 2, presenterSize: people[1].shoulderWidth(aspect: 9.0 / 16), presenterConfidence: 0.86)
            if let command = result.command { self.onCommand?(command) }
        }
    }

    private static func demoPerson(cx: Double, scale: Double, rightUp: Bool, leftUp: Bool) -> PersonPose {
        func j(_ x: Double, _ y: Double) -> PoseJoint { PoseJoint(x: x, y: y, confidence: 0.9) }
        let sh = 0.1 * scale, y = 0.6
        func arm(_ up: Bool, _ sx: Double, _ dir: Double) -> (PoseJoint, PoseJoint) {
            up ? (j(sx + dir * 0.03 * scale, y + 0.08 * scale), j(sx + dir * 0.03 * scale, y + 0.2 * scale))
               : (j(sx + dir * 0.03 * scale, y - 0.1 * scale), j(sx + dir * 0.03 * scale, y - 0.2 * scale))
        }
        let (re, rw) = arm(rightUp, cx - sh, -1), (le, lw) = arm(leftUp, cx + sh, 1)
        return PersonPose(nose: j(cx, y + 0.07 * scale), neck: j(cx, y),
                          leftShoulder: j(cx + sh, y), rightShoulder: j(cx - sh, y),
                          leftElbow: le, rightElbow: re, leftWrist: lw, rightWrist: rw)
    }
}
#endif

// MARK: - Frames

extension GestureCamera: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        // 15 analyses a second is plenty for a held pose; drop to 8 when the phone runs hot.
        let thermal = ProcessInfo.processInfo.thermalState
        let throttled = thermal == .serious || thermal == .critical
        let interval = throttled ? 1.0 / 8 : 1.0 / 15
        guard time - lastFrameTime >= interval * 0.9 else { return }
        lastFrameTime = time
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        totalFrames += 1
        if totalFrames == 1 || totalFrames % 75 == 0 {
            Self.log("frame #\(totalFrames) \(CVPixelBufferGetWidth(pixels))x\(CVPixelBufferGetHeight(pixels)) angle=\(connection.videoRotationAngle) people=\(request.results?.count ?? -1)")
        }

        let width = Double(CVPixelBufferGetWidth(pixels)), height = Double(CVPixelBufferGetHeight(pixels))
        let aspect = width / max(height, 1)
        engine.settings.aspect = aspect

        let started = CACurrentMediaTime()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        try? handler.perform([request])
        let poses = (request.results ?? []).map(Self.pose(from:))
        let result = engine.process(people: poses, time: time)
        if recording != nil {
            recording?.frames.append(.init(t: time, people: poses))
            if let command = result.command { recording?.fired.append(.init(t: time, command: command)) }
            if (recording?.frames.count ?? 0) >= maxRecordedFrames { finishRecording() }
        }
        let elapsed = (CACurrentMediaTime() - started) * 1000

        analysisAverage = analysisAverage == 0 ? elapsed : analysisAverage * 0.9 + elapsed * 0.1
        frameTimes.append(time)
        frameTimes.removeAll { time - $0 > 1 }

        var stats = Stats(fps: Double(frameTimes.count), analysisMs: analysisAverage, people: poses.count, throttled: throttled,
                          frames: totalFrames, recorded: recording?.frames.count ?? 0)
        if let command = result.command { Self.log("fired \(command.rawValue) people=\(poses.count)") }
        if let i = result.trackedIndex {
            let p = poses[i]
            stats.presenterSize = p.shoulderWidth(aspect: aspect).map { $0 }
            let joints = [p.leftShoulder, p.rightShoulder, p.leftElbow, p.rightElbow, p.leftWrist, p.rightWrist]
            stats.presenterConfidence = joints.map { $0?.confidence ?? 0 }.reduce(0, +) / Double(joints.count)
        }

        var image: CGImage?
        if wantsPreview {
            previewTick += 1
            if previewTick % 2 == 0 {
                let ci = CIImage(cvPixelBuffer: pixels).transformed(by: CGAffineTransform(scaleX: 0.3, y: 0.3))
                image = ciContext.createCGImage(ci, from: ci.extent)
            }
        }
        let keepPreview = wantsPreview

        DispatchQueue.main.async {
            if self.problem != nil { self.problem = nil }
            self.people = poses
            self.update = result
            self.stats = stats
            if abs(self.imageAspect - aspect) > 0.001 { self.imageAspect = aspect }
            if let image { self.preview = image } else if !keepPreview { self.preview = nil }
            if let command = result.command { self.onCommand?(command) }
        }
    }

    private static func pose(from observation: VNHumanBodyPoseObservation) -> PersonPose {
        func joint(_ name: VNHumanBodyPoseObservation.JointName) -> PoseJoint? {
            guard let p = try? observation.recognizedPoint(name), p.confidence > 0 else { return nil }
            return PoseJoint(x: Double(p.location.x), y: Double(p.location.y), confidence: Double(p.confidence))
        }
        return PersonPose(nose: joint(.nose), neck: joint(.neck),
                          leftShoulder: joint(.leftShoulder), rightShoulder: joint(.rightShoulder),
                          leftElbow: joint(.leftElbow), rightElbow: joint(.rightElbow),
                          leftWrist: joint(.leftWrist), rightWrist: joint(.rightWrist))
    }
}
