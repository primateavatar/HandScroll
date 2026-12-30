#!/bin/zsh
set -eu
cd "${0:A:h}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/handscroll-tests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-cache-path "${SWIFT_MODULECACHE_PATH:-$tmp/cache}" Sources/{Ink,InkOverlay,DesktopSetup,TrackingPower,FrameWatchdog,Lessons,Gestures,Calibration,Reach,Stability,TargetAssist,ScreenSelection,RegionCapture,HUDInput,PeaceScroll,Interaction,Minimize,Output,SkydiveVoice,Pointer,MouseDriver}.swift Tests/main.swift -o "$tmp/Tests"
"$tmp/Tests"
# Exercise signed-update handling offline for every local build.
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-cache-path "${SWIFT_MODULECACHE_PATH:-$tmp/cache}" Sources/Updates.swift Tests/Distribution.swift -o "$tmp/UpdateTests"
"$tmp/UpdateTests"
