import Foundation

// The overlay and capture use the same integer rectangle in display points.
struct ShotPreview: Equatable {
    enum Stage { case joined, framing, ready, releaseOther, tracking }
    let rect: CGRect
    let stage: Stage
    let leftHigh: Bool
    var valid: Bool { rect.width >= 28 && rect.height >= 28 }
    var instruction: String {
        switch stage {
        case .joined: return "Pull to opposite corners"
        case .framing:
            if rect.height < 28 && rect.width >= 28 { return "Move one pinch up or down" }
            if rect.width < 28 && rect.height >= 28 { return "Move one pinch sideways" }
            return "Pull a little farther"
        case .ready: return "Release both to save"
        case .releaseOther: return "Release the other pinch"
        case .tracking: return "Keep your hands in view"
        }
    }
}

enum ShotAction: Equatable {
    case idle, joining, preview(ShotPreview), capture(CGRect), cancel
}

struct ScreenSelection {
    // Use thumb/index midpoints for contact. Once engaged, the palms provide
    // continuity through changing hand labels, overlapping fingertips and release.
    private struct Corner {
        var palm: Point
        let startPalm: Point
        let startGrip: Point
        let scale: Double
        let release: Double
        var delta = Point(0,0)
        var lastSeen: Double
        var opening: Double?
        var released = false

        init(_ hand:Hand,grip:Point,fit:Calibration,at t:Double) {
            palm = hand.palm; startPalm = hand.palm; startGrip = grip
            lastSeen = t; scale = hand.scale
            release = min(0.64,max(fit.press+0.14,fit.release-0.035))
        }
        mutating func observe(_ hand:Hand,at t:Double) {
            guard !released, let grip = hand.grip, hand.gap.isFinite,
                  grip.x.isFinite, grip.y.isFinite else { return }
            let dt = t-lastSeen
            lastSeen = t
            palm = hand.palm
            if hand.gap >= release || (hand.open && hand.gap > 0.51) {
                // The first opening freezes the displayed rectangle. Require a
                // second observed opening before counting a release.
                if let began = opening { released = t-began >= 0.026 }
                else { opening = t }
                return
            }
            opening = nil
            let motion = ((grip-startGrip)*0.70) + ((hand.palm-startPalm)*0.30)
            // One axis must not wake up the other when a corner moves.
            let deadband = max(0.0016,scale*0.012)
            func track(_ old:Double,_ target:Double) -> Double {
                let change = target-old
                guard abs(change) > deadband else { return old }
                let tau = 0.016 + 0.054/(1+pow(change/0.013,2))
                return old+change*(1-exp(-dt/tau))
            }
            delta = Point(track(delta.x,motion.x),track(delta.y,motion.y))
        }
    }

    private var corners = [Corner]()
    private var connection:Double?
    private var began = 0.0
    private var previous = -Double.infinity
    private var origin = Point(0.5,0.5)
    private var span = Point(1,1)
    private var closest = Double.infinity
    private var framing = false
    private var shown = CGRect.zero
    private var leftHigh = true
    private var opened:Double?
    private var disarmed = false
    var active:Bool { !corners.isEmpty }
    var busy:Bool { active || connection != nil }

    mutating func cancel() {
        let wait = active || disarmed
        self = ScreenSelection()
        disarmed = wait
    }
    private mutating func finish(_ result:ShotAction) -> ShotAction {
        cancel()
        return result
    }
    private func preview(_ stage:ShotPreview.Stage) -> ShotAction {
        .preview(ShotPreview(rect:shown,stage:stage,leftHigh:leftHigh))
    }

    private static func pinched(_ hand:Hand,_ fit:Calibration) -> Bool {
        guard let grip = hand.grip, grip.x.isFinite, grip.y.isFinite,
              hand.gap.isFinite, hand.gap >= 0, hand.scale > 0.04, hand.scale < 0.65,
              !hand.open, !hand.victory, !hand.surfer, !hand.middleRaised else { return false }
        // The two pinches can hide each other's fingertips. Allow a little
        // more uncertainty than a click, but never infer contact from a fist.
        return hand.gap <= min(0.48,max(0.36,fit.press+0.045)) &&
               (hand.pinchReachable || grip.distance(hand.palm) > hand.scale*0.42)
    }

