#!/bin/zsh
set -eu
cd "${0:A:h}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/handscroll-tests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-cache-path "${SWIFT_MODULECACHE_PATH:-$tmp/cache}" Sources/{DesktopSetup,Gestures,Calibration,Reach,Stability,TargetAssist,HUDInput,Interaction,Minimize,Output,Pointer,MouseDriver}.swift Tests/main.swift -o "$tmp/Tests"
"$tmp/Tests"
