# Mac release checklist

Keep the production bundle identifier, publisher team and Developer ID distribution method stable. Install the app in Applications. The first installation requires the user's consent for Camera and Accessibility. Never remove unrelated entries, modify privacy databases, or ask users to bypass Gatekeeper.

Set HANDSCROLL_SIGN_IDENTITY to your local Developer ID Application identity, HANDSCROLL_TEAM_ID to your developer team identifier and HANDSCROLL_NOTARY_PROFILE to an existing notarytool keychain profile. Set HANDSCROLL_PREVIOUS_APP to the previous notarised application path to check equivalent signing requirements. Run `zsh Tools/release.zsh` from the repository root. Keep private keys, credential files and personal profiles out of Git.

Alternatively, use Xcode Organizer with an authorised cloud-managed Developer ID. Select Custom → Direct Distribution → Upload, the correct team and automatic signing. Check the summary for both architectures, the camera entitlement and Developer ID Application. Wait for the Apple notary result and export the notarised application. Run `codesign --verify --strict --all-architectures`, `xcrun stapler validate` and `spctl --assess --type execute` against that exported app. Zip with ditto and verify the extracted copy again. Never publish the unsigned archive input.

For each release, test an upgrade over an authorised copy, a first launch, permission revocation and recovery, a full calibration, both hand choices, a held drag interrupted by pause, and swiping across multiple desktops. Only distribute a verified release. Tag the corresponding source and publish the ZIP checksum.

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
