#!/bin/zsh
set -euo pipefail
# A shared filename and bundle ID do not imply macOS sees the same app.
# Never replace a local installation with an unrelated signature by default.
verifyMatch() {
    local requirement
    requirement=$(codesign -d -r- "$1" 2>&1 | sed -nE 's/^(# )?designated => (.*)$/\2/p')
    [[ -n "$requirement" ]] && codesign --verify --strict -R="$requirement" "$2"
}
if ! verifyMatch "$1" "$2" || ! verifyMatch "$2" "$1"; then
    echo "Signing identity changed. Existing copy preserved. Build to a new folder or use the same HANDSCROLL_SIGN_IDENTITY." >&2
    exit 1
fi
