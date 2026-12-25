import Foundation

// Coordinates are in camera-height units. Right and up are positive in the user's view.
struct Point: Equatable, Codable {
    var x, y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    func distance(_ p: Self) -> Double { hypot(x - p.x, y - p.y) }
    func toward(_ p: Self, _ amount: Double) -> Self {
        Point(x + amount * (p.x - x), y + amount * (p.y - y))
    }
}

enum Joint: Int, CaseIterable {
    case wrist, thumbBase, thumbMP, thumbIP, thumb
    case indexBase, indexPIP, indexDIP, index
    case middleBase, middlePIP, middleDIP, middle
    case ringBase, ringPIP, ringDIP, ring
    case littleBase, littlePIP, littleDIP, little
    static let paths: [[Joint]] = [
        [.wrist, .thumbBase, .thumbMP, .thumbIP, .thumb],
        [.wrist, .indexBase, .indexPIP, .indexDIP, .index],
        [.indexBase, .middleBase, .middlePIP, .middleDIP, .middle],
        [.middleBase, .ringBase, .ringPIP, .ringDIP, .ring],
        [.ringBase, .littleBase, .littlePIP, .littleDIP, .little],
        [.littleBase, .wrist]
    ]
}

enum HandMode: String, Codable { case one, both }
enum Side: String, Codable { case left, right }

struct Tracking: Codable, Equatable {
    var mode: HandMode = .one
    var side: Side?
}

struct Hand {
    var palm: Point
    var scale: Double
    var grip: Point?
    var gap: Double    // Thumb–index gap divided by palm length.
    var open, victory, pointing: Bool
    var joints: [Joint: Point] = [:]
    var side: Side?
    var fist = false
    var pinchReachable = true
    var middleGap = Double.infinity
    var middleRaised = false
    var threeRaised = false
    var surfer = false

    // Thumb and index form a circle. An open palm alone must remain a swipe.
    func raisedPinch(_ profile:Calibration, continuing:Bool = false) -> Bool {
        let limit = continuing ? profile.release : min(profile.release - 0.045, profile.press + 0.045)
        return threeRaised && pinchReachable && grip != nil && !middleRaised &&
               !open && !victory && gap < limit && middleGap > gap + 0.10
    }

    func canAim(_ profile:Calibration) -> Bool {
        grip != nil && gap.isFinite && gap > profile.ready && (pointing || fist) && !open && !victory
    }
    func middlePinch(_ profile:Calibration, continuing:Bool = false) -> Bool {
        let threshold = continuing ? 0.49 : min(0.37,max(0.28,profile.press))
        return !middleRaised && !victory && !surfer && middleGap < threshold && gap > max(middleGap + 0.12,profile.press + 0.055)
    }

    func pinched(continuing: Bool = false) -> Bool {
        !middleRaised && !victory && !surfer && grip != nil && gap < (continuing ? 0.48 : 0.32)
    }

