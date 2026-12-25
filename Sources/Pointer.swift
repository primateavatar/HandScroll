import Foundation

enum MouseAction: Equatable {
    case move(Point)
    case click(Point)
    case secondClick(Point)  // The first pinch has already emitted a single click.
    case rightClick(Point)
    case down(Point)
    case drag(Point)
    case up(Point)

    var position: Point {
        switch self {
        case .move(let p),.click(let p),.secondClick(let p),.rightClick(let p),.down(let p),.drag(let p),.up(let p): return p
        }
    }
}

enum CursorPhase: Equatable {
    case idle, acquiring, aiming, pinching, dragging, clicked, dropped, scrolling
}

struct CursorFrame {
    var phase: CursorPhase
    var position: Point?
    var events: [MouseAction] = []
    var progress: Double = 0
    var aperture = 1.0
    var onTarget = false
    var caption: String {
        switch phase {
        case .idle: return "Extend thumb and index"
        case .acquiring: return "Hold steady"
        case .aiming: return "Aiming"
        case .pinching: return "Pinched"
        case .dragging: return "Dragging"
        case .clicked: return "Clicked"
        case .dropped: return "Released"
        case .scrolling: return "Scrolling"
        }
    }
}

private extension Point {
    var clamped: Point { Point(min(1,max(0,x)),min(1,max(0,y))) }
}

// Capture starts with a deliberate point. A hand that is already pinching
// cannot click. The palm, rather than the thumb, drives the motion so that
// closing the finger does not pull the target out from under the cursor.
struct Pointer {
    private struct Grip {
        let time: Double
        let origin: Point
        let hand: Point
        var samples = 1
        var down = false
        var repeated = false
        var openedAt: Double?
    }
    private var contact: Grip?
    private var owner: Side?
    private var started: Double?
    private var lastPoint = -100.0
    private var lastFrame = -100.0
    private var lastSeen = -100.0
    private var cooldown = -100.0
    private var recentTap: (point:Point, hand:Hand, time:Double)?
    private var pointFrames = 0
    private(set) var position: Point?
    // A blue target can be held from the beginning of the squeeze. Unassisted
    // motion continues to use history at contact so it never stalls mid-aim.
    private var blueAim: (point:Point,palm:Point,gap:Double,at:Double)?
    private var pinchLock: (point:Point,palm:Point,until:Double,minimumGap:Double)?
    private struct AimSample {
        let time: Double
        let point: Point
        let gap: Double
    }
    private var history: [AimSample] = []
    private func clickOrigin(at t: Double, fallback p: Point, profile: Calibration) -> Point {
        let recent = history.filter { t - $0.time <= 0.185 }
        guard let last = recent.last, t - last.time <= 0.115 else { return p }
        // Find the last steady aim immediately before a continuous squeeze.
        // A moving hand must never be pulled back to an old target.
        var candidate = last
        for prior in recent.dropLast().reversed() {
            guard candidate.time-prior.time < 0.085,
                  prior.gap > candidate.gap + 0.025 || candidate.gap < profile.ready,
                  prior.point.distance(p) < 0.032 else { break }
            candidate = prior
        }
        guard candidate.gap >= profile.ready,
              let earlier = recent.last(where:{ $0.time <= candidate.time-0.027 }),
              candidate.time-earlier.time <= 0.090,
              earlier.point.distance(candidate.point) < max(0.005, profile.noise*1.8)
        else { return p }
        return candidate.point
    }
    private var parked: (at:Point,side:Side?,time:Double)?
    private var adjustment: (origin:Point,destination:Point)?
    private var relaxedAt:Double?
    private var lastTarget: Point?
    private var velocity:Double = 0
    private var drift = Point(0,0)
    var isParked:Bool { parked != nil }
    var steeringSide:Side? { owner }
    var mayGrabHUD:Bool { !isPinching }

