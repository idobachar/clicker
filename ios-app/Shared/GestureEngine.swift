import Foundation

/// Turns body poses (from Vision, one frame at a time) into "next" / "prev" commands.
///
/// Pure logic with no camera or Vision dependency, so it can be tested on recorded poses
/// and reused on the Mac later. Everything here runs on the device; nothing is stored.
///
/// Coordinates follow Vision: normalized 0…1 in an upright image, origin bottom-left, y up.
/// Joints are named by the person's own anatomy (Vision reports "right wrist" as the
/// person's right), so the result does not depend on which side of the person the camera is.

// MARK: - Input

struct PoseJoint: Equatable, Codable {
    var x: Double
    var y: Double
    var confidence: Double
}

/// The joints the engine needs from one detected person.
struct PersonPose: Equatable, Codable {
    var nose: PoseJoint?
    var neck: PoseJoint?
    var leftShoulder: PoseJoint?
    var rightShoulder: PoseJoint?
    var leftElbow: PoseJoint?
    var rightElbow: PoseJoint?
    var leftWrist: PoseJoint?
    var rightWrist: PoseJoint?

    /// Middle of the shoulders: where the person is in the frame.
    var center: (x: Double, y: Double)? {
        guard let l = leftShoulder, let r = rightShoulder else { return nil }
        return ((l.x + r.x) / 2, (l.y + r.y) / 2)
    }

    /// Distance between the shoulders: the person's size in the frame (bigger = closer).
    /// `aspect` (width / height) makes x and y distances comparable.
    func shoulderWidth(aspect: Double) -> Double? {
        guard let l = leftShoulder, let r = rightShoulder else { return nil }
        return hypot((l.x - r.x) * aspect, l.y - r.y)
    }
}

// MARK: - Settings

enum GestureStyle: String, CaseIterable, Identifiable, Codable {
    /// A quick sideways sweep of either hand in front of the body (chest to waist height).
    /// No hold and no raising: the most natural one while talking.
    case swipe
    /// Hand raised above the head. Rare in normal talking, so few false triggers.
    case raiseHand
    /// Straight arm held out to the side at shoulder height. Easier to see from far away,
    /// but closer to pointing at the screen.
    case armOut

    var id: String { rawValue }
}

enum GestureSide: Hashable {
    case left, right
}

enum GestureCommand: String, Equatable, Codable {
    case next, prev
}

struct GestureSettings: Equatable {
    var style: GestureStyle = .swipe
    /// Off: the person's right arm (swipe: a sweep toward the person's right) = next,
    /// left = back. On: the other way round.
    var swapSides = false
    /// How long the pose must be held before the command fires.
    var holdDuration: Double = 0.5
    /// Quiet time after a command, so one gesture never fires twice.
    var cooldown: Double = 1.2
    /// A dropout shorter than this (a missed frame) does not reset the hold.
    var dropoutGrace: Double = 0.2
    /// Joints below this confidence are ignored.
    var minConfidence: Double = 0.3
    /// Width / height of the analysed image.
    var aspect: Double = 9.0 / 16.0
}

// MARK: - Output

enum GesturePhase: Equatable {
    /// Nobody to follow.
    case noPerson
    /// Following the presenter, no gesture in progress.
    case ready
    /// A gesture is being held; `progress` goes 0…1, at 1 the command fires.
    case holding(GestureSide, progress: Double)
    /// Waiting for the arm to come down (or the cooldown to end) before the next gesture.
    case rearm
}

struct GestureUpdate: Equatable {
    var phase: GesturePhase
    /// Set on the one frame where a command fires.
    var command: GestureCommand?
    /// Index into the frame's people of the presenter being followed.
    var trackedIndex: Int?
}

// MARK: - Engine

final class GestureEngine {
    var settings: GestureSettings

    /// Where the presenter was last seen, used to keep following the same person.
    private var lockedCenter: (x: Double, y: Double)?
    private var lockedSize: Double?
    private var lastSeen: Double = -.infinity

    private var holdSide: GestureSide?
    private var holdStart: Double = 0
    private var holdLastTrue: Double = 0
    /// After a command, the arm must come down before another one can start.
    private var needsRelease = false
    private var cooldownUntil: Double = -.infinity