    static func read(_ j: [Joint: Point]) -> Self? {
        guard let wrist = j[.wrist] else { return nil }
        let bases = [Joint.indexBase, .middleBase, .ringBase, .littleBase].compactMap { j[$0] }
        guard bases.count >= 2 else { return nil }
        let mean = Point(bases.map(\.x).reduce(0,+) / Double(bases.count),
                         bases.map(\.y).reduce(0,+) / Double(bases.count))
        let length = wrist.distance(j[.middleBase] ?? mean)
        let width = j[.indexBase].flatMap { i in j[.littleBase].map { i.distance($0) } } ?? 0
        let scale = max(length, width * 0.96)
        guard scale.isFinite, scale > 0.053, scale < 0.62 else { return nil }
        // The thumb and index move when clicking. Anchor the pointer on the
        // stable centre between the wrist and the middle/ring knuckles instead.
        let knuckles = [j[.middleBase],j[.ringBase]].compactMap { $0 }
        let bridge = knuckles.count == 2 ? knuckles[0].toward(knuckles[1],0.44) : (knuckles.first ?? mean)
        let palm = wrist.toward(bridge,0.62)
        func extended(_ a: Joint, _ b: Joint, _ c: Joint) -> Bool? {
            guard let base = j[a], let mid = j[b], let tip = j[c] else { return nil }
            let segment = base.distance(mid) + mid.distance(tip)
            return wrist.distance(tip) > wrist.distance(mid) + scale * 0.135
                && base.distance(tip) > 0.84 * segment && base.distance(tip) > 0.38 * scale
        }
        let i = extended(.indexBase, .indexPIP, .index)
        let m = extended(.middleBase, .middlePIP, .middle)
        let r = extended(.ringBase, .ringPIP, .ring)
        let l = extended(.littleBase, .littlePIP, .little)
        let count = [i,m,r,l].filter { $0 == true }.count
        var gap = Double.infinity, grip: Point?
        if let a = j[.thumb], let b = j[.index] {
            gap = a.distance(b) / scale
            grip = a.toward(b, 0.5)
        }
        // A relaxed V need not point straight up. The thumb may be tucked
        // behind the folded fingers, but a deliberate pinch is not a V.
        func folded(_ straight:Bool?, _ pip:Joint, _ dip:Joint, _ tip:Joint) -> Bool {
            if let straight { return !straight }
            // From the back, a curled fingertip may be hidden by its knuckle.
            guard j[tip] == nil, let a = j[pip], let b = j[dip] else { return false }
            return wrist.distance(b) < wrist.distance(a)-scale*0.025
        }
        let ringDown = folded(r,.ringPIP,.ringDIP,.ring)
        let peace = i == true && m == true && ringDown && folded(l,.littlePIP,.littleDIP,.little) &&
            (r != nil || l != nil) && gap > 0.44 &&
            (j[.index].flatMap { a in j[.middle].map { a.distance($0) > scale*0.32 } } ?? false)
        // Shaka. Measure outward extension along the knuckle line rather than
        // screen X or thumb height. This also works with the back of the hand
        // facing the camera, on either hand and with the wrist turned sideways.
        let surfer:Bool = {
            guard l == true, ringDown, [i,m,r].filter({ $0 == false }).count >= 2,
                  folded(i,.indexPIP,.indexDIP,.index), folded(m,.middlePIP,.middleDIP,.middle),
                  let thumb = j[.thumb], let ip = j[.thumbIP] ?? j[.thumbMP],
                  let a = j[.indexBase], let b = j[.littleBase], let tip = j[.little],
                  width > scale * 0.36, thumb.distance(palm) > 0.69*scale,
                  thumb.distance(tip) > 1.15*scale else { return false }
            let across = (a - b) * (1/width)
            let out = thumb - a
            return out.x*across.x + out.y*across.y > 0.20*scale &&
                   thumb.distance(b) > ip.distance(b) + 0.065*scale
        }()
        // Thumb to middle is intentionally distinct from an index click.
        // Ignore tips tucked against the palm and incidental contact in a fist.
        var middleGap = Double.infinity
        if let thumb = j[.thumb], let middle = j[.middle], let index = j[.index],
           wrist.distance(index) > scale * 1.08, wrist.distance(middle) > scale * 0.86,
           index.distance(middle) > scale * 0.32 {
            middleGap = thumb.distance(middle) / scale
        }
        let reaches = j[.index].map { wrist.distance($0) > scale * 1.16 } ?? false
        let tapOutsideFist = grip.map { $0.distance(wrist) > scale * 0.86 && $0.distance(palm) > scale * 0.27 } ?? false
        let curled = [m,r,l].filter { $0 == false }.count >= 2 && m != true && r != true && l != true
        // A tucked thumb often touches the folded index. Require positive
        // evidence for all three folded fingers, independent of thumb position.
        let raised: Bool = {
            guard m == true, i != true, r != true, l != true,
                  let base = j[.middleBase], let joint = j[.middlePIP], let tip = j[.middle],
                  tip.y - wrist.y > scale * 0.60,
                  tip.y - base.y > scale * 0.25,
                  base.distance(tip) > scale * 0.54 else { return false }
            // Project onto the extended finger. A rotated wrist shouldn't turn
            // a curled neighbour into an apparently extended finger.
            let ray = tip - base
            let axis = ray * (1 / base.distance(tip))
            func along(_ a:Point, _ b:Point) -> Double {
                let delta = a-b
                return (delta.x*axis.x + delta.y*axis.y) / scale
            }
            guard along(tip,joint) > 0.11, along(base,wrist) > 0.38,
                  axis.y > 0.39 else { return false }
            if let thumb = j[.thumb], thumb.distance(tip) < scale * 0.46 { return false }
            var hidden = 0
            for (root,pip,dip,end) in [(Joint.indexBase,Joint.indexPIP,Joint.indexDIP,Joint.index),
                                      (.ringBase,.ringPIP,.ringDIP,.ring),(.littleBase,.littlePIP,.littleDIP,.little)] {
                guard j[root] != nil, let bent = j[pip], along(tip,bent) > 0.16 else { return false }
                if let folded = j[end] {
                    guard along(folded,bent) < 0.10, along(tip,folded) > 0.20 else { return false }
                } else {
                    guard hidden == 0, let distal = j[dip], along(distal,bent) < -0.02 else { return false }
                    hidden += 1
                }
            }
            return true
        }()
        return Hand(palm: palm, scale: scale, grip: grip, gap: gap,
                    open: count >= 3 && gap > 0.49 && i != false,
                    victory: peace,
                    pointing: i == true && m == false && r == false && l == false && gap > 0.52,
                    joints:j, fist:curled && reaches && i != false,
                    pinchReachable:tapOutsideFist && !raised && !peace && !surfer,middleGap:middleGap,middleRaised:raised,
                    threeRaised:m == true && r == true && l == true,surfer:surfer)
    }
}

