import Foundation

struct InteractionFrame {
    var cursor: CursorFrame = CursorFrame(phase:.idle,position:nil)
    var gesture: Feedback?
    var hand: Hand?
    var beganMinimize = false
    var caption: String { gesture?.title ?? cursor.caption }
    var progress: Double { gesture?.progress ?? cursor.progress }
}

// Resolve ownership before producing any events. Only one path can emit per frame.
// Index is always click/drag. The middle finger owns the wheel until released.
struct Interaction {
    private var pointer = Pointer()
    private var gestures = Recognizer()
    private var wheel = Recognizer()
    private var minimize = MinimizeHold()
    // A short stationary middle tap after aiming owns a context click.
    // Any scroll output, loss of tracking or travel permanently cancels the tap.
    private struct Secondary {
        let start:Double
        let palm:Point
        var frames = 0
        var opening:Double?
    }
    private var secondary:Secondary?
    private var scrolling: Hand?
    private var anchor: Point?
    private var scrollSeen = -100.0
    private var zoomSeen = -100.0
    private var blockedUntil = -100.0
    private var lastTime = -100.0
    private var selection: Tracking?
    var busy: Bool { pointer.hasControl || scrolling != nil }
    var minimizing: Bool { minimize.pending }
    var canUseHUD: Bool { pointer.mayGrabHUD && scrolling == nil && !locked && !minimizing }
    var aimed:Point? { pointer.position }
    var controllingHand:Hand? { pointer.active }
    var locked:Bool { gestures.locked }

    mutating func cancel() {
        _ = pointer.cancel()
        secondary = nil; scrolling = nil; anchor = nil
        wheel.resetTracking()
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
    private mutating func scroll(_ hand:Hand, _ t:Double, _ aspect:Double, _ options:Options) -> InteractionFrame {
        scrolling = hand
        scrollSeen = t
        // Use the palm to measure movement. Folding the fingers then cannot drag the page.
        var middle = hand
        middle.grip = hand.palm
        middle.gap = 0
        var feedback = wheel.step([middle],at:t,aspect:aspect,options:options)
        if feedback.action != nil || secondary.map({ t-$0.start > 0.31 || $0.palm.distance(hand.palm) > 0.023 }) == true {
            secondary = nil
        }
        secondary?.frames += 1
        secondary?.opening = nil
        if feedback.action == nil { feedback.title = secondary == nil ? "Scrolling" : "Middle pinch" }
        return InteractionFrame(cursor:CursorFrame(phase:.scrolling,position:anchor),
                                gesture:feedback,hand:hand)
    }

    mutating func step(_ input:[Hand], time t:Double, aspect:Double,
                       tracking:Tracking = Tracking(), options:Options = Options(),
                       profile:Calibration = Calibration(), gain:Double = 1, hold:Double = 0.30,
                       precision:Bool = false, current:Point? = nil, stability:Stability = .balanced, assist:((Point)->AssistedAim)? = nil) -> InteractionFrame {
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
        let canMinimize = options.minimizeEnabled && !locked && t >= blockedUntil &&
            !pointer.isPinching && scrolling == nil && t-zoomSeen >= 0.24 &&
            !hands.contains { $0.canAim(profile) || $0.middlePinch(profile) || $0.victory || $0.pinched() }
        if let hold = minimize.step(input,selected:side,at:t,allowed:canMinimize) {
            _ = pointer.cancel()
            gestures.resetTracking()
            return hold
        }
        let twoPalms = dual && hands.count == 2 && hands.allSatisfy(\.open)
        if locked || (!pointer.isPinching && scrolling == nil && twoPalms) {
            _ = pointer.cancel()
            let feedback = gestures.step(hands,at:t,aspect:aspect,options:options,tracking:tracking)
            return InteractionFrame(gesture:feedback,hand:hands.first)
        }
        if t < blockedUntil { return InteractionFrame() }
        if let old = scrolling {
            let tracked = follow(hands,old)
            if let h = tracked, h.middlePinch(profile,continuing:true) {
                return scroll(h,t,aspect,options)
            }
            if let h = tracked, h.canAim(profile), h.side == old.side, let point = anchor,
               var tap = secondary, tap.frames >= 2, t-tap.start >= 0.06,
               (tap.opening ?? t)-tap.start <= 0.31, t-scrollSeen <= 0.12,
               tap.palm.distance(h.palm) < 0.023 {
                if let opening = tap.opening, t-opening >= 0.020 {
                    secondary = nil; scrolling = nil; anchor = nil
                    wheel.resetTracking(); blockedUntil = t+0.10
                    return InteractionFrame(cursor:CursorFrame(phase:.clicked,position:point,events:[.rightClick(point)]),
                                            gesture:Feedback("Right-click"),hand:h)
                }
                if tap.opening == nil { tap.opening = t }
                secondary = tap
            } else { secondary = nil }
            if t-scrollSeen < 0.095 {
                return InteractionFrame(cursor:CursorFrame(phase:.scrolling,position:anchor))
            }
            secondary = nil; scrolling = nil; anchor = nil; wheel.resetTracking(); blockedUntil = t+0.095
            return InteractionFrame()
        }

        // Two pinches can start zoom before a button has gone down, never during a drag.
        if !pointer.isDown && dual && options.zoom && hands.count == 2 &&
            hands.allSatisfy({ $0.grip != nil && $0.gap < (t-zoomSeen < 0.17 ? profile.release : profile.press) && !$0.middlePinch(profile) }) {
            _ = pointer.cancel()
            zoomSeen = t
            let pair = hands.map { h -> Hand in var p = h; p.gap = 0; return p }
            let feedback = gestures.step(pair,at:t,aspect:aspect,options:options,tracking:tracking)
            return InteractionFrame(gesture:feedback,hand:hands.first)
        }
        if t-zoomSeen < 0.24 { return InteractionFrame() }

        if !pointer.isPinching {
            let candidate: Hand?
            if let owner = pointer.active { candidate = follow(hands,owner) }
            else {
                candidate = hands.filter { $0.middlePinch(profile) && !profile.parked($0,aspect) }.max { $0.scale < $1.scale }
            }
            if let h = candidate, h.middlePinch(profile), anchor != nil || pointer.position != nil || current != nil {
                if options.rightClickEnabled && pointer.position != nil {
                    secondary = Secondary(start:t,palm:h.palm)
                }
                anchor = pointer.position ?? current
                _ = pointer.cancel()
                gestures.resetTracking(); wheel.resetTracking()
                return scroll(h,t,aspect,options)
            }
        }
        let state = pointer.step(hands,time:t,aspect:aspect,side:side,gain:gain,hold:hold,profile:profile,precision:precision,stability:stability,assist:assist)
        if pointer.hasControl || !state.events.isEmpty {
            gestures.resetTracking()
            return InteractionFrame(cursor:state,hand:pointer.active)
        }

        // The gesture recognizer sees only open palms and V signs here. An index
        // pinch arriving without an aim is inert, even if other fingers are raised.
        let signs = hands.filter { ($0.open || $0.victory) && $0.gap > profile.release && !$0.middlePinch(profile) }
        let feedback = gestures.step(signs,at:t,aspect:aspect,options:options,tracking:tracking)
        if signs.isEmpty {
            return InteractionFrame(gesture:Feedback(pointer.isParked ? "Parked" : (hands.isEmpty ? "Ready" : "Extend thumb and index")),hand:hands.first)
        }
        return InteractionFrame(gesture:feedback,hand:gestures.active ?? signs.first)
    }
}
