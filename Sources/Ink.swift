import Foundation

// Ink uses display points, with (0,0) in the top left. No system input is
// emitted by the drawing state machine, even when the controlling hand changes.
enum InkEvent: Equatable {
    case hover(Point), begin(Point), move(Point), lift, lost, clear
    case clearing(Double)
}

struct InkTracker {
    private var previous:Hand?
    private var last = -100.0
    private var aimTime = -100.0
    private var aim:Point?
    private var anchor:Point?
    private var start:Point?
    private var openAt:Double?
    private var palmAt:Double?
    private var palmOrigin:Point?
    private var cleared = false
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
            guard let first = (aiming.isEmpty ? candidates.filter { $0.open } : aiming)
                .max(by:{ $0.scale < $1.scale }) else { return .lost }
            h = first
        }
        previous = h
        let fit = profiles.forHand(h.side)
        let mapped = fit.map(h.palm,aspect,gain:gain,precision:precision)
        let noise = fit.steadiness ?? SteadyProfile.estimate(fit.noise)
        func point(_ p:Point) -> Point { Point(p.x*(size.x-1),p.y*(size.y-1)) }
        if let origin = anchor, let grip = start {
            if h.gap >= fit.release || h.open {
                if openAt == nil { openAt = t }
                if t - (openAt ?? t) >= 0.023 {
                    self = InkTracker()
                    return .lift
                }
                return .move(point(aim ?? origin))
            }
            guard h.grip != nil, !h.victory, !h.surfer, !h.middleRaised else { self = InkTracker(); return .lost }
            openAt = nil
            let target = (origin + (mapped-grip)).unit
            let next = filter.update(target,at:t,profile:noise,gain:gain,mode:stability,precision:precision)
            aim = next
            return .move(point(next))
        }
        if h.open && !h.victory && !h.surfer {
            aim = nil
            if palmAt == nil || h.palm.distance(palmOrigin ?? h.palm) > 0.055 {
                palmAt = t; palmOrigin = h.palm
            }
            let fraction = min(1,(t-(palmAt ?? t))/0.8)
            if fraction >= 1 && !cleared { cleared = true; return .clear }
            return .clearing(fraction)
        }
        palmAt = nil; cleared = false
        if h.gap < fit.press, let p = aim, t-aimTime < 0.22, h.grip != nil, h.pinchReachable,
           !h.middleRaised, !h.surfer, !h.victory, !h.threeRaised {
            // Start at the last visible tip, before the hand flexed to pinch.
            anchor = p; start = mapped; filter = SteadyFilter()
            return .begin(point(p))
        }
        if h.canAim(fit) {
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

enum InkShape: Equatable {
    case free, arrow, circle(Point, Double)
}

struct InkStroke {
    var style:InkStyle
    private(set) var points:[Point]
    private(set) var shape:InkShape = .free
    private var stationary:Point
    private var stillSince:Double
    private var length = 0.0
    var finished:Double?
    init(_ p:Point,_ style:InkStyle,_ time:Double) {
        self.style = style; points = [p]; stationary = p; stillSince = time
    }
    mutating func move(_ p:Point,_ t:Double) {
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
    case size, color(Int), fade, undo, clear, done, blank
    static let width = 300.0, height = 126.0
    static func hit(_ p:Point) -> InkTool? {
        guard p.x >= 0, p.x <= width, p.y >= 0, p.y <= height else { return nil }
        if p.y < 44 { return p.x >= 44 && p.x <= 255 ? .size : .blank }
        if p.y < 84 { return p.x < 176 ? .color(min(3,Int(p.x/44))) : .fade }
        return p.x < 94 ? .undo : p.x < 188 ? .clear : .done
    }
    static func widthAt(_ x:Double) -> Int { InkStyle.thickness((x-56)/186) }
}

final class InkBoard {
    var style = InkStyle()
    var fade = false
    private(set) var strokes:[InkStroke] = []
    private(set) var active:InkStroke?
    private(set) var tip:Point?
    private(set) var tool:InkTool?
    private(set) var progress = 0.0
    var arrow:Bool { active?.shape == .arrow }
    func reset() { strokes.removeAll(); active = nil; tip = nil; tool = nil; progress = 0 }
    func undo() { if !strokes.isEmpty { strokes.removeLast() } }
    func clear() { strokes.removeAll(); active = nil }
    func expire(_ t:Double) {
        if fade { strokes.removeAll { $0.opacity(at:t,fade:true) <= 0 } }
    }
    private func commit(_ t:Double, snap:Bool) {
        if var stroke = active {
            if snap || stroke.points.count > 1 {
                stroke.finish(t,snap:snap)
                if strokes.count == 100 { strokes.removeFirst() }
                strokes.append(stroke)
            }
            active = nil
        }
        tool = nil
    }
    @discardableResult func accept(_ event:InkEvent, origin:Point, time t:Double) -> InkTool? {
        progress = 0
        switch event {
        case .hover(let p):
            if active != nil || tool != nil { commit(t,snap:false) }
            tip = p
        case .begin(let p):
            tip = p
            tool = InkTool.hit(p-origin)
            if tool == .size { style.width = InkTool.widthAt(p.x-origin.x) }
            if tool == nil { active = InkStroke(p,style,t) }
        case .move(let p):
            tip = p
            if tool == .size { style.width = InkTool.widthAt(p.x-origin.x) }
            else { active?.move(p,t) }
        case .lift:
            let action = tool
            commit(t,snap:true)
            if let p = tip, InkTool.hit(p-origin) == action { return action }
        case .lost:
            commit(t,snap:false); tip = nil
        case .clearing(let fraction):
            commit(t,snap:false); tip = nil; progress = fraction
        case .clear:
            clear(); tip = nil; tool = nil
        }
        return nil
    }
}