    private func adjusted(_ p: Point) -> Point {
        guard let shift = adjustment else { return p }
        func axis(_ v:Double,_ a:Double,_ b:Double) -> Double {
            if abs(v-a)<0.00001 { return b }
            if v < a { return b * v/max(0.00001,a) }
            return b + (1-b)*(v-a)/max(0.00001,1-a)
        }
        return Point(axis(p.x,shift.origin.x,shift.destination.x),axis(p.y,shift.origin.y,shift.destination.y)).unit
    }
    var isPinching: Bool { contact != nil }
    private var settled: Point?
    private var steadyAim = SteadyFilter()
    private var steadyDrag = SteadyFilter()
    private(set) var active: Hand?
    var isDown: Bool { contact?.down == true }
    var hasControl: Bool { position != nil || started != nil }
    var awaitingRepeat: Bool { recentTap != nil }

    mutating func cancel() -> CursorFrame {
        var out = CursorFrame(phase:.idle,position:nil)
        if isDown, let p = position { out.events = [.up(p)] }
        self = Pointer()
        return out
    }

    private func matching(_ all:[Hand],_ side:Side?,_ profile:Calibration,_ aspect:Double) -> Hand? {
        let candidates = all.filter { h in
            if let side, h.side != side { return false }
            if let owner, let observed = h.side, observed != owner { return false }
            if let expected = parked?.side, h.side != expected { return false }
            return true
        }
        guard let old = active else {
            return candidates.filter { $0.canAim(profile) && !$0.middlePinch(profile) && !profile.parked($0,aspect) }
                .max { $0.scale < $1.scale }
        }
        // Never transfer a pinch to a second person or the other visible hand.
        let pairs = candidates.map { ($0, $0.palm.distance(old.palm)) }.sorted { $0.1 < $1.1 }
        guard let closest = pairs.first, closest.1 < min(0.20,max(0.105,old.scale * 0.90)) else { return nil }
        if pairs.count > 1 && pairs[1].1 - closest.1 < 0.025 { return nil }
        return closest.0
    }

    private func filter(_ target: Point, at dt: Double, from p: Point, deadZone:Double, precision: Bool) -> Point {
        let change = p.distance(target)
        if change < deadZone { return p }
        let speed = max(velocity,(change-2.45*deadZone) / max(0.012,dt))
        // Quiet at rest, fast response during a deliberate sweep. Avoid
        // extrapolation, which can overshoot small targets and reversals.
        let tau = 0.008 + (precision ? 0.165 : 0.123) / (1 + pow(10.5*speed,1.5))
        if (target.x == 0 || target.x == 1 || target.y == 0 || target.y == 1) && change < 0.018 { return target }
        let response = min(0.95, max(0.12, 1 - exp(-dt / tau)))
        return p.toward(target,response)
    }

