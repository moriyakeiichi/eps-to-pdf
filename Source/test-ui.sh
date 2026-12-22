#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p ../.build/eps-tools
work="$(cd ../.build/eps-tools && pwd)"
xcrun swiftc -D UITEST -module-cache-path "$work/../swift-cache" -target arm64-apple-macosx13.0 src/*.swift tests/UI.swift -o "$work/test-ui"
out=$(mktemp -d "$work/ui.XXXXXXXX")
echo "$out"
"$work/test-ui" "${1:-$work/ghostpdl-10.08.0/bin/gs}" "$PWD/examples/Illustrations.eps" "$out"
