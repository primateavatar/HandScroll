import Foundation

// Ignore only input captured during a Space switch. A shortcut at the last
// desktop may do nothing, so neither a system notification nor a physical
// mouse move is required to resume. Times are on the camera's monotonic clock.
struct SpaceTransition {
    private var resumeAfter = -Double.infinity
    mutating func sent(at t:Double) { resumeAfter = t + 0.32 }
    mutating func arrived(at t:Double) { resumeAfter = t + 0.075 }
    func canControl(frameTime t:Double) -> Bool { t >= resumeAfter }
}

struct InteractionFrame {
    var cursor: CursorFrame = CursorFrame(phase:.idle,position:nil)
    var gesture: Feedback?
    var hand: Hand?
    var beganMinimize = false
    var caption: String { gesture?.title ?? cursor.caption }
    var progress: Double { gesture?.progress ?? cursor.progress }
}

// Resolve ownership before producing any events. Only one path can emit per frame.
// Index pinches click or drag. Only a peace sign can start page scrolling.
struct Interaction {
    private var pointer = Pointer()
    private var gestures = Recognizer()
    private var pinchZoom = Recognizer()
    private var page: PeaceScroll?
    var scrollingPage:Bool { page != nil }
    func ownsZoom(at t:Double) -> Bool { t-zoomSeen < 0.24 }
    private var minimize = MinimizeHold()
    // A short stationary middle tap after aiming owns a context click.
    // Zoom, loss of tracking or travel permanently cancels the tap.
    private struct Secondary {
        let start:Double
        let palm:Point
        var frames = 0
        var opening:Double?
    }
    private var secondary:Secondary?

    // Only an established aim or a drag from this hand can arm the shortcut.
    // A recent drop takes precedence while the hand stays at the selection.
    private struct ClickTarget {
        let point:Point
        let hand:Hand
        let expires:Double
        let preserve:Bool
    }
    private struct RaisedClick {
        let target:ClickTarget
        let hand:Hand
        let start:Double
        var samples = 1
    }
    private var target:ClickTarget?
    private var raised:RaisedClick?
    private var middleHand: Hand?
    private var anchor: Point?
    private var middleSeen = -100.0
    private var zoomSeen = -100.0
    private var blockedUntil = -100.0
    private var lastTime = -100.0
    private var selection: Tracking?
    var busy: Bool { pointer.hasControl || pointer.awaitingRepeat || page != nil || middleHand != nil || raised != nil }
    var minimizing: Bool { minimize.pending }
    // A second pinch can complete the screenshot chord during a pending
    // click. A real mouse-down or active scroll must keep ownership.
    var canStartShot: Bool { !pointer.isDown && page == nil && !locked && !minimizing }
    var canUseHUD: Bool { pointer.mayGrabHUD && raised == nil && page == nil && middleHand == nil && !locked && !minimizing }
    var aimed:Point? { pointer.position }
    var controllingHand:Hand? { pointer.active ?? raised?.hand ?? page?.hand }
    var locked:Bool { gestures.locked }

    mutating func cancel() {
        _ = pointer.cancel()
        secondary = nil; middleHand = nil; anchor = nil; page = nil
        target = nil; raised = nil
        pinchZoom.resetTracking()
        gestures.resetTracking()
        minimize.cancel()
        zoomSeen = -100; lastTime = -100; blockedUntil = -100
    }
    mutating func lock(_ value:Bool) {
        cancel()
        gestures.setLocked(value)
    }