    mutating func step(_ hands:[Hand], time t:Double, aspect:Double, side:Side?,
                       gain:Double = 1, hold:Double = 0.30, profile:Calibration = Calibration(), precision:Bool = false, stability:Stability = .balanced, assist:((Point)->AssistedAim)? = nil) -> CursorFrame {
        let dt = t - lastFrame
        if hasControl && (dt <= 0 || dt > 0.225) { return cancel() }
        lastFrame = t
        if let mark = parked, t-mark.time > 2.5 { parked = nil }
        // A confirmed release already separated two taps. Keep the first
        // anchor available for a quick repeat without the initial aim delay.
        guard t.isFinite, aspect.isFinite, aspect > 0.1 else { return cancel() }
        if let tap = recentTap {
            let close = hands.filter { h in
                (side == nil || side == h.side) && h.side == tap.hand.side &&
                h.palm.distance(tap.hand.palm) < min(0.022,0.14*tap.hand.scale)
            }
            if t-tap.time > 0.38 || dt <= 0 || dt > 0.15 || close.count != 1 ||
                close[0].open || close[0].victory || close[0].surfer || close[0].middlePinch(profile) ||
                close[0].grip == nil || !close[0].gap.isFinite || !close[0].pinchReachable {
                recentTap = nil
            } else if close[0].gap < profile.press {
                let h = close[0]
                recentTap = nil
                if h.middleGap > h.gap + 0.06 && !h.threeRaised {
                    active = h; owner = h.side; lastSeen = t; position = tap.point
                    cooldown = t
                    contact = Grip(time:t,origin:tap.point,hand:h.palm,repeated:true)
                    return CursorFrame(phase:.pinching,position:tap.point)
                }
            } else if !close[0].canAim(profile) {
                // Real pinches pass through a partly closed pose. Do not
                // require another L between the opening and the second tap.
                return CursorFrame(phase:.aiming,position:tap.point)
            }
        }
        guard t >= cooldown else {
            return CursorFrame(phase:.idle,position:nil)
        }
        guard let h = matching(hands,side,profile,aspect), h.gap.isFinite, h.grip != nil else {
            // Only a confirmed finger opening can create a click. A lost hand
            // releases an existing drag, but never commits a pending tap.
            if contact != nil && !isDown { return cancel() }
            pinchLock = nil; blueAim = nil
            if parked != nil { return CursorFrame(phase:.idle,position:nil) }
            if t - lastSeen > 0.135 { return cancel() }
            return CursorFrame(phase:isDown ? .dragging : .idle,position:position)
        }
        active = h
        if owner == nil { owner = h.side }
        lastSeen = t
        let factor = min(1.8,max(0.65,gain))
        let learned = profile.steadiness ?? SteadyProfile.estimate(profile.noise)
        let absolute = profile.map(h.palm,aspect,gain:factor,precision:precision)
        if let mark = parked {
            adjustment = (absolute,mark.at); parked = nil
        }
        let target = adjusted(absolute)
        if let previous = lastTarget {
            // Opposite frame-to-frame jitters cancel as vectors. Sustained
            // motion builds speed, while measured stillness keeps damping.
            let elapsed = max(0.012,dt)
            let delta = (target-previous)*(1/elapsed)
            drift = drift.toward(delta,1-exp(-elapsed/0.054))
            let threshold = profile.noise/0.056
            velocity = min(4,sqrt(max(0,drift.x*drift.x+drift.y*drift.y-threshold*threshold)))
        }
        lastTarget = target
        let aperture = max(0,min(1,(h.gap-profile.press) / max(0.12,profile.openGap-profile.press)))
        let deadZone = profile.noise * (precision ? 1.18 : 1.0) / (1+min(1.6,velocity*1.35))
        if var g = contact, let displayed = position {
            if h.gap >= profile.release {
                // Debounce the opening edge to avoid releasing halfway through a drag.
                if g.openedAt == nil { g.openedAt = t; contact = g }
                if t - (g.openedAt ?? t) < 0.023 {
                    return CursorFrame(phase:g.down ? .dragging : .pinching,position:displayed)
                }
                let tap = g.samples >= 2 && (g.openedAt ?? t) - g.time >= 0.055
                var result = cancel()
                if g.down {
                    result.phase = .dropped; result.position = displayed
                } else if tap {
                    let press:MouseAction = g.repeated ? .secondClick(g.origin) : .click(g.origin)
                    result = CursorFrame(phase:.clicked,position:g.origin,events:[press])
                    if !g.repeated {
                        lastFrame = t
                        recentTap = (g.origin,h,t)
                    }
                }
                cooldown = t + 0.075
                return result
            }
            g.openedAt = nil
            g.samples += 1
            let elapsed = t - g.time
            let duration = min(0.6,max(0.18,hold))
            let start = adjusted(profile.map(g.hand,aspect,gain:factor,precision:precision))
            let delta = Point(target.x-start.x,target.y-start.y)
            let moved = hypot(delta.x,delta.y)
            var events = [MouseAction]()
            if !g.down && g.samples >= 3 &&
                (elapsed >= duration || (elapsed >= 0.10 && moved > 0.035)) {
                events.append(.down(g.origin)); g.down = true
            }
            contact = g
            guard g.down else {
                return CursorFrame(phase:.pinching,position:g.origin,progress:min(1,elapsed/duration))
            }
            if moved >= 0.009 || displayed.distance(g.origin) > 0.005 {
                let dragTarget = (g.origin+delta).clamped
                let next = stability == .off
                    ? filter(dragTarget,at:dt,from:displayed,deadZone:deadZone,precision:precision)
                    : steadyDrag.update(dragTarget,at:t,profile:learned,gain:factor,mode:stability,precision:precision)
                if next != displayed { events.append(.drag(next)); position = next }
            }
            return CursorFrame(phase:.dragging,position:position,events:events,progress:1)
        }

        if let lock = pinchLock {
            if t > lock.until || !h.pinchReachable || h.palm.distance(lock.palm) > 0.055 ||
               h.gap > lock.minimumGap+0.105 || h.open || h.victory || h.surfer {
                pinchLock = nil; blueAim = nil; history.removeAll()
            } else {
                pinchLock?.minimumGap = min(lock.minimumGap,h.gap)
            }
        } else if let blue = blueAim, t-blue.at <= 0.115, h.pinchReachable, !h.open,
                  !h.victory, !h.surfer, !h.middlePinch(profile), !h.raisedPinch(profile),
                  h.palm.distance(blue.palm) < 0.045, h.gap < blue.gap - 0.055 {
            pinchLock = (blue.point,blue.palm,t+0.24,h.gap)
        }
        if h.gap < profile.press, h.pinchReachable, !h.raisedPinch(profile), h.middleGap > h.gap + 0.06,
           let p = position, relaxedAt == nil, t-lastPoint <= 0.26 {
            let destination = pinchLock?.point ?? clickOrigin(at:t, fallback:p, profile:profile)
            pinchLock = nil; blueAim = nil
            contact = Grip(time:t,origin:destination,hand:h.palm)
            position = destination
            return CursorFrame(phase:.pinching,position:destination)
        }

        let aiming = h.canAim(profile)
        let closing = position != nil && t-lastPoint < 0.23 && h.gap >= profile.press
            && h.gap <= profile.ready && h.pinchReachable && !h.open && !h.victory && relaxedAt == nil
        if (aiming || closing) && !h.middlePinch(profile) {
            if aiming { lastPoint = t }
            relaxedAt = nil
            if started == nil { started = t }
            pointFrames += 1
            let base:Point
            if stability == .off {
                base = settled.map { filter(target,at:dt,from:$0,deadZone:deadZone,precision:precision) } ?? target
            } else {
                base = steadyAim.update(target,at:t,profile:learned,gain:factor,mode:stability,precision:precision)
            }
            settled = base
            // The assisted point is the actual click location. Never feed it
            // into the measured-motion filter or accumulate a magnetic offset.
            let help = assist?(base)
            let p = pinchLock?.point ?? help?.point ?? base
            history.removeAll { t-$0.time > 0.19 }
            history.append(AimSample(time:t,point:p,gap:h.gap))
            guard let since = started, t-since >= 0.15, pointFrames >= 3 else {
                return CursorFrame(phase:.acquiring,position:nil,progress:min(1,(t-(started ?? t))/0.15))
            }
            let actions: [MouseAction] = p == position ? [] : [.move(p)]
            position = p
            if pinchLock == nil {
                // Accumulate a slow squeeze over adjacent frames on one target.
                let opening = history.filter { t-$0.time < 0.105 && $0.point.distance(p) < 0.004 }
                    .map(\.gap).max() ?? h.gap
                blueAim = help?.inside == true ? (p,h.palm,opening,t) : nil
            }
            return CursorFrame(phase:.aiming,position:p,events:actions,aperture:aperture,onTarget:pinchLock != nil || help?.inside == true)
        }
        // A V or open palm parks the pointer without pressing a button.
        if h.open || h.victory || h.surfer || position == nil { return cancel() }
        // An intentionally folded index (thumb away) is a clutch. A missing
        // hand or a V sign cannot transfer that position to the other hand.
        if !h.pointing && !h.fist && (h.gap > profile.release || !h.pinchReachable) {
            if relaxedAt == nil { relaxedAt = t }
            if let start = relaxedAt, t-start >= 0.14, let last = position {
                let oldSide = owner
                _ = cancel()
                parked = (last,oldSide,t)
                return CursorFrame(phase:.idle,position:nil)
            }
        } else { relaxedAt = nil }
        if t-lastPoint > 0.29 { return cancel() }
        return CursorFrame(phase:.aiming,position:position,aperture:aperture)
    }
}
