#!/bin/zsh
# Developer ID signing and notarization for distribution outside the App Store.
set -euo pipefail
cd "${0:A:h:h}"
: "${HANDSCROLL_SIGN_IDENTITY:?Provide a Developer ID Application identity}"
: "${HANDSCROLL_NOTARY_PROFILE:?Provide a stored notarytool profile}"
: "${HANDSCROLL_TEAM_ID:?Provide your Apple developer team ID}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/handscroll-release.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HANDSCROLL_SIGN_IDENTITY
UNIVERSAL=1 zsh build.command "$tmp"
app="$tmp/HandScroll.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
name="Fingermouse-$version-macOS.zip"
mkdir -p Release
test ! -e "Release/$name"
codesign -dv --verbose=4 "$app" 2>&1 | grep -F "Authority=Developer ID Application:"
[[ "$(codesign -dv --verbose=4 "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')" == "$HANDSCROLL_TEAM_ID" ]]
xcrun lipo "$app/Contents/MacOS/HandScroll" -verify_arch arm64 x86_64
if [[ -n "${HANDSCROLL_PREVIOUS_APP:-}" ]]; then zsh verify-update.zsh "$HANDSCROLL_PREVIOUS_APP" "$app"; fi
ditto -c -k --keepParent "$app" "$tmp/upload.zip"
xcrun notarytool submit "$tmp/upload.zip" --keychain-profile "$HANDSCROLL_NOTARY_PROFILE" --wait --output-format json > "$tmp/result.json"
if [[ "$(plutil -extract status raw "$tmp/result.json")" != Accepted ]]; then
    cat "$tmp/result.json"
    exit 1
fi
xcrun stapler staple "$app"
zsh Tools/package-export.zsh "$app"