    private func same(_ h:Hand, _ old:Hand) -> Bool {
        if let a = old.side, let b = h.side, a != b { return false }
        return h.palm.distance(old.palm) < min(0.21,max(0.105,old.scale*1.05))
    }
    private func follow(_ hands:[Hand], _ old:Hand) -> Hand? {
        let matches = hands.filter { same($0,old) }.sorted { $0.palm.distance(old.palm) < $1.palm.distance(old.palm) }
        if matches.count > 1 && matches[1].palm.distance(old.palm) - matches[0].palm.distance(old.palm) < 0.025 { return nil }
        return matches.first
    }
    private mutating func raisedClick(_ hands:[Hand], _ t:Double, _ profile:Calibration) -> InteractionFrame? {
        if var pending = raised {
            guard let h = follow(hands,pending.hand), h.side == pending.hand.side,
                  h.raisedPinch(profile,continuing:true),
                  h.palm.distance(pending.hand.palm) < 0.055, t-pending.start <= 0.32 else {
                raised = nil
                // An isolated noisy frame must not drop a drag.
                return pointer.isDown ? nil : InteractionFrame()
            }
            pending.samples += 1
            let p = pending.target.point
            let duration = t - pending.start
            // Confirm the lifted fingers before releasing a held button. Put
            // left-up and right-down on distinct frames for text selection.
            let release = pointer.isDown ? pointer.cancel().events : []
            if duration >= 0.085 && pending.samples >= 3 {
                raised = nil
                blockedUntil = t+0.10
                return InteractionFrame(cursor:CursorFrame(phase:.clicked,position:p,events:[.rightClick(p)]),
                                        gesture:Feedback("Right-click"),hand:h)
            }
            raised = pending
            return InteractionFrame(cursor:CursorFrame(phase:.pinching,position:p,events:release,progress:min(1,duration/0.085)),hand:h)
        }
        guard let focus = target else { return nil }
        guard t <= focus.expires, let h = follow(hands,focus.hand), h.side == focus.hand.side,
              h.palm.distance(focus.hand.palm) < (focus.preserve && h.canAim(profile) ? 0.024 : 0.065) else {
            target = nil
            return nil
        }
        guard h.raisedPinch(profile) else { return nil }
        // Consume a pending tap so it cannot erase the highlighted text.
        if !pointer.isDown { _ = pointer.cancel() }
        gestures.resetTracking()
        raised = RaisedClick(target:focus,hand:h,start:t)
        target = nil
        return InteractionFrame(cursor:CursorFrame(phase:.pinching,position:focus.point),hand:h)
    }

    private mutating func middleContact(_ hand:Hand, _ t:Double, _ aspect:Double, _ options:Options) -> InteractionFrame {
        middleHand = hand
        middleSeen = t
        // Measure optional lateral zoom from the palm, independent of finger curl.
        var middle = hand
        middle.grip = hand.palm
        middle.gap = 0
        var feedback = options.zoom && options.horizontalZoom
            ? pinchZoom.step([middle],at:t,aspect:aspect,options:options) : Feedback("Middle pinch")
        if feedback.action != nil || secondary.map({ t-$0.start > 0.31 || $0.palm.distance(hand.palm) > 0.023 }) == true {
            secondary = nil
        }
        secondary?.frames += 1
        secondary?.opening = nil
        if feedback.action == nil { feedback.title = secondary == nil ? "Ready" : "Middle tap" }
        return InteractionFrame(cursor:CursorFrame(phase:.idle,position:anchor),
                                gesture:feedback,hand:hand)
    }