    /// Swipe: recent wrist positions relative to the shoulders, in shoulder widths.
    /// `s` runs along the shoulder line toward the person's right, `v` is up from the shoulders.
    private struct WristSample { var t: Double; var s: Double; var v: Double }
    private var wristHistory: [GestureSide: [WristSample]] = [:]
    /// Bumped whenever a different person becomes the presenter.
    private var presenterGeneration = 0
    private var historyGeneration = 0
    /// After a swipe, the hand swinging back from where it ended is not a new command,
    /// even when it waits out of frame or held out for a second or two first.
    private var pendingReturn: (side: GestureSide, until: Double)?
    static let returnWindow = 3.5

    /// The presenter is dropped (and the biggest person picked again) after this long unseen.
    private let lockTimeout = 2.0
    /// The furthest the presenter's center may move between frames, in shoulder widths.
    private let maxJump = 2.5

    init(settings: GestureSettings = GestureSettings()) {
        self.settings = settings
    }

    func reset() {
        lockedCenter = nil
        lockedSize = nil
        lastSeen = -.infinity
        holdSide = nil
        needsRelease = false
        cooldownUntil = -.infinity
        wristHistory = [:]
        pendingReturn = nil
    }

    /// Feed one analysed frame. `time` is in seconds (any monotonic clock).
    func process(people: [PersonPose], time: Double) -> GestureUpdate {
        guard let index = pickPresenter(people, time: time) else {
            holdSide = nil
            return GestureUpdate(phase: .noPerson, command: nil, trackedIndex: nil)
        }
        let person = people[index]
        if settings.style == .swipe { return processSwipe(person, index: index, time: time) }
        let pose = activeSide(of: person)

        // Re-arm: after a command both arms must come down first.
        if needsRelease {
            if pose == nil { needsRelease = false } else {
                return GestureUpdate(phase: .rearm, command: nil, trackedIndex: index)
            }
        }
        if time < cooldownUntil {
            holdSide = nil
            return GestureUpdate(phase: .rearm, command: nil, trackedIndex: index)
        }

        if let side = pose {
            if holdSide != side || time - holdLastTrue > settings.dropoutGrace {
                holdSide = side
                holdStart = time
            }
            holdLastTrue = time
        } else if holdSide != nil && time - holdLastTrue > settings.dropoutGrace {
            holdSide = nil
        }

        guard let side = holdSide else {
            return GestureUpdate(phase: .ready, command: nil, trackedIndex: index)
        }
        let progress = min(1, (time - holdStart) / max(settings.holdDuration, 0.01))
        if progress >= 1 {
            holdSide = nil
            needsRelease = true
            cooldownUntil = time + settings.cooldown
            return GestureUpdate(phase: .rearm, command: command(for: side), trackedIndex: index)
        }
        return GestureUpdate(phase: .holding(side, progress: progress), command: nil, trackedIndex: index)
    }

    // MARK: Swipe

    /// The sweep must cover this many shoulder widths…
    static let swipeDistance = 1.3
    /// …within this long.
    static let swipeWindow = 0.5

    private func processSwipe(_ person: PersonPose, index: Int, time: Double) -> GestureUpdate {
        if historyGeneration != presenterGeneration {
            wristHistory = [:]
            historyGeneration = presenterGeneration
        }
        for side in [GestureSide.left, .right] {
            var samples = wristHistory[side] ?? []
            samples.removeAll { time - $0.t > Self.swipeWindow }
            if let sample = wristSample(person, side: side, time: time) { samples.append(sample) }
            wristHistory[side] = samples
        }
        if time < cooldownUntil {
            return GestureUpdate(phase: .rearm, command: nil, trackedIndex: index)
        }
        if let pending = pendingReturn, time > pending.until { pendingReturn = nil }
        let right = swipeDirection(wristHistory[.right] ?? [])
        let left = swipeDirection(wristHistory[.left] ?? [])
        // Both hands sweeping apart or together (spreading arms, clapping) is not a command.
        let swipe: (side: GestureSide, start: Double)?
        switch (left, right) {
        case let (l?, r?): swipe = l.side == r.side ? l : nil
        case let (l?, nil): swipe = l
        case let (nil, r?): swipe = r
        default: swipe = nil
        }
        guard let swipe else {
            return GestureUpdate(phase: .ready, command: nil, trackedIndex: index)
        }
        wristHistory = [:]
        // The swing back from the last swipe: it starts out on the side that swipe went to.
        if let pending = pendingReturn, swipe.side != pending.side,
           swipe.start * (pending.side == .right ? 1 : -1) > 0.4 {
            pendingReturn = nil
            return GestureUpdate(phase: .rearm, command: nil, trackedIndex: index)
        }
        cooldownUntil = time + settings.cooldown
        pendingReturn = (swipe.side, time + Self.returnWindow)
        return GestureUpdate(phase: .rearm, command: command(for: swipe.side), trackedIndex: index)
    }

