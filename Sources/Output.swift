import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum Output {
    static let skydiveID = "com.openai.sky.dive"
    static var skydiveRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier:skydiveID).isEmpty
    }
    static var skydiveURL:URL? {
        if let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier:skydiveID) {
            return installed
        }
        for id in ["com.openai.codex","com.openai.chat"] {
            guard let chat = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) else { continue }
            let nested = chat.appendingPathComponent("Contents/Resources/Skydive.app")
            if Bundle(url:nested)?.bundleIdentifier == skydiveID { return nested }
        }
        return nil
    }
    static var trusted: Bool { AXIsProcessTrusted() }
    static func settings(_ item: String) {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_" + item) {
            NSWorkspace.shared.open(url)
        }
    }

    static func keyboard(_ action: Action) -> (CGKeyCode, CGEventFlags)? {
        switch action {
        case .space(let n):
            return (CGKeyCode(n > 0 ? kVK_RightArrow : kVK_LeftArrow), [.maskControl, .maskNumericPad, .maskSecondaryFn])
        case .zoom(let n):
            return (CGKeyCode(n > 0 ? kVK_ANSI_Equal : kVK_ANSI_Minus), .maskCommand)
        case .voice: return (CGKeyCode(kVK_Space), .maskControl)
        default: return nil
        }
    }

    // Build the shortcut on a private event source. In particular a Space switch
    // must end with Control up, even when no physical mouse events follow it.
    static func keyPair(_ action:Action) -> (CGEvent,CGEvent)? {
        guard let (key,mods) = keyboard(action) else { return nil }
        let source = CGEventSource(stateID:.privateState)
        source?.localEventsSuppressionInterval = 0
        guard let down = CGEvent(keyboardEventSource:source,virtualKey:key,keyDown:true),
              let up = CGEvent(keyboardEventSource:source,virtualKey:key,keyDown:false) else { return nil }
        down.flags = mods
        switch action {
        case .space, .voice: up.flags = []
        default: up.flags = mods
        }
        return (down,up)
    }

    static func scrollEvent(_ pixels: Int32, at location:CGPoint? = nil) -> CGEvent? {
        let wheel = CGEvent(scrollWheelEvent2Source:nil, units:.pixel, wheelCount:1, wheel1:pixels, wheel2:0, wheel3:0)
        wheel?.flags = []
        if let location { wheel?.location = location }
        wheel?.setIntegerValueField(.scrollWheelEventIsContinuous, value:1)
        return wheel
    }

    // No event tap, microphone, clipboard, Apple Events, or Return key.
    static var canSend:Bool {
        let flags = CGEventSource.flagsState(.hidSystemState)
        return trusted && flags.intersection([.maskControl,.maskCommand,.maskAlternate,.maskShift]).isEmpty &&
               !CGEventSource.buttonState(.hidSystemState,button:.left) &&
               !CGEventSource.buttonState(.hidSystemState,button:.right)
    }
    static func send(_ action: Action, anchor: CGPoint? = nil) {
        guard canSend else { return }
        switch action {
        case .scroll(let pixels): scrollEvent(pixels,at:anchor)?.post(tap:.cghidEventTap)
        case .space, .zoom, .voice:
            if case .voice = action, !skydiveRunning { return }
            guard let (down,up) = keyPair(action) else { return }
            down.post(tap:.cghidEventTap)
            up.post(tap:.cghidEventTap)
        case .move(let pos):
            let screen = CGDisplayBounds(CGMainDisplayID())
            let dest = CGPoint(x:screen.minX + pos.x * (screen.width - 1),
                               y:screen.minY + pos.y * (screen.height - 1))
            CGEvent(mouseEventSource:nil, mouseType:.mouseMoved, mouseCursorPosition:dest, mouseButton:.left)?
                .post(tap:.cghidEventTap)
        // Minimising targets a specific AX window, never a keyboard shortcut.
        case .lock, .minimize: break
        }
    }
}