    mutating func step(_ input:[Hand], time t:Double, aspect:Double,
                       tracking:Tracking = Tracking(), options:Options = Options(),
                       profile:Calibration = Calibration(), gain:Double = 1, hold:Double = 0.30,
                       precision:Bool = false, current:Point? = nil, stability:Stability = .balanced, assist:((Point)->AssistedAim)? = nil,
                       annotating:Bool = false) -> InteractionFrame {
        guard aspect.isFinite, aspect > 0, t.isFinite, profile.valid else {
            let release = pointer.cancel(); cancel()
            return InteractionFrame(cursor:release)
        }
        if t-lastTime > 0.22 || t <= lastTime || selection != tracking {
            let release = pointer.cancel()
            cancel()
            selection = tracking
            if !release.events.isEmpty { return InteractionFrame(cursor:release) }
        }
        lastTime = t
        let dual = tracking.mode == .both
        let side = dual ? nil : tracking.side
        // A thumb folded across the index can look like a click or half of a
        // two-hand zoom. Keep this pose out of those paths even when disabled.
        let hands = input.filter { !$0.middleRaised && (side == nil || $0.side == side) }
        let canMinimize = options.minimizeEnabled && raised == nil && !locked && t >= blockedUntil &&
            !pointer.isPinching && middleHand == nil && page == nil && t-zoomSeen >= 0.24 &&
            !hands.contains { $0.canAim(profile) || $0.middlePinch(profile) || $0.victory || $0.surfer || $0.pinched() }
        if let hold = minimize.step(input,selected:side,at:t,allowed:canMinimize) {
            _ = pointer.cancel()
            gestures.resetTracking()
            target = nil
            return hold
        }
        let twoPalms = dual && hands.count == 2 && hands.allSatisfy(\.open)
        if locked || (!pointer.isPinching && middleHand == nil && twoPalms) {
            page = nil
            target = nil; raised = nil
            _ = pointer.cancel()
            let feedback = gestures.step(hands,at:t,aspect:aspect,options:options,tracking:tracking)
            return InteractionFrame(gesture:feedback,hand:hands.first)
        }
        if t < blockedUntil { return InteractionFrame() }

        // A V takes the existing aim on its first frame. Only the original
        // hand can move the page. A second hand cannot steer or inherit it.
        if let old = page?.hand {
            let tracked = follow(hands,old)
            let peace = tracked.flatMap { $0.victory ? $0 : nil }
            let brake = peace == nil && (hands.contains {
                $0.canAim(profile) || $0.open || $0.surfer || $0.victory ||
                $0.pinched() || $0.middlePinch(profile)
            } || input.contains { $0.middleRaised && (side == nil || $0.side == side) })
            if !brake, let result = page?.step(peace,at:t,options:options) { return result }
            page = nil
        }
        if !pointer.isDown, raised == nil, t-zoomSeen >= 0.24 {
            let candidate:Hand?
            if let owner = pointer.active ?? middleHand { candidate = follow(hands,owner) }
            else { candidate = hands.filter { $0.victory }.max { $0.scale < $1.scale } }
            let focus = annotating ? current ?? pointer.position : pointer.position ?? anchor ?? current
            if let h = candidate, h.victory, let focus {
                _ = pointer.cancel()
                target = nil; secondary = nil; middleHand = nil; anchor = nil
                gestures.resetTracking(); pinchZoom.resetTracking()
                page = PeaceScroll(h,at:t,anchor:focus,options:options)
                return InteractionFrame(cursor:CursorFrame(phase:.scrolling,position:focus),
                                        gesture:Feedback("Scrolling"),hand:h)
            }
        }
        if let old = middleHand {
            let tracked = follow(hands,old)
            if let h = tracked, h.middlePinch(profile,continuing:true) {
                return middleContact(h,t,aspect,options)
            }
            if let h = tracked, h.canAim(profile), h.side == old.side, let point = anchor,
               var tap = secondary, tap.frames >= 2, t-tap.start >= 0.06,
               (tap.opening ?? t)-tap.start <= 0.31, t-middleSeen <= 0.12,
               tap.palm.distance(h.palm) < 0.023 {
                if let opening = tap.opening, t-opening >= 0.020 {
                    secondary = nil; middleHand = nil; anchor = nil
                    pinchZoom.resetTracking(); blockedUntil = t+0.10
                    return InteractionFrame(cursor:CursorFrame(phase:.clicked,position:point,events:[.rightClick(point)]),
                                            gesture:Feedback("Right-click"),hand:h)
                }
                if tap.opening == nil { tap.opening = t }
                secondary = tap
            } else { secondary = nil }
            if t-middleSeen < 0.095 {
                return InteractionFrame(cursor:CursorFrame(phase:.idle,position:anchor))
            }
            secondary = nil; middleHand = nil; anchor = nil; pinchZoom.resetTracking(); blockedUntil = t+0.095
            return InteractionFrame()
        }

        // Two pinches can start zoom before a button has gone down, never during a drag.
        if !pointer.isDown && dual && options.zoom && hands.count == 2 &&
            hands.allSatisfy({ !$0.victory && !$0.surfer && $0.grip != nil && $0.gap < (t-zoomSeen < 0.17 ? profile.release : profile.press) && !$0.middlePinch(profile) }) {
            _ = pointer.cancel()
            target = nil; raised = nil
            zoomSeen = t
            let pair = hands.map { h -> Hand in var p = h; p.gap = 0; return p }
            let feedback = gestures.step(pair,at:t,aspect:aspect,options:options,tracking:tracking)
            return InteractionFrame(gesture:feedback,hand:hands.first)
        }
        if t-zoomSeen < 0.24 { return InteractionFrame() }
        if let shortcut = raisedClick(hands,t,profile) { return shortcut }

        if !pointer.isPinching {
            let candidate: Hand?
            if let owner = pointer.active { candidate = follow(hands,owner) }
            else {
                candidate = hands.filter { $0.middlePinch(profile) && !profile.parked($0,aspect) }.max { $0.scale < $1.scale }
            }
            if let h = candidate, h.middlePinch(profile),
               (options.rightClickEnabled && pointer.position != nil) || (options.zoom && options.horizontalZoom) {
                if options.rightClickEnabled && pointer.position != nil {
                    secondary = Secondary(start:t,palm:h.palm)
                }
                target = nil
                anchor = pointer.position ?? current
                _ = pointer.cancel()
                gestures.resetTracking(); pinchZoom.resetTracking()
                return middleContact(h,t,aspect,options)
            }
        }
        // Folding into the surfer sign must not release a pending left tap.
        // A held drag still owns its button until it is physically released.
        if !pointer.isDown, let owner = pointer.active, follow(hands,owner)?.surfer == true {
            _ = pointer.cancel()
            target = nil
        }
        // The pen owns all ordinary index pinches, including unmatched
        // contacts after loss of tracking. No virtual click may be armed.
        if annotating && hands.contains(where:{ $0.gap < profile.press }) {
            _ = pointer.cancel(); target = nil
            return InteractionFrame()
        }
        let owner = pointer.active
        let state = pointer.step(hands,time:t,aspect:aspect,side:side,gain:gain,hold:hold,profile:profile,precision:precision,stability:stability,assist:assist)
        if (state.phase == .dropped || state.phase == .clicked), let p = state.position, let h = owner {
            // A right-click can follow either a drag selection or a word
            // selected with a double-pinch. Keep its original anchor.
            target = ClickTarget(point:p,hand:h,expires:t+1.25,preserve:true)
        } else if state.phase == .idle && !state.events.isEmpty {
            target = nil
        } else if let h = pointer.active, let p = state.position,
                  state.phase == .dragging || (target?.preserve != true &&
                  ((state.phase == .aiming && h.canAim(profile)) || state.phase == .pinching)) {
            target = ClickTarget(point:p,hand:h,expires:t+0.30,preserve:false)
        }
        if pointer.hasControl || (pointer.awaitingRepeat && state.position != nil) || !state.events.isEmpty {
            gestures.resetTracking()
            if case .secondClick = state.events.last {
                return InteractionFrame(cursor:state,gesture:Feedback("Double-click"),hand:owner)
            }
            return InteractionFrame(cursor:state,hand:pointer.active)
        }

        // Only open palms and surfer signs go to the shortcut recognizer. An index
        // pinch arriving without an aim is inert, even if other fingers are raised.
        let signs = hands.filter { $0.surfer || ($0.open && $0.gap > profile.release && !$0.middlePinch(profile)) }
        let feedback = gestures.step(signs,at:t,aspect:aspect,options:options,tracking:tracking)
        if feedback.action != nil { target = nil }
        if signs.isEmpty {
            return InteractionFrame(gesture:Feedback(pointer.isParked ? "Parked" : (hands.isEmpty ? "Ready" : "Extend thumb and index")),hand:hands.first)
        }
        return InteractionFrame(gesture:feedback,hand:gestures.active ?? signs.first)
    }
}