    private func wristSample(_ p: PersonPose, side: GestureSide, time: Double) -> WristSample? {
        let a = settings.aspect
        guard let ls = ok(p.leftShoulder), let rs = ok(p.rightShoulder),
              let wrist = ok(side == .right ? p.rightWrist : p.leftWrist) else { return nil }
        let width = hypot((rs.x - ls.x) * a, rs.y - ls.y)
        guard width > 0.01 else { return nil }
        // Unit vector along the shoulders, pointing to the person's right.
        let ux = (rs.x - ls.x) * a / width, uy = (rs.y - ls.y) / width
        let dx = (wrist.x - (ls.x + rs.x) / 2) * a, dy = wrist.y - (ls.y + rs.y) / 2
        // Frames are upright, so "up" is simply image up.
        return WristSample(t: time, s: (dx * ux + dy * uy) / width, v: dy / width)
    }

    /// A fast sideways sweep with the hand in front of the body (not hanging at the side, not overhead).
    /// Returns its direction and where along the shoulder line it started.
    private func swipeDirection(_ samples: [WristSample]) -> (side: GestureSide, start: Double)? {
        guard let last = samples.last, samples.count >= 3 else { return nil }
        let inBand = { (v: Double) in v > -1.9 && v < 0.9 }
        guard inBand(last.v) else { return nil }
        for (i, first) in samples.dropLast(2).enumerated() {
            let distance = last.s - first.s
            guard abs(distance) >= Self.swipeDistance, inBand(first.v) else { continue }
            // Mostly sideways, not a big up/down swing.
            guard abs(last.v - first.v) < abs(distance) * 0.7 else { continue }
            // A real hand moves through the frames in between; a detection glitch
            // (the wrist jumping somewhere else for a frame) does not.
            let path = samples[i...]
            let smooth = zip(path, path.dropFirst()).allSatisfy { abs($1.s - $0.s) <= 0.9 }
            guard smooth else { continue }
            return (distance > 0 ? .right : .left, first.s)
        }
        return nil
    }

    func command(for side: GestureSide) -> GestureCommand {
        switch (side, settings.swapSides) {
        case (.right, false), (.left, true): return .next
        case (.left, false), (.right, true): return .prev
        }
    }

    // MARK: Pose tests

    /// Which arm is doing the gesture right now, if exactly one is.
    /// Both arms up together (stretching, "hands up") counts as nothing.
    func activeSide(of person: PersonPose) -> GestureSide? {
        let right = isGesture(person, side: .right)
        let left = isGesture(person, side: .left)
        switch (left, right) {
        case (false, true): return .right
        case (true, false): return .left
        default: return nil
        }
    }