struct Options: Codable, Equatable {
    var speed = 1.0
    var invertScroll = false
    var invertSpaces = false
    var spaces = true
    var zoom = true
    var horizontalZoom = false
    var voice = true
    var pointer = false
    // A missing key in existing 1.6 preferences retains every other setting.
    var secondaryTap: Bool?
    var rightClickEnabled: Bool {
        get { secondaryTap ?? true }
        set { secondaryTap = newValue }
    }
    var regionShots: Bool?
    var screenshotsEnabled: Bool {
        get { regionShots ?? true }
        set { regionShots = newValue }
    }
    var minimizeWindow: Bool?
    var minimizeEnabled: Bool {
        get { minimizeWindow ?? true }
        set { minimizeWindow = newValue }
    }
}

enum Action: Equatable {
    case scroll(Int32)
    case space(Int) // +1 = desktop on right
    case zoom(Int)
    case voice
    case minimize
    case lock(Bool)
    case move(Point) // Normalized display coordinates
}

struct Feedback {
    var title: String
    var progress: Double = 0
    var action: Action? = nil
    init(_ title: String, _ action: Action? = nil, progress: Double = 0) {
        self.title = title
        self.progress = min(1, max(0, progress))
        self.action = action
    }
}

struct Recognizer {
    private struct Sample { let t: Double; let p: Point }
    private enum Axis { case pending, cancelled, horizontal }
    private struct Drag {
        var start: Point
        var filtered: Point
        var anchor: Point
        var axis = Axis.pending
        var frames = 1
    }
    private var drag: Drag?
    private var spread: Double?
    private var zoomLookback = -100.0
    private var preventSingleUntil = -100.0
    private var samples = [Sample]()
    private var lastSwipe = -100.0
    private var lastTime = -100.0
    private var selection: Tracking?
    private(set) var active: Hand?
    private var other: Hand?
    private var voiceStart: Sample?
    private var voiceLatch = false
    private var lastVoice = -100.0
    private var lockStart: (Double, Point, Point)?
    private var lockLatch = false
    private var lastBothOpen = -100.0
    private var lastSurfer = -100.0
    private var pointerStart: Double?
    private var pointerPos: Point?
    private(set) var locked = false

    mutating func setLocked(_ value: Bool) {
        resetTracking()
        locked = value
        lockLatch = true
    }

    mutating func resetTracking() {
        drag = nil; spread = nil; samples.removeAll(keepingCapacity: true)
        voiceStart = nil; lockStart = nil; active = nil; other = nil
        pointerStart = nil; pointerPos = nil
    }

    // Follow the previous palm across changes in detection order. Handedness is
    // just a hint in Either mode, as it can flicker when fingers overlap.
    private func cost(_ candidate: Hand, _ old: Hand) -> Double {
        var distance = candidate.palm.distance(old.palm)
        if let side = old.side, let detected = candidate.side, side != detected { distance += 0.075 }
        if let p = candidate.grip, let q = old.grip { distance += min(0.06, 0.3 * p.distance(q)) }
        return distance
    }

    private func priority(_ h: Hand, _ o: Options) -> Int {
        if h.pinched() { return 4 }
        if o.voice && h.surfer { return 3 }
        if o.pointer && h.pointing { return 2 }
        return h.open ? 1 : 0
    }