    // Grip coordinates are mirrored, in camera-height units with Y up.
    // Keep a small neutral zone for a natural centred start. The one-hand
    // palm calibration can sit far to one side, so use it for travel only.
    private mutating func placeContact(_ grip:Point, aspect:Double, size:CGSize) {
        func axis(_ d:Double) -> Double {
            let travel = min(0.45,max(0,abs(d)-0.016)*1.35)
            return d < 0 ? 0.5-travel : 0.5+travel
        }
        origin = Point(axis(grip.x/aspect-0.5),axis(0.46-grip.y))
        shown = CGRect(x:(origin.x*size.width).rounded(),y:(origin.y*size.height).rounded(),width:0,height:0)
    }

    private mutating func begin(_ hands:[Hand], at t:Double,aspect:Double,size:CGSize,
                                profiles:Profiles,allowZoom:Bool) -> ShotAction {
        guard hands.count == 2 else {
            if let connection, t-connection < 0.18 { return .joining }
            connection = nil
            return .idle
        }
        let pair = hands.sorted { $0.palm.x < $1.palm.x }
        let a = pair[0], b = pair[1]
        let fits = [profiles.forHand(.left),profiles.forHand(.right)]
        guard let l = a.grip,let r = b.grip,Self.pinched(a,fits[0]),Self.pinched(b,fits[1]) else {
            connection = nil
            return .idle
        }
        let scale = (a.scale+b.scale)/2
        let distance = l.distance(r)
        let centre = l.toward(r,0.5)
        guard abs(centre.x/aspect-0.5) <= 0.32, a.palm.distance(b.palm) > scale*0.42,
              min(a.scale,b.scale) > 0.48*max(a.scale,b.scale) else {
            connection = nil
            return .idle
        }
        let contact = min(0.094,max(0.040,scale*0.49))
        guard distance <= contact else {
            // Reserve only the last part of the approach. Two pinches that
            // start apart still zoom normally in Both mode.
            if distance <= contact*2.15 || !allowZoom {
                connection = t
                return .joining
            }
            connection = nil
            return .idle
        }
        // Both pinches are visible together. No L pose or dwell is needed.
        connection = nil; began = t; closest = distance
        corners = [Corner(a,grip:l,fit:fits[0],at:t),Corner(b,grip:r,fit:fits[1],at:t)]
        let widths = fits.map { $0.corners[0].distance($0.corners[1]) }
        let heights = fits.map { $0.corners[0].distance($0.corners[3]) }
        span = Point(aspect*min(0.63,max(0.32,(widths[0]+widths[1])*0.8)),
                     min(0.54,max(0.24,(heights[0]+heights[1])*0.5)))
        placeContact(centre,aspect:aspect,size:size)
        return preview(.joined)
    }

    // Use proximity rather than Vision's handedness, which can flip at contact.
    // A single observation is never applied to both hands.
    private func match(_ hands:[Hand]) -> [Hand?] {
        var out:[Hand?] = [nil,nil]
        if hands.count == 2 {
            let straight = hands[0].palm.distance(corners[0].palm)+hands[1].palm.distance(corners[1].palm)
            let swapped = hands[1].palm.distance(corners[0].palm)+hands[0].palm.distance(corners[1].palm)
            let first = straight <= swapped ? 0 : 1
            out = [hands[first],hands[1-first]]
        } else if let hand = hands.first {
            let d0 = hand.palm.distance(corners[0].palm), d1 = hand.palm.distance(corners[1].palm)
            if abs(d0-d1) > 0.032 { out[d0 < d1 ? 0 : 1] = hand }
        }
        for i in 0...1 {
            guard let hand = out[i] else { continue }
            let distance = hand.palm.distance(corners[i].palm)
            if distance > min(0.34,max(0.155,1.58*corners[i].scale)) || !hand.gap.isFinite ||
               hand.grip == nil || !(0.45...2.1).contains(hand.scale/corners[i].scale) {
                out[i] = nil
            }
        }
        return out
    }

