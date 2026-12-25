# HandScroll 2.0

Open **HandScroll**. A saved calibration and working camera and Accessibility access take you straight to the real mouse. Look for **Mouse on**, then the a hand preview and two slim sliders in the bottom right.

On first use, follow the single action shown. Choose your hand and click **Calibrate** when prompted. Finishing the guide starts the mouse.

Extend your thumb and index in an L. Steer with the centre of your fist. Pinch thumb to index and release to click. Touch thumb to middle finger and move up or down to scroll.

The gear or menu bar icon opens Settings and suspends desktop input. Choose **Done** to return. Use the pause button to stop the camera, then **Resume** to turn it back on. A lock stays in effect until you unlock.

## Minimise the front window

Focus the window you want to put away. With your control hand, raise only your middle finger and hold it upright for **0.48 seconds**. Keep the other fingers curled. Your thumb can rest against your index finger. A countdown briefly replaces the top speed slider. Lower your finger before it finishes to cancel. After a successful hold, relax your hand for half a second to use the gesture again.

The gesture minimises one focused window. Changing focus during the hold cancels it. A full-screen window or an app that does not support minimising stays open. Practice recognises the sign without acting on the desktop. Turn it on or off under **Gestures → Middle finger to minimise window**.

## Start with steady aim

If you already have a calibration, select your usual hand and click **Learn steady aim** in Controls. Keep your elbow supported, extend your index and thumb and hold naturally for 2.5 seconds. You can hold anywhere comfortable. The ring stays still to avoid making you chase a moving target. The new profile keeps your existing reach, click settings and pointer speed. The mouse resumes when the measurement finishes. For a practice target, open the gear and choose **Practice**.

**Auto** estimates shake from an existing calibration until you complete the hold. The hold measures horizontal and vertical movement separately. When each axis has a repeatable rhythm, the filter averages across that interval. Otherwise it uses a short default interval. The measurements include camera noise as well as hand movement. A sustained movement or quick sweep reduces smoothing. **Strong** adds more damping for small movements. **Off** restores the 1.5 pointer filter. Learn again after changing camera position or posture. Completing a new measurement turns Auto on if stabilisation was off.

**Target assist** slows a gentle approach to a supported control. Inside it, the blue ring with four ticks indicates guidance. The pointer can move up to five display points toward the centre. Move away to release. Fast passes, dragging, scrolling and HUD adjustments bypass assistance. A pinch is still required to click. Change this in Controls. It starts on unless an earlier setting disabled it.

The app checks nearby enabled buttons, checkboxes, pop-ups and links using macOS Accessibility. It only checks a small area by the pointer, without reading labels or text. Some apps do not expose usable controls. Practice simulates a target on the mint disc without controlling the desktop.

## Fit the screen to your reach

Open the menu bar icon or the lower-right settings button. Desktop input from HandScroll stops while Settings is open. Choose the hand you want to control the desktop. Left and Right save independent fits. Either accepts either hand. Both adds two-hand zoom and lock.

Select **Calibrate** or **Recalibrate**. Rest your elbow and show a relaxed hand, then extend your thumb and index in an L above a loose fist. Hold it at your natural centre. The white dot follows the centre of your fist on a live mirrored view.

**Set your reach** with a rectangle that stays on your side of the desk. Drag inside it to move it, drag any corner to resize, or use Tilt to match the angle of your arm. You can also move the dot over the middle or a corner and pinch to pull that handle. Choose the largest comfortable area you can repeat with your wrist in view. Tiny boxes magnify shake.

**Start trace** or hold the dot over the top left for just over a second. Follow the ring clockwise twice. Keep your L shape and steer with your fist. The ring waits if you fall behind. An orange edge means the app needs another pass on that side. Choose **Retry edge** if needed, or **Edit box** to adjust the rectangle and start both laps again. The app uses repeated measurements to fit the four edges and reserves a little travel at the extremes.

**Calibrate your click** by bringing the dot to the centre and holding a thumb-to-index pinch. Open into an L again. Steer the dot to each of nine targets and hold until the ring fills. Each measurement makes a small local correction.

After all nine targets, hold your usual aiming pose for 2.5 seconds to measure movement, or select **Save reach only**. Finishing full calibration resets sensitivity to 1.0×. Cancel preserves the last saved fit. This version reads 1.4 and 1.5 profiles and keeps new profiles separately on your Mac. If the camera struggles to identify left or right, choose Either and show just the hand you want to calibrate.

You can test clicks and drags under **Practice**. Choose **Done** to return.

## Bottom-right controls

The hand view draws the joints detected on your Mac. Mint indicates a tracked hand, grey an unselected hand and amber the minimise gesture. Click the minus to fold the preview away. The hand button on the pointer speed slider restores it. This preference survives a restart.

The mint upper track sets pointer speed. The blue lower track sets scroll speed. Aim at a track with either hand until the outline appears, pinch thumb to index, move sideways and release to save. The hand that starts the adjustment owns it. Tracking loss cancels the change. The real mouse can drag both controls too.

When one hand is selected, the other hand can still adjust these sliders. An uncalibrated opposite hand uses a reflected copy of the calibrated range. A small visual cue appears near the sliders without sending pointer events. For a better fit, calibrate that hand separately and return to your preferred control hand. The top-right button pauses the camera. The lower one opens Settings.

## Gesture guide

| Action | Gesture |
| --- | --- |
| Steer | Keep thumb and index extended, with the other fingers folded. Move the fist. |
| Click | Pinch thumb to index, then release. Steering continues until contact. A click can use the last steady position just before the pinch. |
| Drag | Hold the pinch until the amber ring fills, then move. Separate fingers to drop. |
| Park | Curl your index with thumb away. Relax briefly, reposition in view and re-extend within about two seconds to resume from the same spot. |
| Right-click | Aim first, tap thumb to middle finger for less than 0.31 seconds, then return to aim. A scroll, tracking loss or a longer hold cancels the click. |
| Scroll | Aim at a window. Touch thumb to middle finger with index extended and move up or down. |
| Minimise | Hold only your middle finger up for 0.48 seconds. Lower it to reset. |
| Skydive | Focus a text field. Hold a V sign for 0.72 seconds. Lower the hand before repeating. Skydive must be running and set to Control–Space. HandScroll does not submit text. |
| Switch desktops | Swipe an open palm horizontally. Control and arrow shortcuts must be enabled and another desktop must be available. |
| Zoom | In Both, pinch both hands at the same time before starting a drag. Spread or close them. Zoom uses Command plus or minus in the focused app. Optional one-hand zoom uses a sideways middle pinch. |
| Lock | In Both, hold two open palms still for a second. Lower and repeat to unlock. Lock is also available in Settings. |

Pointer smoothing responds to movement speed and direction. Small changes in finger spacing no longer pause steering. Precision in Gestures further reduces speed near the centre.

## Permissions

Allow **HandScroll** in Camera and Accessibility. Use one copy of the app. The previous prototype was called HandScrollMouse. Quit that copy before starting this one. An existing numerical calibration is imported on first launch when available. If a permission points to an obsolete build, use Show app in Finder and reselect the installed app in Privacy & Security. HandScroll rechecks automatically.

Camera frames stay on your Mac. Calibration uses a temporary mirrored preview. The live monitor draws only hand joints. Settings and numerical calibration measurements persist locally. Accessibility enables pointer events, shortcuts, checking nearby controls for target assistance and minimising the focused window. HandScroll does not read the contents of that window.
