import Foundation

// Ink uses display points, with (0,0) in the top left. No system input is
// emitted by the drawing state machine, even when the controlling hand changes.
enum InkEvent: Equatable {
    case hover(Point), begin(Point), move(Point), hold, lift, lost
}

struct InkTracker {
    // Keep the stroke owned through brief motion blur. Never move the tip
    // on an unconfirmed reading or extend the deadline with missing frames.
    static let grace = 0.20
    private var previous:Hand?
    private var last = -100.0
    private var opening:Double?
    private var aimTime = -100.0
    private var aim:Point?
    private var anchor:Point?
    private var start:Point?
    private var tightest = 1.0
    private var pinchScale = 0.0
    private var rearm:Double?
    private var initialAngle:Double?
    private(set) var rotation = 0.0
    private var filter = SteadyFilter()
    mutating func step(_ hands:[Hand],time t:Double,aspect:Double,size:Point,side:Side?,profiles:Profiles,
                       gain:Double,precision:Bool,stability:Stability,onControl:Bool = false) -> InkEvent {
        let dt = t-last
        if dt <= 0 || dt > Self.grace { self = InkTracker() }
        let writing = anchor != nil && !onControl
        let h:Hand
        if let old = previous {
            // A fast stroke covers more ground between frames than aiming.
            // Keep the original hand and calibration if the label is missing.
            let reach = min(0.23,max(0.12,old.scale))
            let radius = writing ? min(0.44,reach+3.4*dt) : reach
            let owner = old.side ?? side
            let close = hands.filter {
                (owner == nil || $0.side == owner || (writing && $0.side == nil && hands.count == 1)) &&
                $0.palm.distance(old.palm) < radius && $0.gap.isFinite && $0.grip != nil
            }
            guard close.count == 1 else {
                opening = nil
                if writing { return .hold }
                self = InkTracker(); return .lost
            }
            var next = close[0]
            if next.side == nil { next.side = owner }
            h = next
        } else {
            let aiming = hands.filter {
                (side == nil || $0.side == side) && $0.canAim(profiles.forHand($0.side))
            }
            guard let first = aiming
                .max(by:{ $0.scale < $1.scale }) else { return .lost }
            h = first
        }
        previous = h; last = t
        let fit = profiles.forHand(h.side)
        let mapped = fit.map(h.palm,aspect,gain:gain,precision:precision)
        let noise = fit.steadiness ?? SteadyProfile.estimate(fit.noise)
        func point(_ p:Point) -> Point { Point(p.x*(size.x-1),p.y*(size.y-1)) }
        let angle:Double? = {
            guard let wrist = h.joints[.wrist], let base = h.joints[.middleBase],
                  wrist.distance(base) > h.scale*0.55 else { return nil }
            return atan2(wrist.y-base.y,base.x-wrist.x)
        }()
        if let origin = anchor, let grip = start {
            // Closing and opening need different thresholds. An oblique pinch
            // can look slightly open even while the fingertips are touching.
            // Tilting the hand shortens the projected palm. Limit how much
            // that alone can inflate the gap relative to the original pinch.
            let gap = h.gap * min(1,max(0.74,h.scale/max(0.001,pinchScale)))
            tightest = min(tightest,gap)
            let base = max(fit.closedGap,tightest)
            let lift = min(fit.release-0.025,max(fit.press+0.055,base+0.205))
            let clear = h.open || h.victory || h.surfer || h.middleRaised ||
                (h.pointing && gap >= max(0.65,fit.release))
            if clear || gap >= lift {
                if !clear {
                    guard let began = opening else { opening = t; return .hold }
                    if t-began < 0.024 { return .hold }
                }
                anchor = nil; start = nil; initialAngle = nil
                opening = nil; rearm = min(fit.press,base+0.115)
                aimTime = t; filter = SteadyFilter()
                return .lift
            }
            opening = nil
            if let angle, let initialAngle {
                let delta = angle-initialAngle
                rotation = atan2(sin(delta),cos(delta))
            }
            let target = (origin + (mapped-grip)).unit
            let next = filter.update(target,at:t,profile:noise,gain:gain,mode:stability,precision:precision)
            aim = next
            return .move(point(next))
        }
        if h.open || h.victory || h.surfer || h.middleRaised || h.threeRaised || h.middlePinch(fit) {
            self = InkTracker(); return .lost
        }
        if h.gap < (rearm ?? fit.press), let p = aim, t-aimTime < 0.22, h.grip != nil, h.pinchReachable,
           !h.middleRaised, !h.surfer, !h.victory, !h.threeRaised {
            // Start at the last visible tip, before the hand flexed to pinch.
            anchor = p; start = mapped; filter = SteadyFilter()
            initialAngle = angle; rotation = 0; tightest = h.gap; pinchScale = h.scale; rearm = nil
            return .begin(point(p))
        }
        if h.canAim(fit) || (rearm != nil && (h.pointing || h.fist || h.pinchReachable) && h.grip != nil) {
            if h.canAim(fit) { rearm = nil }
            else if h.gap >= fit.press+0.045 { rearm = fit.press }
            let p = filter.update(mapped,at:t,profile:noise,gain:gain,mode:stability,precision:precision)
            aim = p; aimTime = t
            return .hover(point(p))
        }
        if let p = aim, t-aimTime < 0.22 { return .hover(point(p)) }
        self = InkTracker()
        return .lost
    }
}