    func isGesture(_ p: PersonPose, side: GestureSide) -> Bool {
        let a = settings.aspect
        guard let ls = ok(p.leftShoulder), let rs = ok(p.rightShoulder) else { return false }
        let width = hypot((rs.x - ls.x) * a, rs.y - ls.y)
        guard width > 0.01 else { return false }
        let shoulder = side == .right ? rs : ls
        let other = side == .right ? ls : rs
        guard let wrist = ok(side == .right ? p.rightWrist : p.leftWrist) else { return false }
        let elbow = ok(side == .right ? p.rightElbow : p.leftElbow)

        switch settings.style {
        case .swipe:
            return false  // a movement, not a pose: see processSwipe
        case .raiseHand:
            // Wrist clearly above the head (nose if seen, else well above the shoulders).
            let headY = ok(p.nose)?.y ?? (max(ls.y, rs.y) + width * 0.6)
            guard wrist.y > headY + width * 0.25 else { return false }
            // Roughly above its own shoulder, not reaching across the body.
            guard abs((wrist.x - shoulder.x) * a) < width * 1.2 else { return false }
            if let elbow { return elbow.y > shoulder.y }
            return true

        case .armOut:
            // Outward = away from the other shoulder, along the shoulder line.
            let ux = (shoulder.x - other.x) * a / width
            let uy = (shoulder.y - other.y) / width
            let dx = (wrist.x - shoulder.x) * a
            let dy = wrist.y - shoulder.y
            let out = dx * ux + dy * uy
            let across = abs(-dx * uy + dy * ux)
            // Far out to the side and near shoulder height.
            guard out > width * 1.1, across < width * 0.55 else { return false }
            // Arm straight: elbow between shoulder and wrist, near the line.
            if let elbow {
                let ex = (elbow.x - shoulder.x) * a, ey = elbow.y - shoulder.y
                let elbowOut = ex * ux + ey * uy
                guard elbowOut > width * 0.35, elbowOut < out else { return false }
            }
            return true
        }
    }

    private func ok(_ j: PoseJoint?) -> PoseJoint? {
        guard let j, j.confidence >= settings.minConfidence else { return nil }
        return j
    }

    // MARK: Following the presenter

    /// Keeps following the same person; when lost, picks the biggest (closest) one.
    private func pickPresenter(_ people: [PersonPose], time: Double) -> Int? {
        let a = settings.aspect
        let candidates: [(index: Int, center: (x: Double, y: Double), size: Double)] =
            people.enumerated().compactMap { i, p in
                guard let c = p.center, let s = p.shoulderWidth(aspect: a), s > 0.01 else { return nil }
                return (i, c, s)
            }
        guard !candidates.isEmpty else {
            if time - lastSeen > lockTimeout { lockedCenter = nil }
            return nil
        }

        var chosen: (index: Int, center: (x: Double, y: Double), size: Double)?
        if let locked = lockedCenter, let size = lockedSize, time - lastSeen <= lockTimeout {
            let nearest = candidates.min { dist($0.center, locked) < dist($1.center, locked) }!
            if dist(nearest.center, locked) <= size * maxJump { chosen = nearest }
        }
        if chosen == nil {
            if lockedCenter != nil && time - lastSeen <= lockTimeout { return nil }
            chosen = candidates.max { $0.size < $1.size }
            presenterGeneration += 1
        }
        guard let chosen else { return nil }
        lockedCenter = chosen.center
        lockedSize = chosen.size
        lastSeen = time
        return chosen.index
    }

    private func dist(_ p: (x: Double, y: Double), _ q: (x: Double, y: Double)) -> Double {
        hypot((p.x - q.x) * settings.aspect, p.y - q.y)
    }
}

// MARK: - Recordings

/// Joints only (never images) from a real session, saved on the phone when the user turns on
/// "Record poses". Used to tune thresholds and as regression tests: replay with
/// ios-app/Tests/replay.sh, or drop into ios-app/Tests/recordings/ with `expected` filled in.
struct PoseRecording: Codable {
    struct Frame: Codable {
        var t: Double
        var people: [PersonPose]
    }

    var version = 1
    var created: Date
    var device: String
    var aspect: Double
    var style: GestureStyle
    var swapSides: Bool
    var holdDuration: Double
    var frames: [Frame] = []
    /// Commands the engine fired during recording, with times.
    var fired: [FiredCommand] = []
    /// What should have fired, filled in by hand when the recording becomes a test.
    var expected: [GestureCommand]?

    struct FiredCommand: Codable, Equatable {
        var t: Double
        var command: GestureCommand
    }

    var settings: GestureSettings {
        var s = GestureSettings()
        s.style = style
        s.swapSides = swapSides
        s.holdDuration = holdDuration
        s.aspect = aspect
        return s
    }

    /// Runs the frames through a fresh engine with `settings`.
    func replay(with settings: GestureSettings? = nil) -> [FiredCommand] {
        let engine = GestureEngine(settings: settings ?? self.settings)
        return frames.compactMap { frame in
            engine.process(people: frame.people, time: frame.t).command.map { FiredCommand(t: frame.t, command: $0) }
        }
    }
}