    private mutating func resize(_ size:CGSize) -> ShotAction {
        let a = corners[0].delta, b = corners[1].delta
        let dx = b.x-a.x, dy = a.y-b.y
        let threshold = min(0.067,max(0.034,(corners[0].scale+corners[1].scale)*0.14))
        // Either axis can start a pull. Never infer one dimension from the
        // other or latch an aspect ratio based on the first few frames.
        if !framing {
            guard hypot(dx,dy) > threshold else { return preview(.joined) }
            framing = true
        }
        let middle = a.toward(b,0.5)
        let cx = (origin.x+middle.x/span.x)*size.width
        let cy = (origin.y-middle.y/span.y)*size.height
        let width = min(size.width,abs(dx)*size.width/span.x).rounded()
        let height = min(size.height,abs(dy)*size.height/span.y).rounded()
        leftHigh = (dx >= 0) == (dy >= 0)
        // Move both hands to translate, keeping size constant against an edge.
        shown = CGRect(x:min(size.width-width,max(0,cx-width/2)).rounded(),
                       y:min(size.height-height,max(0,cy-height/2)).rounded(),width:width,height:height)
        return preview(width >= 28 && height >= 28 ? .ready : .framing)
    }

    mutating func step(_ hands:[Hand], at t:Double, aspect:Double, size:CGSize,
                       profiles:Profiles, available:Bool = true, allowZoom:Bool = true) -> ShotAction {
        let dt = t-previous
        previous = t
        guard available, t.isFinite, aspect.isFinite, aspect > 0.5,
              size.width > 0, size.height > 0 else { return finish(active ? .cancel : .idle) }
        if disarmed {
            if hands.count < 2 || hands.contains(where:{ $0.gap.isFinite && $0.gap >= 0.55 }) {
                disarmed = false
            }
            return .idle
        }
        if dt <= 0 || dt > 0.36 {
            if active { return finish(.cancel) }
            connection = nil
        }
        guard active else { return begin(hands,at:t,aspect:aspect,size:size,profiles:profiles,allowZoom:allowZoom) }
        guard t-began < (!framing ? 5 : 30) else { return finish(.cancel) }

        let matched = match(hands)
        let lostAfter = !framing ? 0.58 : 0.34
        guard corners.allSatisfy({ $0.released || t-$0.lastSeen <= lostAfter }) else { return finish(.cancel) }
        // The first close sighting may precede physical contact. Use the
        // closest measured pinch pair as zero, never two separate fits.
        if !framing, let a = matched[0], let b = matched[1], let l = a.grip, let r = b.grip,
           l.distance(r)+0.004 < closest, Self.pinched(a,profiles.forHand(.left)), Self.pinched(b,profiles.forHand(.right)) {
            closest = l.distance(r)
            placeContact(l.toward(r,0.5),aspect:aspect,size:size)
            corners = [Corner(a,grip:l,fit:profiles.forHand(.left),at:t),
                       Corner(b,grip:r,fit:profiles.forHand(.right),at:t)]
            return preview(.joined)
        }
        for i in 0...1 where !corners[i].released {
            if let h = matched[i] { corners[i].observe(h,at:t) }
        }
        // A lost hand is never a release. A hand that has already visibly
        // opened may leave before the other hand lets go.
        if corners.allSatisfy(\.released) {
            guard framing,shown.width >= 28,shown.height >= 28 else { return finish(.cancel) }
            return finish(.capture(shown))
        }
        if corners.contains(where:{ $0.opening != nil }) {
            if opened == nil { opened = t }
            if t-(opened ?? t) > 2.5 || (!framing && corners.contains(where:\.released)) {
                return finish(.cancel)
            }
            return preview(!framing ? .joined : (shown.width >= 28 && shown.height >= 28 ? .releaseOther : .framing))
        }
        opened = nil
        if corners.contains(where:{ t-$0.lastSeen > 0.001 }) {
            if corners.contains(where:{ t-$0.lastSeen > (!framing ? 0.36 : 0.15) }) { return preview(.tracking) }
            return preview(!framing ? .joined : (shown.width >= 28 && shown.height >= 28 ? .ready : .framing))
        }
        return resize(size)
    }
}