struct InkStyle: Equatable {
    var width = 8
    var color = 0
    static let palette = [0xCEFF39, 0xFF4388, 0x2BEAFF, 0xFFFFFF]
    static func thickness(_ f:Double) -> Int { 2 + Int((30*min(1,max(0,f))).rounded()) }
}

enum InkMode:Int, CaseIterable {
    case pen, arrow, circle, square, mouse
}

enum InkShape: Equatable {
    case free, arrow, circle(Point, Double), square(Point, Double)
}

struct InkStroke {
    var style:InkStyle
    private(set) var points:[Point]
    private(set) var shape:InkShape = .free
    private var stationary:Point
    private var stillSince:Double
    private var length = 0.0
    var finished:Double?
    private let mode:InkMode
    private var direction = Point(0,0)
    private var adjusting = false
    init(_ p:Point,_ style:InkStyle,_ time:Double,mode:InkMode = .pen,display:Point = Point(0,0)) {
        self.style = style; points = [p]; stationary = p; stillSince = time
        self.mode = mode
        switch mode {
        case .arrow:
            // A tap puts the head on the target, with room for the tail.
            direction = Point(p.x < display.x/2 ? 80 : -80,p.y < display.y/2 ? 64 : -64)
            points = [p+direction,p]; shape = .arrow
        case .circle: shape = .circle(p,48)
        case .square: shape = .square(p,48)
        case .pen,.mouse: break
        }
    }
    mutating func move(_ p:Point,_ t:Double,rotation:Double = 0) {
        if mode != .pen {
            let delta = p-stationary, d = stationary.distance(p)
            if d > 18 { adjusting = true }
            switch mode {
            case .arrow:
                if adjusting {
                    if d > 1 { points[0] = stationary + delta*(max(d,36,Double(style.width)*3)/d) }
                } else {
                    let a = abs(rotation) < 0.10 ? 0 : rotation
                    points[0] = stationary + Point(direction.x*cos(a)-direction.y*sin(a),
                                                   direction.x*sin(a)+direction.y*cos(a))
                }
            case .circle: if adjusting { shape = .circle(stationary,max(10,d)) }
            case .square: if adjusting { shape = .square(stationary,max(10,abs(delta.x),abs(delta.y))) }
            default: break
            }
            return
        }
        if stationary.distance(p) > max(9,Double(style.width)*0.6) {
            stationary = p; stillSince = t; shape = .free
        }
        let step = points.last!.distance(p)
        if step >= 1.1 {
            length += step
            if points.count >= 4096 { points = points.enumerated().compactMap { $0.offset % 2 == 0 ? $0.element : nil } }
            points.append(p)
        }
        guard t-stillSince >= 0.42, shape == .free else { return }
        let a = points[0], delta = p-a, distance = a.distance(p)
        if distance >= max(62,Double(style.width)*3), length < distance*1.32,
           points.allSatisfy({ abs(($0-a).cross(delta))/distance < max(12,distance*0.085) }) {
            shape = .arrow
        }
    }
    mutating func finish(_ t:Double, snap:Bool = true) {
        finished = t
        guard snap, shape == .free, points.count >= 7 else { return }
        let x = points.map(\.x), y = points.map(\.y)
        let a = (x.max()!-x.min()!)/2, b = (y.max()!-y.min()!)/2
        let center = Point(x.min()!+a,y.min()!+b), radius = (a+b)/2
        guard radius >= 16, min(a,b) >= max(a,b)*0.64, length >= radius*4.65, length <= radius*8.2 else { return }
        // Sample equal distances along the line so a pause or a burst of
        // frames at one edge cannot dominate the fit. Test roundness after
        // correcting modest horizontal or vertical stretch from the camera.
        func unit(_ p:Point) -> Point { Point((p.x-center.x)/a,(p.y-center.y)/b) }
        guard unit(points[0]).distance(unit(points.last!)) <= 1.03 else { return }
        var samples = [unit(points[0])]
        var edge = 1, walked = 0.0
        let count = 48
        for i in 1...count {
            let at = length*Double(i)/Double(count)
            while edge < points.count-1 {
                let d = points[edge-1].distance(points[edge])
                if walked+d >= at { break }
                walked += d; edge += 1
            }
            let p = points[edge-1], q = points[edge]
            samples.append(unit(p.toward(q,min(1,(at-walked)/max(0.001,p.distance(q))))))
        }
        func angle(_ u:Point,_ v:Point) -> Double { atan2(u.cross(v),u.x*v.x+u.y*v.y) }
        var turn = 0.0, sweep = 0.0, error = 0.0, corners = 0, lastCorner = -4
        for i in 1...count {
            let p = samples[i], step = angle(samples[i-1],p)
            turn += step; sweep += abs(step)
            let deviation = hypot(p.x,p.y)-1
            error += deviation*deviation
            if i >= 2, i <= count-2, i-lastCorner >= 3,
               abs(angle(p-samples[i-2],samples[i+2]-p)) > 1.19 {
                lastCorner = i; corners += 1
            }
        }
        // A nearly closed, single lap can be a little short or overshoot.
        // Leave corners, zigzags, open arcs and multiple laps as freehand.
        if (5.20...7.38).contains(abs(turn)), sweep-abs(turn) < 1.0,
           error/Double(count) < 0.14*0.14, corners < 2 {
            shape = .circle(center,radius)
        }
    }
    func opacity(at t:Double,fade:Bool) -> Double {
        guard fade, let finished else { return 1 }
        return min(1,max(0,(finished+5-t)/0.8))
    }
}

