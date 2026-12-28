#!/bin/zsh
# Run after exporting a notarised HandScroll.app. Requires ds_store and mac_alias.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$1"
web="$2"
target="$3"
[[ -f "$app/Contents/CodeResources" && -f "$app/Contents/MacOS/HandScroll" && ! -e "$target" ]]
tmp=$(mktemp -d "$TMPDIR/fm-disk.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
src="$tmp/disk"
mkdir -p "$src/.background"
ditto "$app" "$src/Fingermouse.app"
cp "$app/Contents/Resources/HandScroll.icns" "$src/.VolumeIcon.icns"
ln -s /Applications "$src/Applications"
xcrun swiftc -module-cache-path "$tmp/modules" Tools/DiskLayout.swift -o "$tmp/layout"
"$tmp/layout" "$web" "$tmp"
tiffutil -cathidpicheck "$tmp/layout1.tiff" "$tmp/layout2.tiff" -out "$src/.background/Install.tiff"
python3 Tools/DiskFinder.py "$src" "$tmp/layout.dmg"
hdiutil convert "$tmp/layout.dmg" -format UDZO -imagekey zlib-level=9 -o "$target"
hdiutil verify "$target"
shasum -a 256 "$target"
