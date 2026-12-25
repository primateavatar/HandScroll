# HandScroll

Use your Mac with one hand in the air. Aim with the centre of your fist, pinch to click, scroll a window under the pointer, or flick an open palm to change desktops. A small, collapsible preview shows the joints Apple Vision is tracking.

[Get HandScroll for Mac](https://handscroll-mac.vercel.app) · [Gesture guide](Documentation/Gestures.md) · [Report a problem](https://github.com/primateavatar/HandScroll/issues)

HandScroll is free and open source under the MIT licence. It uses Swift, AppKit, SwiftUI, AVFoundation and Vision. Tracking runs on your Mac. The native app has no server connection, microphone input or video recording. The website handles sign-up separately from the app. You can also build from source without an account.

## Try it

Use macOS 14 or later, a camera and an Apple silicon or Intel Mac. Keep one installed copy in Applications. Close earlier HandScroll builds before launching. Allow Camera and Accessibility, select your hand and follow the calibration guide. Later launches use your saved fit automatically.

| Gesture | Action |
| --- | --- |
| Form an L with thumb and index, curl the rest, move your fist | Move the pointer |
| Pinch thumb and index, then release | Click |
| Hold that pinch, move, release | Drag and drop |
| Aim, then tap thumb and middle finger together briefly without moving | Right-click |
| Move a thumb and middle finger pinch vertically | Scroll the window under the pointer |
| Sweep an open palm left or right | Switch desktops |
| Raise only the middle finger for about half a second | Minimise the focused window |
| Hold a V for 0.7 seconds | Trigger Skydive if it is running |

Click the minus on the preview to fold it away. Click the hand on the upper slider to bring it back. The gear opens Settings and pauses desktop input. Practice is a safe place to test gestures. Use the pause button to stop the camera.

## Build locally

Install Xcode or Apple’s Command Line Tools. Run these commands inside the repository.

```sh
zsh test.command
zsh build.command
```

The build script runs the tests, generates the Dock icon and builds a native app in Build. Pass a new absolute destination directory to build without launching. Set UNIVERSAL=1 to include arm64 and x86_64. Tests replay synthetic observations and capture mouse events in memory. They do not touch the camera or manipulate your desktop.

Local builds use ad hoc signing by default. macOS can ask for fresh access when the code changes. The build checks signing requirements before replacing an installed copy. [Release notes for maintainers](Documentation/Distribution.md) describe stable signing and notarisation.

## Contributions

Share a short reproduction, macOS version, hand selection and the expected gesture. Avoid posting personal video, credentials or private signing files. For gesture changes, add a replay case for the intended action and a nearby motion that should do nothing.