// Positions are shared with the native SwiftUI controls. A pinch is owned
// from contact to release, even if a stroke crosses the palette.
enum InkTool: Equatable {
    case size, color(Int), fade, undo, clear, done, blank, mode(InkMode)
    static let width = 300.0, height = 170.0
    static func hit(_ p:Point) -> InkTool? {
        guard p.x >= 0, p.x <= width, p.y >= 0, p.y <= height else { return nil }
        if p.y < 44 { return p.x >= 44 && p.x <= 255 ? .size : .blank }
        if p.y < 84 { return p.x < 176 ? .color(min(3,Int(p.x/44))) : .fade }
        if p.y >= 124 { return .mode(InkMode.allCases[min(4,Int(p.x/60))]) }
        return p.x < 94 ? .undo : p.x < 188 ? .clear : .done
    }
    static func widthAt(_ x:Double) -> Int { InkStyle.thickness((x-56)/186) }
}

final class InkBoard {
    var mode:InkMode = .pen
    var style = InkStyle()
    var fade = false
    private(set) var strokes:[InkStroke] = []
    private var erased:[InkStroke] = []
    private(set) var active:InkStroke?
    private(set) var tip:Point?
    private(set) var tool:InkTool?
    var captured:Bool { active != nil || tool != nil }
    var arrow:Bool { active?.shape == .arrow }
    func reset() { strokes.removeAll(); erased.removeAll(); active = nil; tip = nil; tool = nil }
    func undo(at t:Double) {
        if !strokes.isEmpty { strokes.removeLast() }
        else if !erased.isEmpty {
            strokes = erased; erased.removeAll()
            for i in strokes.indices { strokes[i].finished = t }
        }
    }
    func clear() {
        if !strokes.isEmpty { erased = strokes; strokes.removeAll() }
        active = nil; tool = nil
    }
    func expire(_ t:Double) {
        if fade { strokes.removeAll { $0.opacity(at:t,fade:true) <= 0 } }
    }
    private func commit(_ t:Double, snap:Bool) {
        if var stroke = active {
            if snap || (mode == .pen && stroke.points.count > 1) {
                stroke.finish(t,snap:snap)
                if strokes.count == 100 { strokes.removeFirst() }
                erased.removeAll(); strokes.append(stroke)
            }
            active = nil
        }
        tool = nil
    }
    @discardableResult func accept(_ event:InkEvent, origin:Point, time t:Double, display:Point = Point(0,0), rotation:Double = 0) -> InkTool? {
        switch event {
        case .hold:
            break
        case .hover(let p):
            if active != nil || tool != nil { commit(t,snap:false) }
            tip = p
        case .begin(let p):
            tip = p
            tool = InkTool.hit(p-origin)
            if tool == .size { style.width = InkTool.widthAt(p.x-origin.x) }
            if tool == nil && mode != .mouse { active = InkStroke(p,style,t,mode:mode,display:display) }
        case .move(let p):
            tip = p
            if tool == .size { style.width = InkTool.widthAt(p.x-origin.x) }
            else { active?.move(p,t,rotation:rotation) }
        case .lift:
            let action = tool
            commit(t,snap:true)
            if let p = tip, InkTool.hit(p-origin) == action { return action }
        case .lost:
            commit(t,snap:false); tip = nil
        }
        return nil
    }
}

