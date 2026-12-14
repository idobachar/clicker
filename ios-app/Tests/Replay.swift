import Foundation

// Replays a pose recording (joints only) through the gesture engine and prints what fires.
// Usage: ios-app/Tests/replay.sh recording.json [--style raiseHand|armOut] [--hold 0.5] [--swap]

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: replay.sh recording.json [--style raiseHand|armOut] [--hold seconds] [--swap]")
    exit(2)
}
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
let recording: PoseRecording
do {
    recording = try decoder.decode(PoseRecording.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
} catch {
    print("Cannot read \(args[1]): \(error)")
    exit(2)
}

var settings = recording.settings
var i = 2
while i < args.count {
    switch args[i] {
    case "--style" where i + 1 < args.count: settings.style = GestureStyle(rawValue: args[i + 1]) ?? settings.style; i += 1
    case "--hold" where i + 1 < args.count: settings.holdDuration = Double(args[i + 1]) ?? settings.holdDuration; i += 1
    case "--swap": settings.swapSides.toggle()
    default: print("ignoring \(args[i])")
    }
    i += 1
}

let t0 = recording.frames.first?.t ?? 0
let duration = (recording.frames.last?.t ?? t0) - t0
let peopleCounts = recording.frames.map(\.people.count)
print(String(format: "%@ · %d frames · %.0f s · %.1f fps · up to %d people",
             recording.device, recording.frames.count, duration,
             duration > 0 ? Double(recording.frames.count) / duration : 0, peopleCounts.max() ?? 0))
print("settings: style=\(settings.style.rawValue) hold=\(settings.holdDuration) swap=\(settings.swapSides)")

let fired = recording.replay(with: settings)
print("\nfired (\(fired.count)):")
for f in fired { print(String(format: "  %7.2f s  %@", f.t - t0, f.command.rawValue)) }
print("\nduring recording (\(recording.fired.count)): " + recording.fired.map(\.command.rawValue).joined(separator: " "))
if let expected = recording.expected {
    let got = fired.map(\.command)
    print(got == expected ? "\nmatches expected ✓" : "\nexpected: \(expected.map(\.rawValue).joined(separator: " ")) ✗")
    exit(got == expected ? 0 : 1)
}
