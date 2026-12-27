import Foundation

// Ink uses display points, with (0,0) in the top left. No system input is
// emitted by the drawing state machine, even when the controlling hand changes.
enum InkEvent: Equatable {
    case hover(Point), begin(Point), move(Point), lift, lost
}

struct InkTracker {
    private var previous:Hand?
    private var last = -100.0
    private var aimTime = -100.0
    private var aim:Point?
    private var anchor:Point?
    private var start:Point?
    private var tightest = 1.0
    private var rearm:Double?
    private var initialAngle:Double?
    private(set) var rotation = 0.0
    private var filter = SteadyFilter()
    mutating func step(_ hands:[Hand],time t:Double,aspect:Double,size:Point,side:Side?,profiles:Profiles,
                       gain:Double,precision:Bool,stability:Stability) -> InkEvent {
        let dt = t-last
        if dt <= 0 || dt > 0.18 { self = InkTracker() }
        last = t
        let candidates = hands.filter { (side == nil || $0.side == side) && $0.gap.isFinite }
        let h:Hand
        if let old = previous {
            let close = candidates.filter {
                (old.side == nil || $0.side == old.side) && $0.palm.distance(old.palm) < min(0.23,max(0.12,old.scale))
            }
            guard close.count == 1 else { self = InkTracker(); return .lost }
            h = close[0]
        } else {
            let aiming = candidates.filter { $0.canAim(profiles.forHand($0.side)) }
            guard let first = aiming
                .max(by:{ $0.scale < $1.scale }) else { return .lost }
            h = first
        }
        previous = h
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
            // Use the tightest contact in THIS stroke. Unlike a button drag,
            // the first clear separation lifts without adding a trailing point.
            tightest = min(tightest,h.gap)
            let lift = min(fit.press+0.035,max(min(fit.closedGap,fit.press-0.08),tightest)+0.095)
            if h.gap >= lift || h.open {
                anchor = nil; start = nil; initialAngle = nil
                rearm = min(fit.press,lift-0.05)
                aimTime = t; filter = SteadyFilter()
                return .lift
            }
            guard h.grip != nil, !h.victory, !h.surfer, !h.middleRaised else { self = InkTracker(); return .lost }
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
            initialAngle = angle; rotation = 0; tightest = h.gap; rearm = nil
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
        guard snap, shape == .free, points.count >= 12 else { return }
        let x = points.map(\.x), y = points.map(\.y)
        let w = x.max()!-x.min()!, h = y.max()!-y.min()!
        let center = Point(x.min()!+w/2,y.min()!+h/2), radius = (w+h)/4
        guard radius > 22, min(w,h) > max(w,h)*0.72, length > radius*4.95, length < radius*8,
              points.first!.distance(points.last!) < radius*0.52 else { return }
        var turn = 0.0, error = 0.0
        var prior = points[0]
        for p in points {
            let a = prior-center, b = p-center
            turn += atan2(a.cross(b),a.x*b.x+a.y*b.y)
            error += abs(center.distance(p)-radius)*p.distance(prior)
            prior = p
        }
        if abs(turn) > 5.6 && error/length < radius*0.115 { shape = .circle(center,radius) }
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
    private(set) var active:InkStroke?
    private(set) var tip:Point?
    private(set) var tool:InkTool?
    var captured:Bool { active != nil || tool != nil }
    var arrow:Bool { active?.shape == .arrow }
    func reset() { strokes.removeAll(); active = nil; tip = nil; tool = nil }
    func undo() { if !strokes.isEmpty { strokes.removeLast() } }
    func clear() { strokes.removeAll(); active = nil; tool = nil }
    func expire(_ t:Double) {
        if fade { strokes.removeAll { $0.opacity(at:t,fade:true) <= 0 } }
    }
    private func commit(_ t:Double, snap:Bool) {
        if var stroke = active {
            if snap || (mode == .pen && stroke.points.count > 1) {
                stroke.finish(t,snap:snap)
                if strokes.count == 100 { strokes.removeFirst() }
                strokes.append(stroke)
            }
            active = nil
        }
        tool = nil
    }
    @discardableResult func accept(_ event:InkEvent, origin:Point, time t:Double, display:Point = Point(0,0), rotation:Double = 0) -> InkTool? {
        switch event {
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

// A scrub starts like a desktop swipe. Defer an already recognised swipe
// briefly while watching for reversals. Small tremors and vertical motion
// cannot advance the three passes. A held palm never erases anything.
struct InkPalm {
    private var owner:Side?
    private var extreme:Point?
    private var prior:Point?
    private var direction = 0
    private var began = -100.0
    private var last = -100.0
    private var pending:(Int,Double)?
    private var reverse = false
    private var quietUntil = -100.0
    private(set) var passes = 0
    var progress:Double { passes > 1 ? Double(passes)/3 : 0 }
    enum Result:Equatable { case none, clear, space(Int) }

    mutating func step(_ hands:[Hand],side:Side?,time t:Double,swipe:Int?) -> Result {
        guard t >= quietUntil else { return .none }
        let eligible = hands.filter { side == nil || $0.side == side }
        if eligible.count > 1 { self = InkPalm(); return .none }
        if let h = eligible.first, h.open && !h.surfer && !h.victory && !h.middleRaised {
            let p = h.palm
            if owner != h.side || t-last > 0.16 || t <= last || t-began > 1.25 ||
                (prior.map { $0.distance(p) > max(0.16,h.scale*1.35) } ?? true) {
                self = InkPalm(); owner = h.side; extreme = p; began = t
            }
            last = t; prior = p
            if let e = extreme {
                let dx = p.x-e.x, width = min(0.14,max(0.065,h.scale*0.50))
                let sign = dx < 0 ? -1 : 1
                if direction == sign {
                    extreme = p
                    if let (space,_) = pending, abs(dx) > 0.012 { pending = (space,t) }
                } else if abs(dx) >= width && abs(dx) >= 1.3*abs(p.y-e.y) {
                    direction = sign; extreme = p; passes += 1
                    if passes == 1 { began = t }
                    if passes >= 3 {
                        self = InkPalm(); quietUntil = t+0.7; return .clear
                    }
                } else if direction != 0 && abs(dx) > width*0.44 {
                    reverse = true
                }
            }
            if swipe != nil && passes == 0 {
                // A normal swipe may start after a long stationary pose.
                direction = (p.x-(extreme?.x ?? p.x)) < 0 ? -1 : 1
                extreme = p; passes = 1; began = t
            }
            if passes >= 2 || reverse { pending = nil }
            else if let swipe { pending = (swipe,t) }
        } else if !eligible.isEmpty && pending == nil {
            self = InkPalm()
        }
        if let (sign,at) = pending, t-at >= 0.26 {
            self = InkPalm()
            if t-at < 0.48 { quietUntil = t+0.48; return .space(sign) }
        }
        if t-last > 0.16 && pending == nil { self = InkPalm() }
        return .none
    }
}
