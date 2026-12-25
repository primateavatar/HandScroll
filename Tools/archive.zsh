#!/bin/zsh
# Build a universal local archive for Xcode Organizer's cloud-managed signing.
# This command never uploads, launches, or installs anything.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${HANDSCROLL_TEAM_ID:?Set your Apple developer team ID}"
[[ "$HANDSCROLL_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "Set HANDSCROLL_TEAM_ID to your ten-character team ID." >&2; exit 1; }
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
build=$(plutil -extract CFBundleVersion raw Info.plist)
mkdir -p Release
out="$PWD/Release/HandScroll-$version-$build.xcarchive"
[[ ! -e "$out" ]] || { echo "Archive already exists at $out" >&2; exit 1; }
tmp=$(mktemp -d "$PWD/Release/.archive.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
archive="$tmp/HandScroll.xcarchive"
dest="$archive/Products/Applications"
app="$dest/HandScroll.app"
UNIVERSAL=1 HANDSCROLL_SIGN_IDENTITY=- zsh build.command "$dest"
xcrun lipo "$app/Contents/MacOS/HandScroll" -verify_arch arm64 x86_64
python3 - "$archive" "$HANDSCROLL_TEAM_ID" <<'PY'
import datetime, pathlib, plistlib, subprocess, sys
get=lambda *args: subprocess.check_output(args,text=True).strip()
archive=pathlib.Path(sys.argv[1])
app=pathlib.Path("Applications/HandScroll.app")
info=archive/'Products'/app/'Contents/Info.plist'
metadata=plistlib.loads(info.read_bytes())
ver,build=get("xcodebuild","-version").splitlines()[:2]
parts=(ver.split()[1].split('.')+['0','0'])[:3]
xcode='%02d%d%d'%tuple(map(int,parts))
sdk=get("xcrun","--sdk","macosx","--show-sdk-version")
sdk_build=get("xcrun","--sdk","macosx","--show-sdk-build-version")
metadata.update(BuildMachineOSBuild=get('sw_vers','-buildVersion'),DTXcode=xcode,DTXcodeBuild=build.split()[-1],
                DTPlatformName="macosx",DTPlatformVersion=sdk,DTPlatformBuild=sdk_build,
                DTSDKName="macosx"+sdk,DTSDKBuild=sdk_build,CFBundleSupportedPlatforms=['MacOSX'])
info.write_bytes(plistlib.dumps(metadata))
props={k:metadata[k] for k in ("CFBundleIdentifier","CFBundleShortVersionString","CFBundleVersion")}
props.update(ApplicationPath=str(app),Architectures=['arm64','x86_64'],Team=sys.argv[2],
             IconPaths=[str(app/'Contents/Resources/HandScroll.icns')],SigningIdentity="Sign to Run Locally")
(archive/'Info.plist').write_bytes(plistlib.dumps(dict(ArchiveVersion=2,Name='HandScroll',SchemeName='HandScroll',
    CreationDate=datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),ApplicationProperties=props)))
PY
codesign --force --sign - --timestamp=none --options runtime --entitlements Tools/Release.entitlements "$app"
codesign --verify --strict --all-architectures "$app"
mv "$archive" "$out"
echo "Open this archive in Xcode Organizer for Developer ID signing and notarisation."
echo "$out"
