#!/bin/sh
# Compiles the gesture engine with its tests and runs them on this Mac (no simulator needed).
set -e
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
cp Tests/GestureEngineTests.swift "$dir/main.swift"
swiftc -O Shared/GestureEngine.swift "$dir/main.swift" -o "$dir/gesture-tests"
"$dir/gesture-tests"