// Palm translation and a wave pivoting at the wrist are very different
// signals. Follow both in camera-height units, without cursor smoothing.
private struct ScrubMotion {
    private var peak:Point?
    private var axis = Point(0,0)
    private var began = 0.0
    private var last = -100.0
    private(set) var passes = 0
    private(set) var turning = false

    mutating func step(_ point:Point,at t:Double,travel:Double,fromCentre:Bool = false) -> Bool {
        if t <= last || t-last > 0.30 || (passes > 0 && t-began > 1.6) {
            self = ScrubMotion()
        }
        last = t
        guard let peak else { self.peak = point; began = t; return false }
        let d = point-peak, length = point.distance(peak)
        if passes == 0 {
            // A wrist wave often starts at rest between its two extremes.
            // Accept a shorter lead-in, then require both full return legs.
            guard length >= travel * (fromCentre ? 0.62 : 1) else {
                if t-began > 0.50 { self.peak = point; began = t }
                return false
            }
            axis = d*(1/length); self.peak = point; passes = 1
            began = max(began,t-0.20)
            return false
        }
        let forward = d.x*axis.x+d.y*axis.y
        if forward > 0 {
            self.peak = point
        } else if -forward >= travel && abs(d.cross(axis)) <= -forward*1.6 {
            passes += 1; turning = true
            self.peak = point; axis = d*(1/length)
        } else if -forward > travel*0.50 {
            turning = true
        }
        return passes >= 3 && t-began >= 0.095
    }
}

private extension Hand {
    var canScrub:Bool {
        guard !victory, !middleRaised, !surfer, !pointing, !fist, gap > 0.39 else { return false }
        if open || threeRaised { return true }
        // Vision can lose a PIP joint to motion blur while the tips are
        // still clear. Recover an open hand from three extended fingertips.
        guard let wrist = joints[.wrist] else { return false }
        let tips = [Joint.index,.middle,.ring,.little].compactMap { joints[$0] }
        return tips.filter { wrist.distance($0) > scale*1.32 }.count >= 3
    }
    var scrubFingers:Point? {
        guard let m = joints[.middle], let r = joints[.ring] else { return nil }
        return m.toward(r,0.5)
    }
}

struct InkPalm {
    private var palm = ScrubMotion(), fingers = ScrubMotion()
    private var prior:Hand?
    private var last = -100.0
    private var pending:(Int,Double)?
    private var quietUntil = -100.0
    private(set) var progress = 0.0
    enum Result:Equatable { case none, clear, space(Int) }

    // Clearing is a HUD action like adjusting a slider. Either hand may do
    // it. Prefer the configured hand, and follow it through brief label loss.
    private func pick(_ hands:[Hand],side:Side?) -> Hand? {
        let open = hands.filter { $0.canScrub }
        if let prior {
            return open.min { a,b in
                a.palm.distance(prior.palm) + (a.side == prior.side ? 0 : 0.06) <
                b.palm.distance(prior.palm) + (b.side == prior.side ? 0 : 0.06)
            }
        }
        return open.first { $0.side == side } ?? open.first
    }
    mutating func step(_ hands:[Hand],side:Side?,time t:Double,swipe:Int?) -> Result {
        if t < quietUntil { return .none }
        if quietUntil > 0 { self = InkPalm() }
        if let h = pick(hands,side:side) {
            if let old = prior, t <= last || t-last > 0.30 ||
                old.palm.distance(h.palm) > min(0.55,max(0.34,2.8*old.scale)) ||
                (hands.count > 1 && old.side != h.side && old.palm.distance(h.palm) > 0.15) {
                self = InkPalm()
            }
            let travel = min(0.070,max(0.034,h.scale*0.255))
            let wave = palm.step(h.palm,at:t,travel:travel)
            var flick = false
            if let f = h.scrubFingers {
                flick = fingers.step(f,at:t,travel:travel*1.12,fromCentre:true)
            }
            if wave || flick {
                self = InkPalm(); progress = 1; quietUntil = t+0.80
                return .clear
            }
            progress = Double(min(2,max(palm.passes,fingers.passes)))/3
            // A single sweep keeps its normal desktop action. Hold it
            // until the palm settles, so the return trip can cancel it.
            if palm.turning || fingers.turning { pending = nil }
            else if let swipe { pending = (swipe,t) }
            else if let (n,_) = pending, let old = prior, abs(old.palm.x-h.palm.x) > 0.012 {
                pending = (n,t)
            }
            prior = h; last = t
        } else if hands.contains(where:{ $0.victory || $0.surfer || $0.middleRaised || $0.pinched() || $0.pointing || $0.fist }) {
            pending = nil
        }
        if let (sign,at) = pending, t-at >= 0.32 {
            self = InkPalm()
            if t-at < 0.60 { quietUntil = t+0.5; return .space(sign) }
        }
        if t-last > 0.30 && pending == nil { self = InkPalm() }
        return .none
    }
}
