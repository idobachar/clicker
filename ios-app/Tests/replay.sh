#!/bin/sh
# Replays a pose recording shared from the iPhone (Hand gestures → ⋯ → Share last recording).
set -e
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
cp Tests/Replay.swift "$dir/main.swift"
swiftc -O Shared/GestureEngine.swift "$dir/main.swift" -o "$dir/replay"
"$dir/replay" "$@"
