import AppKit
import ApplicationServices

// A completed hold stays latched across a dropped frame, a pause, and a
// hand-selection change. Require observed release before another window can go.
struct MinimizeHold {
    // A fifth of a second at normal camera rates. Require four positive
    // observations even on slow cameras, and never credit a missing frame.
    static let duration = 0.20
    static var durationLabel: String { String(format: "%.1fs", duration) }
    private struct Start {
        let palm: Point
        let scale: Double
        let side: Side?
        var frames = 1
        var lastSeen:Double
        var interrupted = false
        var observed:Double = 0
    }
    private var start: Start?
    private var latched = false
    private var loweredSince: Double?
    var pending: Bool { start != nil }

    mutating func cancel() {
        start = nil
        loweredSince = nil
    }

    mutating func step(_ visible:[Hand], selected:Side?, at t:Double, allowed:Bool) -> InteractionFrame? {
        if latched {
            if visible.contains(where: \.middleRaised) {
                loweredSince = nil
            } else if let since = loweredSince {
                if t - since >= 0.40 { latched = false; loweredSince = nil }
            } else { loweredSince = t }
        }
        guard allowed else { start = nil; return nil }
        let signs = visible.filter { $0.middleRaised && (selected == nil || $0.side == selected) }
        // A dropped frame can pause the ring, but never complete it.
        if signs.isEmpty, let mark = start, t-mark.lastSeen <= 0.10,
           visible.allSatisfy({ !$0.open && !$0.victory && !$0.pointing && !$0.middleRaised &&
               $0.side == mark.side && $0.palm.distance(mark.palm) < mark.scale*0.48 }) {
            start?.interrupted = true
            return InteractionFrame(gesture:Feedback("Hold to minimise",progress:mark.observed/Self.duration))
        }
        guard signs.count == 1, let hand = signs.first else { start = nil; return nil }
        if latched { return InteractionFrame(gesture:Feedback("Lower your hand"),hand:hand) }
        guard var mark = start, hand.side == mark.side, t > mark.lastSeen, t - mark.lastSeen <= 0.135,
              hand.palm.distance(mark.palm) < min(0.135,mark.scale * 0.65),
              (0.66...1.48).contains(hand.scale / mark.scale) else {
            start = Start(palm:hand.palm,scale:hand.scale,side:hand.side,lastSeen:t)
            return InteractionFrame(gesture:Feedback("Hold to minimise"),hand:hand,beganMinimize:true)
        }
        if !mark.interrupted { mark.observed += min(0.068,t - mark.lastSeen) }
        mark.interrupted = false
        mark.lastSeen = t
        mark.frames += 1
        start = mark
        let fraction = min(1,(mark.observed + 1e-8)/Self.duration)
        if fraction >= 1, mark.frames >= 4 {
            start = nil
            latched = true
            return InteractionFrame(gesture:Feedback("Minimise window",.minimize),hand:hand)
        }
        return InteractionFrame(gesture:Feedback("Hold to minimise",progress:fraction),hand:hand)
    }
}

// Capture once at the start of the hold. Never act on a newly focused window,
// even when it belongs to the same application. Tests supply in-memory targets.
struct WindowMinimizer<Target: Equatable> {
    private let focused: () -> Target?
    private let minimize: (Target) -> Bool
    private var target: Target?

    init(focused: @escaping () -> Target?, minimize: @escaping (Target) -> Bool) {
        self.focused = focused
        self.minimize = minimize
    }
    mutating func cancel() { target = nil }
    mutating func update(_ frame:InteractionFrame, pending:Bool, live:Bool) -> String? {
        let commit = frame.gesture?.action == .minimize
        guard live else {
            cancel()
            return commit ? "Minimise detected" : nil
        }
        if commit {
            defer { cancel() }
            guard let target else { return "No window available" }
            guard focused() == target else { return "Window changed" }
            return minimize(target) ? "Minimised" : "Can't minimise"
        }
        if pending {
            if frame.beganMinimize { target = focused() }
        } else { cancel() }
        return nil
    }
}

struct FocusedWindow: Equatable {
    private let pid: pid_t
    private let window: AXUIElement
    static func == (lhs:Self,rhs:Self) -> Bool {
        lhs.pid == rhs.pid && CFEqual(lhs.window,rhs.window)
    }

    // Read identity and window state only. No titles, contents or global keys.
    static func current() -> Self? {
        guard Output.trusted, let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular, app.processIdentifier != getpid(),
              app.bundleIdentifier != "local.rexmachina.HandScrollDock" else { return nil }
        let pid = app.processIdentifier
        let process = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(process,0.05)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(process,kAXFocusedWindowAttribute as CFString,&value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let window = value as! AXUIElement
        var owner: pid_t = 0
        guard AXUIElementGetPid(window,&owner) == .success, owner == pid else { return nil }
        return Self(pid:pid,window:window)
    }

    func minimize() -> Bool {
        AXUIElementSetMessagingTimeout(window,0.08)
        func flag(_ name:String) -> Bool? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window,name as CFString,&value) == .success else { return nil }
            return value as? Bool
        }
        let key = kAXMinimizedAttribute as CFString
        var writable: DarwinBoolean = false
        guard flag(kAXMinimizedAttribute) == false, flag("AXFullScreen") != true,
              AXUIElementIsAttributeSettable(window,key,&writable) == .success, writable.boolValue,
              Output.trusted, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        return AXUIElementSetAttributeValue(window,key,kCFBooleanTrue) == .success
    }
}
