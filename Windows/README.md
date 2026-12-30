# Fingermouse for Windows 11 x64

[Download for Windows](https://fingermouse.app/#windows) · [Send feedback](https://fingermouse.app/support.html#feedback/win) · [Check for updates](https://fingermouse.app/support.html#updates/win)

Fingermouse uses your webcam to control the primary display. The beta targets Windows 11 x64 with the Microsoft Edge WebView2 Runtime. This direct installer is unsigned and Windows may flag or block it. Keep Windows security protections enabled. The Mac build uses a separate installer.

## Start

Run the installer under your own Windows account. Open Fingermouse from Start. Choose Left, Right, Either or Both. Select **Set up camera**. Windows must allow desktop apps to access your camera. Make an L with your thumb and index finger and curl the others in. Move the centre of your fist to four comfortable corners, holding still at each one. Select **Start Fingermouse**. Each hand setting remembers its own calibration.

Use **Ctrl + Alt + P** to pause or resume, or use the small hand panel. Settings stops tracking and releases the camera. The tray offers Pause, Settings, Send feedback, Check for updates and Quit. The direct installer checks for signed updates on launch and daily. Verified updates install when you quit. Turn off **Automatic updates** in the tray menu if you prefer to check manually. Store packages use Store updates. If another program already owns the hotkey, use the panel or tray. Windows Settings → Apps → Installed apps removes the app. Local preferences are under the current user's Local AppData folder in HandRiot.

| Gesture | Action |
| --- | --- |
| Make an L and steer with your fist | Aim |
| Pinch and release, or repeat quickly | Click or double-click |
| Hold a pinch and move | Drag |
| Raise the other three fingers while pinched | Right-click |
| Move a peace sign vertically | Scroll, flick and relax for momentum |
| Sweep an open hand | Switch existing virtual desktops |
| Raise only the middle finger for 0.2 seconds | Minimise the foreground window |
| Touch both pinches, pull to opposite corners, open both | Save a free rectangle to the Windows Screenshots folder |
| In Both mode, pinch far apart and vary the distance | Zoom in apps supporting Ctrl + plus or minus |
| Extend thumb and little finger | Send Ctrl + Alt + S if enabled. Assign that shortcut in Skydive first. |

Move one pinch horizontally to change width, vertically to change height, or move both together to reposition. Select **Open Screenshots Folder** in the tray to find saved PNGs. Versions through 2.9.1 saved to Pictures / HandRiot. The screenshot gesture works in all hand settings when enabled. Keep both hands visible. Losing tracking cancels the selection. Protected windows and elevated processes can block capture or input. Tracking performance depends on lighting, camera position and CPU. Use a physical input device as a backup.

## Draw on the screen

Select **Draw** on the bottom-right panel. Aim with an L. Pinch to start a mark. Keep your thumb and index finger together as you move, then separate them clearly to finish.

**Freehand** lets you paint. Hold the end of a straight stroke still for about half a second to make an arrow. Draw a round loop and release near the starting point to snap it into a circle. If the camera briefly loses your fingertips, the pen waits up to 0.2 seconds for the same hand.

**Arrow** pins the arrowhead where you pinch. Release for a quick arrow, turn your wrist in place to rotate it or pull the tail to set the direction and length. To point at the bottom-left corner, pinch there and pull up and right.

**Circle** and **Square** start at the centre. Pinch once to stamp a shape, or keep pinching and move away from the centre to resize it.

**Mouse** lets you click or drag while the marks stay visible. With any tool, aim over a window and move a peace sign to scroll. The marks stay fixed on screen. You can still use the other enabled shortcuts.

Pinch and slide the thickness control from **2 to 32**. You can also drag it with a mouse. Choose lime, pink, cyan or white. The size and colour apply to the next mark and are saved on this computer.

Wave either open hand left, right, left from the wrist. **Clear** lights up during the wave and shows a checkmark when the marks disappear. **Undo** restores them until you draw again or choose **Done**. Otherwise **Undo** removes one mark. A single sweep still changes desktops when enabled. **Fade 5s** makes marks temporary. **Done** clears the screen and closes the tools. Ink stays in memory on the primary display and leaves documents unchanged.

## Build and verify

Use a Windows x64 machine with PowerShell 7, .NET SDK, .NET Framework 4.8 targeting pack, Node 22+, Windows SDK, WebView2 Runtime and Inno Setup 6. Build dependencies require a network connection. The installed hand tracker runs locally using the bundled MediaPipe model. Camera frames, gestures and screenshots are never sent to Fingermouse servers. There is no microphone input or in-app login.

~~~powershell
cd Windows
./prepare.ps1
./Build.ps1
~~~

The Windows workflow installs and removes the generated installer, runs the installed UI with synthetic video in a separate test profile with desktop control disabled, checks gesture logic and verifies unpacked MSIX files. This does not test physical webcams, actual desktop input or Store certification. Run the gesture suite alone with `node --test tests/gestures.mjs`.

## Microsoft Store

[Listing and certification notes](store/Listing.md). A build without all three identity values creates a preflight MSIX for structural checks only. Do not distribute or submit that package. Once the name is reserved in Partner Center, use the exact assigned values for Package/Identity/Name, Package/Identity/Publisher and Package/Properties/PublisherDisplayName.

~~~powershell
./Build.ps1 -Identity $env:STORE_IDENTITY -Publisher $env:STORE_PUBLISHER -PublisherName $env:STORE_PUBLISHER_NAME
~~~

The same three repository variables configure the Windows workflow. Inspect the Store MSIX, test on a Windows PC, run the Windows App Certification Kit and upload the Store package through Partner Center. Keep the fourth version component at zero and increment the third component for each Store update.
