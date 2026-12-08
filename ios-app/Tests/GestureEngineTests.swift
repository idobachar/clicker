import Foundation

// Tests for Shared/GestureEngine.swift. Run: ios-app/Tests/run-gesture-tests.sh
// Poses are built in Vision coordinates (0…1, y up) for a 9:16 portrait frame.

var failures = 0
func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition { failures += 1; print("FAIL (line \(line)): \(message)") }
}

func j(_ x: Double, _ y: Double, _ c: Double = 0.9) -> PoseJoint { PoseJoint(x: x, y: y, confidence: c) }

enum Arm { case down, up, out, point }

/// A person standing at `cx`. Shoulder width is about 0.2 of the frame width.
/// The person faces the camera, so their right side is on the image's left.
func person(cx: Double = 0.5, scale: Double = 1, right: Arm = .down, left: Arm = .down) -> PersonPose {
    let sh = 0.1 * scale, shY = 0.6
    let rs = j(cx - sh, shY), ls = j(cx + sh, shY)
    func arm(_ a: Arm, shoulder: PoseJoint, dir: Double) -> (PoseJoint, PoseJoint) {
        switch a {
        case .down:  return (j(shoulder.x + dir * 0.02 * scale, shY - 0.1 * scale), j(shoulder.x + dir * 0.02 * scale, shY - 0.2 * scale))
        case .up:    return (j(shoulder.x + dir * 0.03 * scale, shY + 0.08 * scale), j(shoulder.x + dir * 0.03 * scale, shY + 0.2 * scale))
        case .out:   return (j(shoulder.x + dir * 0.13 * scale, shY), j(shoulder.x + dir * 0.27 * scale, shY + 0.01))
        // Bent elbow, forearm forward-ish: a casual point that should not count as "out".
        case .point: return (j(shoulder.x + dir * 0.06 * scale, shY - 0.06 * scale), j(shoulder.x + dir * 0.14 * scale, shY - 0.04 * scale))
        }
    }
    let (re, rw) = arm(right, shoulder: rs, dir: -1)
    let (le, lw) = arm(left, shoulder: ls, dir: 1)
    return PersonPose(nose: j(cx, shY + 0.07 * scale), neck: j(cx, shY),
                      leftShoulder: ls, rightShoulder: rs, leftElbow: le, rightElbow: re,
                      leftWrist: lw, rightWrist: rw)
}

/// Feeds the same pose at 15 fps for `seconds`, returns the commands that fired.
func run(_ engine: GestureEngine, _ people: [PersonPose], from t0: Double, seconds: Double) -> (commands: [GestureCommand], end: Double, last: GestureUpdate?) {
    var t = t0, commands: [GestureCommand] = [], last: GestureUpdate?
    while t < t0 + seconds {
        let u = engine.process(people: people, time: t)
        if let c = u.command { commands.append(c) }
        last = u
        t += 1.0 / 15
    }
    return (commands, t, last)
}

// Raise right hand → next, exactly once while held.
do {
    let e = GestureEngine()
    var r = run(e, [person()], from: 0, seconds: 1)
    check(r.commands.isEmpty, "idle pose fires nothing")
    r = run(e, [person(right: .up)], from: r.end, seconds: 3)
    check(r.commands == [.next], "held right hand fires next once, got \(r.commands)")
    check(r.last?.phase == .rearm, "stays in rearm while the hand is still up")
    r = run(e, [person()], from: r.end, seconds: 0.5)
    r = run(e, [person(left: .up)], from: r.end, seconds: 1.5)
    check(r.commands == [.prev], "left hand fires prev after release, got \(r.commands)")
}

// Short flicks do not fire.
do {
    let e = GestureEngine()
    var t = 0.0, fired = false
    for _ in 0..<10 {
        var r = run(e, [person(right: .up)], from: t, seconds: 0.3)
        fired = fired || !r.commands.isEmpty
        r = run(e, [person()], from: r.end, seconds: 0.4)
        t = r.end
    }
    check(!fired, "0.3 s raises never fire")
}

// Both hands up = nothing.
do {
    let e = GestureEngine()
    let r = run(e, [person(right: .up, left: .up)], from: 0, seconds: 2)
    check(r.commands.isEmpty, "both hands up fires nothing")
}

// One missed frame does not reset the hold.
do {
    let e = GestureEngine()
    var commands: [GestureCommand] = []
    var t = 0.0
    for i in 0..<12 {
        let p = i == 4 ? person() : person(right: .up)
        if let c = e.process(people: [p], time: t).command { commands.append(c) }
        t += 1.0 / 15
    }
    check(commands == [.next], "a single dropped frame is tolerated, got \(commands)")
}

