# Fingermouse

[![Fingermouse — Gesture control for Mac and Windows](https://fingermouse.app/fingermouse.jpg)](https://fingermouse.app)

**Give your mouse the finger.** Scroll with a peace sign. Capture a rectangle with two pinches. Minimise a window with one very specific finger. Works with [Skydive](https://openai.com/index/meet-skydive/).

Aim with the centre of your fist, pinch to click, scroll the window under the pointer, or sweep an open palm to change desktops. Tracking runs locally. Neither app records camera footage or audio. The website handles sign-up separately. Both apps are open source under the MIT licence and can be built without an account.

[Download for your computer](https://fingermouse.app/) · [Send feedback](https://fingermouse.app/support.html#feedback) · [Check for updates](https://fingermouse.app/support.html#updates)

The official website asks you to accept the [terms](https://fingermouse.app/terms.html) and sign in before downloading. It counts verified browser deliveries separately from sign-ups. Neither desktop app reports installs or usage. Read the [privacy policy](https://fingermouse.app/privacy.html).

Use the question mark in Mac settings or the Windows tray menu to send feedback or check your version. The contact form sends reports to a private inbox. A reply address is optional. From 2.9.1, the app checks for updates on launch and daily, verifies new releases and installs them on quit. Disable **Automatic updates** in the same menu to check manually. Older versions need one manual upgrade.

## Draw on screen

Select **Draw** in the bottom-right panel. Paint freehand or choose an arrow, circle or square. Keep pinching as you move, then separate your fingers to finish. A round loop snaps to a circle when you release near the start. Scroll with a peace sign or use **Mouse** to click while keeping your marks visible. Wave either open hand left, right, left from the wrist to clear. **Undo** restores your marks. [Drawing controls](Documentation/Gestures.md#draw-on-the-screen)

## Windows 11 x64 beta

[Download for Windows](https://fingermouse.app/#windows) · [Setup, gesture guide and build instructions](Windows/README.md)

The Windows version uses MediaPipe, WebView2 and native Windows input. Install the .exe, choose your hand and map four comfortable corners to your primary display. Pause with Ctrl + Alt + P or use the system tray. Swipe an open hand to switch virtual desktops. Create another desktop with Win + Ctrl + D first. To use Skydive, first configure Ctrl + Alt + S in Skydive and enable the shortcut in Fingermouse.

This beta installer is unsigned. Windows may flag or block it. Keep security protections enabled. The SHA-256 for `Fingermouse-2.9.3-Windows-x64.exe` is `78918c355ff225054a0fc4f79dff166ca3337592ee1b2d17380b6b7e6e85fcfa`. [Windows verification run](https://github.com/primateavatar/HandScroll/actions/runs/52792362025)

## macOS 14 and later

[Download for Mac](https://fingermouse.app/#mac) · [Mac gestures](Documentation/Gestures.md)

The Mac version uses Swift, AppKit, SwiftUI, AVFoundation and Vision. The app inside the DMG is signed by Rex Machina Pte. Ltd. and notarised by Apple. The website requests a verified Google email for the free download. The native app needs no account. The SHA-256 for `Fingermouse-2.10.0-macOS.dmg` is `b658149d55528fc3507c907a86675b1e516a562c69b719c38e611ed999d1d659`.

Fingermouse was previously called HandRiot and HandScroll. Quit the old app. If it’s named HandScroll in Applications, rename it Fingermouse there first. Open the DMG and drag Fingermouse into Applications. Choose Replace when prompted, then open Fingermouse from Applications. The signing identity and calibration stay the same. Earlier screenshots remain in `Pictures/HandScroll`.

Use macOS 14 or later, a camera and an Apple silicon or Intel Mac. Keep one installed copy in Applications. Close earlier HandScroll builds before launching. Allow Camera and Accessibility. Choose your hand and select **Start practice**. Aim and click in the sample window, calibrate your reach, then try each enabled gesture. Select **Start using Fingermouse** to control your Mac. Later launches remember your setup. Replay via Settings → ? → Gesture walkthrough.

| Gesture | Action |
| --- | --- |
| Form an L with thumb and index, curl the rest, move your fist | Move the pointer |
| Pinch thumb and index, then release | Click |
| Pinch and release thumb and index twice quickly | Double-click |
| Pinch thumb and index while raising the other three fingers | Right-click |
| Hold a regular pinch, move, release | Drag and drop |
| After dragging, keep the pinch and raise your other three fingers | Release and right-click the selection for Copy |
| Aim, then tap thumb and middle finger together briefly without moving | Right-click |
| Move a peace sign vertically | Scroll the window under the pointer. Flick to glide, then return to an L to stop |
| Sweep an open palm left or right | Switch desktops |
| Raise only the middle finger for 0.2 seconds | Minimise the focused window |
| Pinch thumb to index on each hand, touch the two pinches together, pull apart and release both | Save a rectangle to your Mac’s screenshot folder |
| Extend thumb and little finger for half a second, palm facing either way | Invoke Skydive or stop voice. Lower your hand between signs. |

For tiny buttons, slow down nearby. A blue ring means you can pinch to hold the target. Screenshots are optional and need macOS Screen Recording permission. The app requests only the selected rectangle on release. It saves PNG files locally without audio. The frame starts near the meeting point of your fingers. Pull to opposite corners. Horizontal movement sets the width and vertical movement sets the height. Move both hands together to position the frame. Open both pinches when the frame turns mint. A thumbnail shows where the PNG was saved. Right-click the Dock icon and choose **Open Screenshots Folder**. To cancel, lower a hand out of view before releasing.

Click the minus on the preview to fold it away. Click the hand on the upper slider to bring it back. The gear opens Settings and pauses desktop input. Practice is a safe place to test gestures. Use the pause button to stop the camera. Choose **Settings → ? → Energy use** to see the last 30 seconds of local CPU and power estimates. The camera and system services can draw additional power.

## Build locally on macOS

Install Xcode or Apple’s Command Line Tools. Run these commands inside the repository.

```sh
zsh test.command
zsh build.command
```

The build script runs the tests, generates the Dock icon and builds a native app in Build. Pass a new absolute destination directory to build without launching. Set UNIVERSAL=1 to include arm64 and x86_64. Tests replay synthetic observations, capture mouse events in memory and check the signed update flow offline. They do not touch the camera or manipulate your desktop.

Local builds use ad hoc signing by default. macOS can ask for fresh access when the code changes. The build checks signing requirements before replacing an installed copy. [Release notes for maintainers](Documentation/Distribution.md) describe stable signing and notarisation.

## Contributions

Share a short reproduction, operating system version, hand selection and the expected gesture. Avoid posting personal video, credentials or private signing files. For gesture changes, add a replay case for the intended action and a nearby motion that should do nothing.
