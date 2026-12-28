# Mac release checklist

Keep the production bundle identifier, publisher team and Developer ID distribution method stable. Install the app in Applications. The first installation requires the user's consent for Camera and Accessibility. Never remove unrelated entries, modify privacy databases, or ask users to bypass Gatekeeper.

Set HANDSCROLL_SIGN_IDENTITY to your local Developer ID Application identity, HANDSCROLL_TEAM_ID to your developer team identifier and HANDSCROLL_NOTARY_PROFILE to an existing notarytool keychain profile. Set HANDSCROLL_PREVIOUS_APP to the previous notarised application path to check equivalent signing requirements. Run `zsh Tools/release.zsh` from the repository root. Keep private keys, credential files and personal profiles out of Git.

Alternatively, use Xcode Organizer with an authorised cloud-managed Developer ID. Select Custom → Direct Distribution → Upload, the correct team and automatic signing. Check the summary for both architectures, the camera entitlement and Developer ID Application. Wait for the Apple notary result and export the notarised application. Run `codesign --verify --strict --all-architectures`, `xcrun stapler validate` and `spctl --assess --type execute` against that exported app. Zip with ditto and verify the extracted copy again. Never publish the unsigned archive input.

For each release, test an upgrade over an authorised copy, a first launch, permission revocation and recovery, a full calibration, both hand choices, a held drag interrupted by pause, and swiping across multiple desktops. Only distribute a verified release. Tag the corresponding source and publish the DMG checksum.

## Repeat a cloud-signed release

Set HANDSCROLL_TEAM_ID to the same publisher team used for the previous release. Bump the app version and build number in Info.plist as needed. Run the following command from the repository root with Xcode and Python 3 installed.

~~~sh
zsh Tools/archive.zsh
~~~

Open the resulting archive in Xcode Organizer. Use the cloud signing and upload steps above. After Apple accepts the submission, select Export Notarized App. Set HANDSCROLL_PREVIOUS_APP to the previous signed bundle when available. Use the exported app as the argument to the packaging script.

~~~sh
zsh Tools/package-export.zsh "/path/to/export/HandScroll.app"
~~~

The script verifies the team, Developer ID, runtime, version, architecture, ticket and Gatekeeper assessment before packaging. It repeats these checks after extraction. It writes a ZIP and SHA-256 file under Release. Keep the uploaded archive and exported app until the next update is verified.

## Branded Mac installer

Use the same verified export for both the private update archive and the public disk image. Set ART to the folder containing the website assets anton.ttf and surfer-f9d327cb8c.webp. Install ds_store and mac_alias in the build Python environment.

~~~sh
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
zsh Tools/disk-image.zsh "/path/to/export/HandScroll.app" "$ART" "$PWD/Release/Fingermouse-$version-macOS.dmg"
~~~

Mount the image. Check that Finder shows Fingermouse and the Applications alias. Verify the copied application, its ticket and its architectures again. The app carries the Developer ID signature and notarisation ticket. The disk image is a separate container.

## Automatic updates

The direct installers check for a platform-specific release on launch and daily while open. Clients verify a signed P-256 release record with a pinned public key, require a newer version, and verify size and SHA-256 before staging. Update downloads send a checksum shared by copies of the installed build. Keep previous build checksums eligible. Keep the private release key outside the repository, CI logs and deployment. Check an upgrade and a rejected tampered payload before promoting a release.

Mac verifies the Apple team, bundle identifier, version, signature and Gatekeeper assessment before replacing the app on quit. Windows runs the verified per-user installer on exit. Release signing and Windows publisher trust are separate. To require Authenticode on the Windows release host, set FM_REQUIRE_SIGNING=1 and supply either FM_SIGN_THUMBPRINT for the certificate store or FM_SIGN_METADATA and FM_SIGN_DLIB for Microsoft signing. Run Windows/Build.ps1 and verify the application and installer before publishing. The 2.9.1 Windows installer has no Authenticode signature.