    private mutating func choose(_ hands: [Hand], _ o: Options) -> Hand {
        var first = hands[0]
        var second: Hand? = hands.count > 1 ? hands[1] : nil
        var continuing = false
        if let old = active {
            if let b = second {
                // Match the pair as a whole, including when their X order flips.
                let direct = cost(first,old) + (other.map { cost(b,$0) } ?? 0)
                let swapped = cost(b,old) + (other.map { cost(first,$0) } ?? 0)
                if swapped < direct { second = first; first = b }
            }
            continuing = old.palm.distance(first.palm) < max(0.21, old.scale * 1.55)
            if old.surfer && old.side != first.side { continuing = false }
            if second == nil, let previousOther = other, cost(first,previousOther) + 0.035 < cost(first,old) {
                continuing = false
            }
        }
        if let b = second {
            var takeOther = priority(b,o) > priority(first,o)
            if continuing, let old = active {
                if let d = drag, first.pinched(continuing:true) {
                    // Keep ownership of an established lateral zoom.
                    takeOther = false
                    if d.axis == .pending, b.pinched(), let before = other, before.pinched(),
                       let p = before.grip, let q = b.grip, let held = first.grip,
                       d.start.distance(held) < 0.008 && p.distance(q) > 0.014 {
                        takeOther = true
                    }
                } else if first.open && b.open, let before = other,
                          first.palm.distance(old.palm) < 0.009 && b.palm.distance(before.palm) > 0.021 {
                    takeOther = true
                }
            } else if priority(b,o) == priority(first,o) {
                takeOther = b.scale > first.scale
            }
            if takeOther { second = first; first = b; continuing = false }
        }
        if !continuing { resetTracking() }
        active = first; other = second
        return first
    }

