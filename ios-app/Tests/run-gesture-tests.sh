#!/bin/sh
# Compiles the gesture engine with its tests and runs them on this Mac (no simulator needed).
# Also replays every recording in Tests/recordings/ that has an "expected" list.
set -e
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
cp Tests/GestureEngineTests.swift "$dir/main.swift"
swiftc -O Shared/GestureEngine.swift "$dir/main.swift" -o "$dir/gesture-tests"
"$dir/gesture-tests"
for f in Tests/recordings/*.json; do
  [ -e "$f" ] || continue
  echo "replay $f"
  Tests/replay.sh "$f" > "$dir/replay.out" || { cat "$dir/replay.out"; exit 1; }
  tail -1 "$dir/replay.out"
done
