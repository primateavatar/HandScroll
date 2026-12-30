#!/bin/zsh
# Builds an app on this Mac. Developer ID releases use Tools/release.zsh.
set -euo pipefail
cd "${0:A:h}"
dest="${1:-$PWD/Build}"
mkdir -p "$dest"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/handscroll-build.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-$tmp/cache}"
mkdir -p "$SWIFT_MODULECACHE_PATH" "$tmp/icon"
zsh test.command
app="$tmp/HandScroll.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
cp Resources/Lessons/{aim,click,scroll,minimise,voice}.webp "$app/Contents/Resources/"
common=(-swift-version 5 -module-cache-path "$SWIFT_MODULECACHE_PATH")
xcrun swiftc "${common[@]}" Tools/Icon.swift -o "$tmp/MakeIcon"
"$tmp/MakeIcon" "$tmp/icon" "$app/Contents/Resources/HandScroll.icns"
architectures=("$(uname -m)")
if [[ "${UNIVERSAL:-0}" == 1 ]]; then architectures=(arm64 x86_64); fi
bins=()
for arch in "${architectures[@]}"; do
  echo "Compiling HandScroll for $arch"
  xcrun swiftc "${common[@]}" -target "$arch-apple-macos14.0" -O -whole-module-optimization -module-name HandScroll Sources/*.swift -o "$tmp/HandScroll-$arch"
  bins+=("$tmp/HandScroll-$arch")
done
xcrun lipo -create "${bins[@]}" -output "$app/Contents/MacOS/HandScroll"
chmod +x "$app/Contents/MacOS/HandScroll"
identity="${HANDSCROLL_SIGN_IDENTITY:--}"
flags=(--timestamp=none)
if [[ "$identity" != "-" ]]; then flags=(--timestamp --options runtime --entitlements Tools/Release.entitlements); fi
codesign --force --sign "$identity" "${flags[@]}" "$app"
codesign --verify --strict --all-architectures "$app"
target="$dest/HandScroll.app"
if [[ -e "$target" ]]; then
  if diff -rq "$app" "$target" >/dev/null; then
    echo "Existing build is identical."
  else
    zsh verify-update.zsh "$target" "$app"
    mv "$target" "$dest/HandScroll-$(date +%Y%m%d%H%M%S).backup"
    ditto "$app" "$target"
  fi
else
  ditto "$app" "$target"
fi
codesign --verify --strict --all-architectures "$target"
echo "Built $target"
if (( $# == 0 )); then open "$target"; fi