// Swap sides.
do {
    var s = GestureSettings(); s.swapSides = true
    let e = GestureEngine(settings: s)
    let r = run(e, [person(right: .up)], from: 0, seconds: 1.5)
    check(r.commands == [.prev], "swapped: right hand = prev")
}

// Arm-out style: straight arm counts, raised hand and casual point do not.
do {
    var s = GestureSettings(); s.style = .armOut
    let e = GestureEngine(settings: s)
    check(e.activeSide(of: person(right: .out)) == .right, "right arm out detected")
    check(e.activeSide(of: person(left: .out)) == .left, "left arm out detected")
    check(e.activeSide(of: person(right: .point)) == nil, "bent casual point ignored")
    check(e.activeSide(of: person(right: .up)) == nil, "raised hand is not arm-out")
    check(e.activeSide(of: person()) == nil, "arms down ignored")
}

// Raise style ignores arm-out.
do {
    let e = GestureEngine()
    check(e.activeSide(of: person(right: .out)) == nil, "arm out is not a raise")
    check(e.activeSide(of: person(right: .point)) == nil, "point is not a raise")
}

// Low-confidence wrist is ignored.
do {
    let e = GestureEngine()
    var p = person(right: .up)
    p.rightWrist?.confidence = 0.1
    check(e.activeSide(of: p) == nil, "low-confidence wrist ignored")
}

// The presenter (biggest person) is followed; a smaller audience member raising a hand is ignored.
do {
    let e = GestureEngine()
    let presenter = person(cx: 0.3, scale: 1.2)
    var r = run(e, [presenter, person(cx: 0.8, scale: 0.5)], from: 0, seconds: 1)
    check(r.last?.trackedIndex == 0, "biggest person picked")
    r = run(e, [presenter, person(cx: 0.8, scale: 0.5, right: .up)], from: r.end, seconds: 2)
    check(r.commands.isEmpty, "audience hand ignored, got \(r.commands)")
    // Order of people in the frame changes; still follows the presenter.
    r = run(e, [person(cx: 0.8, scale: 0.5), person(cx: 0.32, scale: 1.2, right: .up)], from: r.end, seconds: 1.5)
    check(r.commands == [.next], "presenter followed across index change, got \(r.commands)")
    check(r.last?.trackedIndex == 1, "tracked index follows the presenter")
}

// While the presenter is briefly lost, a bystander is not picked up.
do {
    let e = GestureEngine()
    var r = run(e, [person(cx: 0.3)], from: 0, seconds: 1)
    r = run(e, [person(cx: 0.85, scale: 0.6, right: .up)], from: r.end, seconds: 1)
    check(r.commands.isEmpty, "bystander ignored during short loss")
    check(r.last?.phase == .noPerson, "reports no person while presenter is missing")
    // After the timeout, the bystander becomes the presenter.
    r = run(e, [person(cx: 0.85, scale: 0.6)], from: r.end, seconds: 2.5)
    check(r.last?.trackedIndex == 0, "relocks after timeout")
}

// No people.
do {
    let e = GestureEngine()
    check(e.process(people: [], time: 0).phase == .noPerson, "empty frame = no person")
}

// Progress rises while holding.
do {
    let e = GestureEngine()
    for t in [0.0, 0.1, 0.2] { _ = e.process(people: [person(right: .up)], time: t) }
    let u = e.process(people: [person(right: .up)], time: 0.25)
    if case let .holding(side, progress) = u.phase {
        check(side == .right && abs(progress - 0.5) < 0.01, "progress halfway at 0.25 s, got \(progress)")
    } else {
        check(false, "expected holding, got \(u.phase)")
    }
}

// Recordings survive a JSON round trip and replay the same way.
do {
    var rec = PoseRecording(created: Date(timeIntervalSince1970: 0), device: "test", aspect: 9.0 / 16,
                            style: .raiseHand, swapSides: false, holdDuration: 0.5)
    var t = 0.0
    for (pose, seconds) in [(person(), 1.0), (person(right: .up), 1.0), (person(), 1.0), (person(left: .up), 1.0)] {
        let end = t + seconds
        while t < end { rec.frames.append(.init(t: t, people: [pose])); t += 1.0 / 15 }
    }
    let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
    let back = try! decoder.decode(PoseRecording.self, from: encoder.encode(rec))
    check(back.frames.count == rec.frames.count, "frames survive JSON")
    check(back.replay().map(\.command) == [.next, .prev], "replay fires next, prev; got \(back.replay().map(\.command))")
    if let out = ProcessInfo.processInfo.environment["WRITE_FIXTURE"] {
        rec.expected = [.next, .prev]
        encoder.outputFormatting = [.sortedKeys]
        try! encoder.encode(rec).write(to: URL(fileURLWithPath: out))
    }
}

print(failures == 0 ? "All gesture engine tests passed" : "\(failures) failure(s)")
exit(failures == 0 ? 0 : 1)
