import Foundation

enum Rail:Int,CaseIterable {
    case pointer, scroll
    var limits:ClosedRange<Double> { self == .pointer ? 0.7...1.8 : 0.4...2.2 }
    var y:Double { self == .pointer ? 17 : 53 }
    func fraction(_ value:Double) -> Double {
        min(1,max(0,(value-limits.lowerBound)/(limits.upperBound-limits.lowerBound)))
    }
    func value(_ fraction:Double) -> Double {
        let amount = limits.lowerBound + min(1,max(0,fraction))*(limits.upperBound-limits.lowerBound)
        return (amount*10).rounded()/10
    }
}

// The AppKit window, SwiftUI slider and hand detector share this coordinate space.
// Rectangles follow Quartz, in display points from top left.
struct Rails {
    static let width:Double = 248, height:Double = 70
    static let start:Double = 36, travel:Double = 126
    var origin:Point
    var display:Point
    func local(_ p:Point) -> Point {
        Point(p.x*(display.x-1)-origin.x,p.y*(display.y-1)-origin.y)
    }
    func hit(_ p:Point) -> Rail? {
        let q = local(p)
        guard q.x >= Self.start-17 && q.x <= Self.start+Self.travel+17 else { return nil }
        return Rail.allCases.first { abs(q.y-$0.y) <= 17.8 }
    }
}
struct RailCue:Equatable {
    let rail:Rail
    let fraction:Double
    let grabbed:Bool
}
struct RailResult {
    var cue:RailCue?
    var committed:(Rail,Double)?
    var exclusive = false
}
struct HUDInput {
    private struct Hover {
        var rail:Rail
        var hand:Hand
        var fraction:Double
        var ready:Double
        var seen:Double
    }
    private struct Grab {
        var rail:Rail
        var hand:Hand
        var startX:Double
        var initial:Double
        var fraction:Double
        var last:Double
        var start:Double
        var opened:Double?
        var count:Int = 1
        var profile:Calibration
    }
    private var hover:Hover?
    private var grab:Grab?
    private var lastTime = -100.0
    private var cooling = -100.0
    var held:Bool { grab != nil }
    mutating func cancel() { self = HUDInput() }

    // Let the non-mouse hand see where it is heading as it approaches a
    // track. This projection is never sent to the system pointer.
    static func approach(_ hands:[Hand], selected:Side?, aspect:Double, rails:Rails,
                         profiles:Profiles, gain:Double, precision:Bool) -> Point? {
        guard let selected, let hand = hands.first(where: { $0.side != nil && $0.side != selected }) else { return nil }
        let fit = profiles.forHand(hand.side)
        guard hand.canAim(fit), !hand.middlePinch(fit) else { return nil }
        let p = fit.map(hand.palm,aspect,gain:gain,precision:precision)
        let local = rails.local(p)
        return local.x >= -78 && local.y >= -86 && local.y < Rails.height+45 ? p : nil
    }
    private func same(_ h:Hand,_ old:Hand) -> Bool {
        if let side = old.side, side != h.side { return false }
        return h.palm.distance(old.palm) < min(0.19,max(0.105,old.scale))
    }
    private func match(_ hands:[Hand],_ old:Hand) -> Hand? {
        let close = hands.filter { same($0,old) }
        return close.count == 1 ? close.first : nil
    }
    mutating func step(_ hands:[Hand], time:Double, aspect:Double, rails:Rails,
                       profiles:Profiles, primary:Hand?, cursor:Point?, gain:Double,
                       scroll:Double, precision:Bool) -> RailResult {
        if time <= lastTime || time-lastTime > 0.22 {
            let interrupted = held
            cancel()
            if interrupted { cooling = time+0.2 }
        }
        lastTime = time
        if time < cooling { return RailResult(exclusive:true) }
        if var g = grab {
            let oldCue = RailCue(rail:g.rail,fraction:g.fraction,grabbed:true)
            guard let h = match(hands,g.hand), h.gap.isFinite, h.grip != nil else {
                if time-g.last > 0.13 { grab = nil; cooling = time+0.18 }
                return RailResult(cue:grab == nil ? nil : oldCue,exclusive:true)
            }
            g.last = time
            if h.gap >= g.profile.release {
                if g.opened == nil { g.opened = time }
                if time-(g.opened ?? time) >= 0.024 {
                    grab = nil; cooling = time+0.20
                    let accepted = g.count >= 2 && (g.opened ?? time) - g.start >= 0.055
                    return RailResult(committed:accepted ? (g.rail,g.rail.value(g.fraction)) : nil,exclusive:true)
                }
            } else {
                g.opened = nil
                g.hand = h
                g.count += 1
                // Relative fist movement uses the original fit. Changing gain
                // cannot move its own target during a pinch.
                let dx = g.profile.project(g.profile.normalized(h,aspect)).x-g.startX
                let scale = min(15,max(6,(rails.display.x-1)/Rails.travel*gain))
                let desired = min(1,max(0,g.initial + dx*scale))
                if abs(desired-g.fraction) > 0.009 { g.fraction += 0.62*(desired-g.fraction) }
            }
            grab = g
            return RailResult(cue:RailCue(rail:g.rail,fraction:g.fraction,grabbed:true),exclusive:true)
        }

        if let previous = hover, time-previous.seen <= 0.22,
           let hand = match(hands,previous.hand) {
            let profile = profiles.forHand(hand.side)
            if hand.gap < profile.press && hand.pinchReachable && hand.grip != nil && !hand.middlePinch(profile) {
                hover = nil
                let rail = previous.rail
                guard time-previous.ready >= 0.055 else { cooling = time+0.16; return RailResult(exclusive:true) }
                let now = rail.fraction(rail == .pointer ? gain : scroll)
                let offset = abs(previous.fraction-now) < 0.12 ? now : previous.fraction
                grab = Grab(rail:rail,hand:hand,startX:profile.project(profile.normalized(hand,aspect)).x,
                            initial:offset,fraction:offset,last:time,start:time,profile:profile)
                return RailResult(cue:RailCue(rail:rail,fraction:offset,grabbed:true),exclusive:true)
            }
        }
        let candidates = hands.sorted { a,b in
            guard let old = hover else { return a.scale > b.scale }
            return a.palm.distance(old.hand.palm) < b.palm.distance(old.hand.palm)
        }
        for h in candidates {
            let profile = profiles.forHand(h.side)
            guard h.canAim(profile), !h.middlePinch(profile) else { continue }
            let native = primary.map { same(h,$0) } ?? false
            let location = (native ? cursor : nil) ?? profile.map(h.palm,aspect,gain:gain,precision:precision)
            guard let rail = rails.hit(location) else { continue }
            let f = min(1,max(0,(rails.local(location).x-Rails.start)/Rails.travel))
            let start = hover.flatMap { $0.rail == rail && same(h,$0.hand) && time-$0.seen < 0.16 ? $0.ready : nil } ?? time
            hover = Hover(rail:rail,hand:h,fraction:f,ready:start,seen:time)
            return RailResult(cue:RailCue(rail:rail,fraction:f,grabbed:false))
        }
        if let previous = hover, time-previous.seen < 0.20, let h = match(hands,previous.hand),
           !h.canAim(profiles.forHand(h.side)) && !h.open && !h.victory {
            return RailResult(cue:RailCue(rail:previous.rail,fraction:previous.fraction,grabbed:false))
        }
        hover = nil
        return RailResult()
    }
}
