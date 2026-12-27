#!/bin/zsh
# Only package a notarised app exported by Organizer. Never re-sign the export.
set -euo pipefail
[[ $# == 1 ]] || { echo "Provide the path of the exported HandScroll.app" >&2; exit 1; }
app=$(cd "$1" && pwd -P)
cd "$(dirname "$0")/.."
: "${HANDSCROLL_TEAM_ID:?Set your Apple developer team ID}"
[[ "$HANDSCROLL_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]
[[ "$(basename "$app")" == 'HandScroll.app' ]]
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="Fingermouse-$version-macOS.zip"
mkdir -p Release
[[ ! -e "Release/$name" && ! -e "Release/$name.sha256" ]]
tmp=$(mktemp -d "$PWD/Release/.export.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
checkReleaseApp() {
  local bundle="$1" field arch description
  for field in CFBundleIdentifier CFBundleVersion CFBundleShortVersionString; do
    [[ "$(plutil -extract "$field" raw Info.plist)" == "$(plutil -extract "$field" raw "$bundle/Contents/Info.plist")" ]]
  done
  xcrun lipo "$bundle/Contents/MacOS/HandScroll" -verify_arch arm64 x86_64
  codesign --verify --strict --all-architectures "$bundle"
  for arch in arm64 x86_64; do
    description=$(codesign -d --arch "$arch" --verbose=4 "$bundle" 2>&1)
    grep -qF 'Authority=Developer ID Application:' <<< "$description"
    grep -qxF "TeamIdentifier=$HANDSCROLL_TEAM_ID" <<< "$description"
    grep -qF '(runtime)' <<< "$description"
  done
  if [[ -n "${HANDSCROLL_PREVIOUS_APP:-}" ]]; then
    zsh verify-update.zsh "$HANDSCROLL_PREVIOUS_APP" "$bundle"
  fi
  xcrun stapler validate "$bundle"
  spctl --assess --verbose=2 --type execute "$bundle"
}
checkReleaseApp "$app"
ditto -c -k --keepParent "$app" "$tmp/$name"
ditto -x -k "$tmp/$name" "$tmp/check"
checkReleaseApp "$tmp/check/HandScroll.app"
(cd "$tmp" && shasum -a 256 "$name" > "$name.sha256")
mv "$tmp/$name" "$tmp/$name.sha256" Release/
cat "Release/$name.sha256"
