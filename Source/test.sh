#!/bin/bash
set -eu
cd "$(dirname "$0")"
work="$PWD/../.build/eps-tools"
mkdir -p "$work"
sourceTree="$work/ghostpdl-10.08.0"
xcrun swiftc -O -module-cache-path "$work/../swift-cache" -target arm64-apple-macosx13.0 src/Engine.swift src/Layout.swift tests/main.swift -o "$work/testengine"
# Keep visible test inputs outside hidden build and cloud-synced directories.
fixtures="$(mktemp -d)"
"$work/testengine" "${1:-$sourceTree/bin/gs}" "$fixtures" "$sourceTree/examples/tiger.eps"
