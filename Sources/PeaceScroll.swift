import Foundation

// The V is a clutch. Hold the screen point fixed, measure only vertical palm
// travel and express velocity in camera heights per second, independent of FPS.
struct PeaceScroll {
    let anchor: Point
    private(set) var hand: Hand
    private let gain: Double
    private let slack: Double
    private var time: Double
    private var filtered: Double
    private var reference: Double
    private var fraction = 0.0
    private var released: Double?
    private struct Sample {
        let time: Double
        let y: Double
    }
    private var samples: [Sample]
    private var launch: (time:Double, speed:Double)?
    private var glide: (start:Double, speed:Double, y:Double)?

    init(_ hand:Hand, at t:Double, anchor:Point, options:Options) {
        self.hand = hand
        self.anchor = anchor
        gain = min(2.2,max(0.4,options.speed)) * (options.invertScroll ? 1 : -1)
        slack = min(0.0036,max(0.0018,hand.scale * 0.016))
        time = t
        filtered = hand.palm.y
        reference = filtered
        samples = [Sample(time:t,y:filtered)]
    }

    private mutating func frame(_ pixels:Double = 0) -> InteractionFrame {
        // Carry subpixel motion rather than imposing a minimum finger speed.
        fraction += pixels
        let amount = Int32(fraction.rounded())
        fraction -= Double(amount)
        let message = glide == nil ? "Scrolling" : "Gliding"
        return InteractionFrame(cursor:CursorFrame(phase:.scrolling,position:anchor),
                                gesture:Feedback(message,amount == 0 ? nil : .scroll(amount)),
                                hand:released == nil ? hand : nil)
    }

    // Reject single-sample jumps, tremor and ordinary slow strokes. Require
    // a sustained, directional run and use only velocity close to release.
    private mutating func measure(_ y:Double, _ t:Double, _ dy:Double, _ dt:Double) {
        samples.removeAll { t-$0.time > 0.145 }
        samples.append(Sample(time:t,y:y))
        if let impulse = launch, t-impulse.time > 0.105 || (dy*impulse.speed < 0 && abs(dy) > slack*1.5) {
            launch = nil
        }
        guard samples.count >= 3, abs(dy)/dt > 0.42 else { return }
        let first = samples.first!
        let travel = y-first.y
        let elapsed = t-first.time
        guard elapsed >= 0.052, abs(travel) >= 0.054, travel*dy > 0 else { return }
        var path = 0.0, peak = 0.0
        for i in 1..<samples.count {
            let step = abs(samples[i].y-samples[i-1].y)
            peak = max(peak,step)
            path += step
        }
        let velocity = travel / elapsed
        guard abs(velocity) >= 0.68, abs(travel) > 0.82*path, peak < 0.77*path else { return }
        launch = (t,velocity)
    }

    private mutating func beginGlide(_ t:Double) {
        guard let impulse = launch, t-impulse.time <= 0.112 else { return }
        let speed = gain*impulse.speed*3600
        glide = (time,min(9000,max(-9000,speed)),hand.palm.y)
        launch = nil
    }

    private mutating func coast(_ t:Double, _ dt:Double) -> InteractionFrame? {
        guard let g = glide else { return nil }
        let tau = 0.40
        let remaining = exp(-(t-g.start)/tau)
        guard t-g.start < 1.85 && abs(g.speed)*remaining > 38 else { return nil }
        // Exact exponential integral keeps travel consistent on slower cameras.
        return frame(g.speed*tau*remaining*(exp(dt/tau)-1))
    }

    // Pass nil when the V is lowered. A new V catches a moving page. Switching
    // to an active gesture or moving the physical mouse cancels this whole state.
    mutating func step(_ next:Hand?, at t:Double, options:Options) -> InteractionFrame? {
        let dt = t-time
        guard dt > 0, dt <= 0.14 else { return nil }
        defer { time = t }
        guard let next else {
            if released == nil {
                released = t
                if glide == nil { beginGlide(t) }
            }
            if glide != nil { return coast(t,dt) }
            return t-(released ?? t) < 0.10 ? frame() : nil
        }

        let y = next.palm.y
        let dy = y-hand.palm.y
        let dx = next.palm.x-hand.palm.x
        if released != nil || abs(dy) > 0.012+dt*3.6 || abs(dx) > 0.02+dt*3.6 {
            self = PeaceScroll(next,at:t,anchor:anchor,options:options)
            return frame()
        }
        hand = next
        if let g = glide {
            if abs(y-g.y) < max(0.012,slack*4), let moving = coast(t,dt) { return moving }
            self = PeaceScroll(next,at:t,anchor:anchor,options:options)
            return frame()
        }

        measure(y,t,dy,dt)
        // A sharp finish also works when the fingers stay in a V. Let a
        // deliberate reversal brake immediately rather than fighting it.
        if let impulse = launch, t-impulse.time >= 0.045, abs(dy) < slack {
            beginGlide(t)
            if let moving = coast(t,dt) { return moving }
        }
        // A small sliding hysteresis band suppresses stationary jitter without
        // losing many tiny steps. Fast movement gets less filtering and more gain.
        let speed = abs(dy)/dt
        let tau = 0.011 + 0.037/(1+pow(speed/0.19,2))
        filtered += (y-filtered)*(1-exp(-dt/tau))
        let delta = filtered-reference
        guard abs(delta) > slack else { return frame() }
        let travel = delta - (delta > 0 ? slack : -slack)
        reference += travel
        let rate = abs(travel)/dt
        let sensitivity = 1150 + 1900*rate*rate/(0.34*0.34+rate*rate)
        return frame(min(680,max(-680,travel*sensitivity*gain)))
    }
}