    mutating func step(_ input: [Hand], at t: Double, aspect: Double, options o: Options,
                       tracking: Tracking = Tracking()) -> Feedback {
        let dt = t - lastTime
        lastTime = t
        if dt > 0.22 || dt <= 0 { resetTracking() }
        if tracking != selection {
            resetTracking()
            selection = tracking
            preventSingleUntil = -100; lastBothOpen = -100
            lockLatch = false
        }
        if t - lastBothOpen > 0.42 { lockLatch = false }
        if t - lastSurfer > 0.40 { voiceLatch = false }

        let dual = tracking.mode == .both
        let required = dual ? nil : tracking.side
        let hands = input.filter { required == nil || $0.side == required }.sorted { $0.palm.x < $1.palm.x }
        if dual && hands.count == 2 && hands.allSatisfy(\.open) && hands[0].palm.distance(hands[1].palm) > 0.22 {
            lastBothOpen = t
            drag = nil; spread = nil; samples.removeAll(); voiceStart = nil
            active = nil; other = nil; pointerStart = nil; pointerPos = nil
            let a = hands[0].palm, b = hands[1].palm
            if lockLatch { return Feedback(locked ? "Locked • lower hands" : "Ready • lower hands") }
            if let mark = lockStart, a.distance(mark.1) < 0.10, b.distance(mark.2) < 0.10 {
                let progress = (t - mark.0) / 0.95
                if progress >= 1 {
                    setLocked(!locked)
                    preventSingleUntil = t + 0.5
                    return Feedback(locked ? "Gestures locked" : "Gestures unlocked", .lock(locked))
                }
                return Feedback(locked ? "Hold to unlock" : "Hold to lock", progress: progress)
            }
            lockStart = (t,a,b)
            return Feedback(locked ? "Hold to unlock" : "Hold to lock")
        }
        lockStart = nil
        if locked { return Feedback(dual ? "Locked • show both palms" : "Locked • click Unlock") }
        guard !hands.isEmpty else {
            if let start = voiceStart, o.voice, t-lastSurfer < 0.105 {
                // A missed frame pauses the hold. Only a visible sign can fire.
                voiceStart = Sample(t:start.t+dt,p:start.p)
                return Feedback("Hold surfer sign")
            }
            if let last = samples.last, t-last.t < 0.11, active?.open == true {
                return Feedback("Open palm")
            }
            resetTracking()
            if let required { return Feedback("Show your " + required.rawValue + " hand") }
            return Feedback("Show a hand")
        }

        // A second detection alone is never grounds for cancelling a drag.
        if dual && o.zoom && hands.count == 2 && hands.allSatisfy({ $0.pinched(continuing:spread != nil) }),
           let a = hands[0].grip, let b = hands[1].grip {
            let oldSpread = spread
            resetTracking()
            preventSingleUntil = t + 0.24
            let distance = a.distance(b)
            guard let baseline = oldSpread, abs(distance - baseline) < 0.30 else {
                spread = distance
                return Feedback("Spread or close hands")
            }
            spread = baseline
            let delta = distance - baseline
            if abs(delta) >= 0.072 && t - zoomLookback > 0.155 {
                spread = distance; zoomLookback = t
                return Feedback(delta > 0 ? "Zoom in" : "Zoom out", .zoom(delta > 0 ? 1 : -1))
            }
            return Feedback("Two-hand zoom")
        }
        spread = nil
        let h = choose(hands,o)
        if t < preventSingleUntil { return Feedback("Ready") }

        if o.horizontalZoom && o.zoom, h.pinched(continuing:drag != nil), let p = h.grip {
            samples.removeAll(); voiceStart = nil; pointerStart = nil; pointerPos = nil
            guard var d = drag, p.distance(d.filtered) < max(0.18, h.scale * 1.5) else {
                drag = Drag(start:p, filtered:p, anchor:p)
                return Feedback("Pinched")
            }
            d.frames += 1
            let alpha = max(0.34, min(0.86, 1 - exp(-dt / 0.042)))
            d.filtered = d.filtered.toward(p, alpha)
            let dx = abs(d.filtered.x - d.start.x), dy = abs(d.filtered.y - d.start.y)
            if d.axis == .pending && d.frames >= 3 {
                if dy > 0.012 && dy > dx * 1.08 {
                    d.axis = .cancelled
                } else if dx > 0.032 && dx > dy * 1.65 {
                    d.axis = .horizontal
                } else if dy >= 0.036 { d.axis = .cancelled }
            }
            defer { drag = d }
            switch d.axis {
            case .pending: return Feedback("Pinched")
            // A lateral middle pinch can still zoom if explicitly enabled.
            // Vertical pinch travel must never become a wheel event.
            case .cancelled: return Feedback("Pinched")
            case .horizontal:
                let delta = d.filtered.x - d.anchor.x
                if abs(delta) >= 0.068 && t - zoomLookback > 0.16 {
                    d.anchor = d.filtered; zoomLookback = t
                    return Feedback(delta > 0 ? "Zoom in" : "Zoom out", .zoom(delta > 0 ? 1 : -1))
                }
                return Feedback("Pinch zoom")
            }
        }
        if drag != nil { preventSingleUntil = t + 0.105 }
        drag = nil
        if o.voice && h.surfer {
            samples.removeAll(); pointerStart = nil; pointerPos = nil; lastSurfer = t
            if voiceLatch || t - lastVoice < 1.35 { return Feedback("Lower your hand") }
            if let mark = voiceStart, mark.p.distance(h.palm) < 0.115 {
                let progress = (t - mark.t) / 0.48
                if progress >= 1 {
                    voiceLatch = true; lastVoice = t; voiceStart = nil
                    return Feedback("Skydive shortcut", .voice)
                }
                return Feedback("Hold surfer sign", progress: progress)
            }
            voiceStart = Sample(t:t, p:h.palm)
            return Feedback("Hold surfer sign")
        }
        voiceStart = nil

        if o.pointer && h.pointing, let p = h.joints[.index] {
            samples.removeAll()
            if pointerStart == nil { pointerStart = t }
            let target = Point(min(1,max(0,(p.x / aspect - 0.19) / 0.62)),
                               min(1,max(0,(0.84 - p.y) / 0.60)))
            let smoothed = (pointerPos ?? target).toward(target, 0.36)
            pointerPos = smoothed
            guard t - (pointerStart ?? t) > 0.16 else { return Feedback("Point to aim") }
            return Feedback("Moving pointer", .move(smoothed))
        }
        pointerPos = nil; pointerStart = nil

        guard h.open && o.spaces && t - lastSwipe >= 0.90 && t - lastBothOpen > 0.35 else {
            samples.removeAll()
            return Feedback(h.open ? "Open palm" : "Hand detected")
        }
        // Score a sliding window rather than the oldest sample. A pause
        // before the sweep no longer eats the gesture. Distances use palm size.
        samples.removeAll { t - $0.t > 0.46 }
        samples.append(Sample(t:t, p:h.palm))
        guard samples.count >= 4 else { return Feedback("Open palm") }
        let requiredTravel = min(0.24,max(0.145,1.02*h.scale))
        var path = 0.0, low = h.palm.y, high = low, peak = 0.0
        for k in stride(from:samples.count-2,through:0,by:-1) {
            let s = samples[k]
            let dx = h.palm.x - s.p.x, distance = abs(dx), duration = t - s.t
            let delta = abs(samples[k+1].p.x - s.p.x)
            peak = max(peak,delta)
            path += delta
            low = min(low,s.p.y); high = max(high,s.p.y)
            guard k <= samples.count-4, duration >= 0.085, distance >= requiredTravel,
                  distance >= 1.67*(high-low), distance >= path*0.76,
                  peak < distance*0.68, distance/duration >= 0.52 else { continue }
            let direction = (dx < 0 ? 1 : -1) * (o.invertSpaces ? -1 : 1)
            samples.removeAll(); lastSwipe = t
            return Feedback(direction > 0 ? "Next desktop" : "Previous desktop", .space(direction))
        }
        return Feedback("Open palm")
    }
}
