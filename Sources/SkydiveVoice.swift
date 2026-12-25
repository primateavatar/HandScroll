import AppKit
import ApplicationServices

// Read the current voice command every time. The user can also change the
// microphone in Skydive, so a local alternating flag would get out of sync.
enum SkydiveVoice:Equatable {
    case show, start, stop

    static func choose(enabled:[String],visible:Bool) -> Self {
        if visible && enabled.contains("Stop Voice") { return .stop }
        if enabled.contains("Start Voice") { return .start }
        return .show
    }

    private static func attribute(_ item:AXUIElement,_ key:String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(item,0.040)
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(item,key as CFString,&value) == .success else { return nil }
        return value
    }
    private static func children(_ item:AXUIElement) -> [AXUIElement] {
        attribute(item,kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    private static func title(_ item:AXUIElement) -> String? {
        attribute(item,kAXTitleAttribute) as? String
    }

    struct Command {
        let action:SkydiveVoice
        let item:AXUIElement?
        func press(for pid:pid_t) -> Bool {
            guard action != .show, let item else { return false }
            var owner:pid_t = 0
            guard AXUIElementGetPid(item,&owner) == .success, owner == pid,
                  SkydiveVoice.title(item) == (action == .stop ? "Stop Voice" : "Start Voice"),
                  SkydiveVoice.attribute(item,kAXEnabledAttribute) as? Bool == true else { return false }
            return AXUIElementPerformAction(item,kAXPressAction as CFString) == .success
        }
    }
    // A background helper may keep a dormant backdrop in its AX window
    // list. Only consider visible Skydive surfaces, never menu-bar icons.
    // Window metadata contains no captured pixels and no titles are used.
    private static func onScreen(_ pid:pid_t) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID)
                as? [[String:Any]] else { return true }
        return windows.contains { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let bounds = window[kCGWindowBounds as String] as? [String:Any],
                  let frame = CGRect(dictionaryRepresentation:bounds as CFDictionary)
            else { return false }
            return frame.width >= 50 && frame.height >= 24
        }
    }
    static func resolve(pid:pid_t, hidden:Bool) -> Command {
        let app = AXUIElementCreateApplication(pid)
        let show = Command(action:.show,item:nil)
        guard let raw = attribute(app,kAXMenuBarAttribute),CFGetTypeID(raw) == AXUIElementGetTypeID(),
              let session = children(raw as! AXUIElement).first(where:{ title($0) == "Session" }),
              let menu = children(session).first else { return show }
        var commands = [String:AXUIElement]()
        for item in children(menu) {
            guard let key = title(item), key == "Start Voice" || key == "Stop Voice",
                  attribute(item,kAXEnabledAttribute) as? Bool == true else { continue }
            commands[key] = item
        }
        let visible = !hidden && onScreen(pid)
        let action = choose(enabled:Array(commands.keys),visible:visible)
        return Command(action:action,item:commands[action == .stop ? "Stop Voice" : "Start Voice"])
    }
}
