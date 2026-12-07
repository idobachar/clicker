import CoreMotion
import Foundation
import simd

/// Turns the iPhone into an "air" laser pointer.
///
/// The gyroscope (fused by Core Motion) tells us which way the top of the phone points.
/// We turn that direction into a horizontal angle (yaw) and a vertical angle (pitch) and map
/// changes in those angles onto the Mac's screen: `span` degrees of yaw cover the full width.
///
/// Two ways to pick the zero point:
///  - Default: every press starts the dot in the middle of the screen. If the dot hits an
///    edge, the zero point slides along, so it behaves like a mouse. No drift builds up.
///  - Calibrated: the user aims at the middle of the screen once and taps "calibrate";
///    after that the dot goes where the phone points, press after press.
final class LaserPointer: ObservableObject {
    @Published private(set) var isPointing = false
    @Published private(set) var isCalibrated = false
    /// Where the dot is on the Mac's screen (0…1 from the top-left), for the on-phone preview.
    @Published private(set) var position: CGPoint?
    let isAvailable: Bool

    /// Sends one protocol line. Called on a background queue.
    var send: ((String) -> Void)?
    /// Width / height of the Mac screen (from the "screen" line).
    var aspect: Double = 16.0 / 10.0
    /// Degrees of turning that cover the full screen width.
    var span: Double = 40
    var useCalibration = false

    private let motion = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()

    // Touched only on `queue`.
    private var latest: LaserMath.Angles?
    private var reference: LaserMath.Angles?
    private var calibration: LaserMath.Angles?
    private var pointing = false
    private var smoothed: SIMD2<Double>?
    private var lastSent: SIMD2<Double>?
    private var lastSendTime = Date.distantPast

    init() {
        #if DEBUG
        // Simulator screenshots: launch with -demoLaser YES to show the button without a gyroscope.
        isAvailable = motion.isDeviceMotionAvailable || UserDefaults.standard.bool(forKey: "demoLaser")
        #else
        isAvailable = motion.isDeviceMotionAvailable
        #endif
        motion.deviceMotionUpdateInterval = 1.0 / 60
    }

    /// Start reading the sensors (while the clicker screen is visible).
    /// Calibration only stays valid while the sensors keep running.
    func activate() {
        guard isAvailable, !motion.isDeviceMotionActive else { return }
        motion.startDeviceMotionUpdates(using: .xArbitraryCorrectedZVertical, to: queue) { [weak self] data, _ in
            guard let self, let data else { return }
            self.handle(LaserMath.angles(of: data.attitude.quaternion))
        }
    }

    func deactivate() {
        end()
        motion.stopDeviceMotionUpdates()
        queue.addOperation {
            self.latest = nil
            self.calibration = nil
            DispatchQueue.main.async { self.isCalibrated = false }
        }
    }

    /// Finger down on the laser button.
    func begin() {
        isPointing = true
        #if DEBUG
        if !motion.isDeviceMotionAvailable { position = CGPoint(x: 0.64, y: 0.38) }  // simulator screenshots
        #endif
        queue.addOperation {
            self.pointing = true
            self.smoothed = nil
            self.lastSent = nil
            self.reference = (self.useCalibration ? self.calibration : nil) ?? self.latest
        }
    }

    /// Finger up.
    func end() {
        guard isPointing else { return }
        isPointing = false
        position = nil
        queue.addOperation {
            self.pointing = false
            self.reference = nil
            self.send?("laser-off")
        }
    }

    /// The user is aiming at the middle of the Mac's screen right now.
    func calibrate() {
        queue.addOperation {
            guard let now = self.latest else { return }
            self.calibration = now
            DispatchQueue.main.async { self.isCalibrated = true }
        }
    }

    // MARK: Math (on `queue`)

    private func handle(_ angles: LaserMath.Angles) {
        latest = angles
        guard pointing else { return }
        if reference == nil { reference = angles }
        guard var reference else { return }

        var raw = LaserMath.position(angles, reference: reference, spanDegrees: span, aspect: aspect)
        if !(useCalibration && calibration != nil) {
            // Mouse-like: past an edge, drag the zero point along so coming back moves the dot at once.
            let spanX = span * .pi / 180, spanY = spanX / max(aspect, 0.2)
            if raw.x < 0 { reference.yaw -= -raw.x * spanX; raw.x = 0 }
            if raw.x > 1 { reference.yaw += (raw.x - 1) * spanX; raw.x = 1 }
            if raw.y < 0 { reference.pitch -= -raw.y * spanY; raw.y = 0 }
            if raw.y > 1 { reference.pitch += (raw.y - 1) * spanY; raw.y = 1 }
            self.reference = reference
        }
        raw = simd_clamp(raw, SIMD2(0, 0), SIMD2(1, 1))

        // Light smoothing against hand tremor; follows faster on big moves.
        let previous = smoothed ?? raw
        let distance = simd_length(raw - previous)
        let alpha = min(1, 0.3 + distance * 8)
        let point = previous + (raw - previous) * alpha
        smoothed = point

        let now = Date()
        let moved = lastSent.map { simd_length(point - $0) > 0.0008 } ?? true
        guard moved || now.timeIntervalSince(lastSendTime) > 0.4 else { return } // keep-alive while holding still
        lastSent = point
        lastSendTime = now
        send?(String(format: "laser %.4f %.4f", point.x, point.y))
        let shown = CGPoint(x: point.x, y: point.y)
        DispatchQueue.main.async { if self.isPointing { self.position = shown } }
    }
}
