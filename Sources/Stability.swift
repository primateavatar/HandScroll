import Foundation

enum Stability:String,CaseIterable {
    case off = "Off", balanced = "Auto", strong = "Strong"
    var multiplier:Double { self == .strong ? 1.24 : 1 }
}

// Only these four numbers persist, separately for each hand. Units are
// fractions of the fitted screen at 1x and seconds, independent of frame rate.
struct SteadyProfile:Codable,Equatable {
    let radius:Point
    let window:Point
    var valid:Bool {
        [radius.x,radius.y].allSatisfy { (0.0005...0.030).contains($0) }
        && [window.x,window.y].allSatisfy { (0.065...0.28).contains($0) }
    }
    static func estimate(_ noise:Double) -> Self {
        let r = min(0.014,max(0.0012,noise*1.65))
        return Self(radius:Point(r,r),window:Point(0.114,0.114))
    }
}

struct SteadyMeasurement {
    struct Sample { var time:Double; var position:Point }
    private var samples:[Sample] = []
    static let duration = 2.5
    private(set) var progress = 0.0
    private(set) var message = "Extend your thumb and index"
    mutating func interrupt(_ t:Double) {
        // Tolerate a single missing landmark, never bridge a prolonged loss.
        if let last = samples.last, t-last.time > 0.14 || t <= last.time {
            samples = []; progress = 0
        }
        message = "Keep your L shape in view"
    }
    mutating func add(_ p:Point,time t:Double) -> SteadyProfile? {
        guard t.isFinite, p.x.isFinite,p.y.isFinite else { self = Self(); return nil }
        if let last = samples.last, t-last.time > 0.14 || t <= last.time {
            samples = []; progress = 0
        }
        if let start = samples.first, p.distance(start.position) > 0.105 {
            samples = []; progress = 0
        }
        samples.append(Sample(time:t,position:p))
        let start = samples[0].time
        progress = min(1,(t-start)/Self.duration)
        message = "Measuring movement…"
        guard progress >= 1 else { return nil }
        // Ignore acquisition and the user's initial aiming correction.
        let hold = samples.filter { $0.time >= start+0.25 }
        guard hold.count >= 22, let x = Self.measure(hold,\.x), let y = Self.measure(hold,\.y) else {
            samples = []; progress = 0
            message = "Keep your hand in one place and try again"
            return nil
        }
        samples = []
        return SteadyProfile(radius:Point(x.radius,y.radius),window:Point(x.window,y.window))
    }
    private static func measure(_ points:[Sample], _ key:KeyPath<Point,Double>) -> (radius:Double,window:Double)? {
        let times = points.map { $0.time-points[0].time }
        let input = points.map { $0.position[keyPath:key] }
        let n = input.count
        func percentile(_ xs:[Double],_ q:Double) -> Double { xs.sorted()[Int(Double(xs.count-1)*q)] }
        let start = percentile(Array(input.prefix(n/4)),0.5)
        let end = percentile(Array(input.suffix(n/4)),0.5)
        guard abs(end-start) < 0.048 else { return nil }
        let slope = (end-start)/max(0.1,times[n*7/8]-times[n/8])
        let detrended = zip(input,times).map { $0 - slope * $1 }
        let center = percentile(detrended,0.5)
        let residual = detrended.map { $0-center }
        let spread = percentile(residual.map(abs),0.83)
        guard spread < 0.042 else { return nil }
        let radius = min(0.030,max(0.0008,spread))
        // Find a repeatable opposing swing followed by a return. Compare by
        // elapsed time, so a dropped or late camera frame does not change pitch.
        let values = residual.map { min(1.7,max(-1.7,$0/radius)) }
        let spacing = times[n-1]/Double(n-1)
        func correlation(_ lag:Double) -> Double {
            var j = 1, score = 0.0, power = 0.0
            for i in times.indices {
                let t = times[i] + lag
                while j < n && times[j] < t { j += 1 }
                if j == n { break }
                let fraction = (t-times[j-1])/max(0.00001,times[j]-times[j-1])
                let v = values[j-1]+(values[j]-values[j-1])*fraction
                score += 2*values[i]*v
                power += values[i]*values[i]+v*v
            }
            return power > 0.001 ? score/power : 0
        }
        var window = 0.114, best = 0.0
        for period in stride(from:max(0.076,spacing*2.4),through:0.275,by:0.004) {
            let against = correlation(period/2), repeatability = correlation(period)
            let strength = repeatability-against
            if against < -0.33 && repeatability > 0.37 && strength > best+0.06 {
                window = period; best = strength
            }
        }
        return (radius,window)
    }
}

// A short time-weighted average cancels repeated side-to-side motion. When
// motion exceeds the learned range, ease immediately onto the fast path.
// Keep horizontal and vertical filtering independent on a diagonal move.
struct SteadyFilter {
    private struct Axis {
        private var values:[(t:Double,v:Double)] = []
        private var last:Double?
        private var trend = 0.0
        private var sustained = 0.0
        mutating func update(_ raw:Double,time:Double,radius:Double,window:Double,strong:Bool,precision:Bool) -> Double {
            let dt = time - (values.last?.t ?? time)
            guard let old = last, dt > 0, dt < 0.145 else {
                values = [(time,raw)]; last = raw; trend = 0; sustained = 0; return raw
            }
            let cutoff = time-window
            while values.count > 1 && values[1].t <= cutoff { values.removeFirst() }
            values.append((time,raw))
            var area = 0.0
            var a = values[0]
            let begin = max(cutoff,a.t)
            var first = a.v, lo = raw, hi = raw
            for b in values.dropFirst() {
                let left = max(a.t,begin)
                let x = a.v+(b.v-a.v)*(left-a.t)/max(0.00001,b.t-a.t)
                if left == begin { first = x }
                lo = min(lo,x); hi = max(hi,x)
                area += (x+b.v)*0.5*(b.t-left)
                a = b
            }
            let mean = area/max(0.00001,time-begin)
            let r = max(0.001,radius)
            // Displacement over a complete cycle rejects the repeating
            // component, even when steering slowly. Restore the average's
            // half-window delay only during consistent movement.
            let span = time-begin
            let delta = raw-first
            trend += (delta-trend)*(1-exp(-dt/0.030))
            let travel = abs(trend)/r
            // A small but persistent change also counts as intent. Otherwise
            // a large learned radius would swallow slow aiming corrections.
            sustained += (delta/window-sustained)*(1-exp(-dt/0.105))
            let drift = trend*sustained > 0 ? (abs(sustained)-0.074)/0.135 : 0
            let u = min(1,max(0,(travel-0.60)/1.22,drift))
            let moving = u*u*(3-2*u)
            let fast = min(1,max(0,(abs(raw-old)/r-2.8)/3))
            let amount = max(moving,fast)
            let desired = mean+0.5*trend*moving
            // Never predict more than one shake radius beyond the latest
            // observation. Keep a turn or sudden stop within the recent path.
            let reach = r*1.15
            let bounded = min(hi,raw+reach,max(lo,raw-reach,desired))
            let intent = bounded+(raw-bounded)*fast
            let quiet = min(0.0012,r*(strong ? 0.10 : 0.068))
            let still = (strong ? 0.091 : 0.057)*(precision ? 1.22 : 1)
            let tau = still+(0.016-still)*amount
            let response = 1-exp(-dt/tau)
            var next = old
            if abs(intent-old) > quiet || amount > 0.1 || span < window*0.8 {
                next = old+(intent-old)*response
            }
            if abs(delta) > 7*r && abs(raw-values[values.count-2].v) > 4.8*r {
                values = [(time,raw)]; trend = 0; sustained = 0
            }
            if (raw == 0 || raw == 1) && abs(raw-next) < max(quiet,0.0009) { next = raw }
            if abs(next-old) < 0.00018 && next != 0 && next != 1 { next = old }
            last = next
            return next
        }
    }
    private var horizontal = Axis(), vertical = Axis()
    mutating func update(_ point:Point,at time:Double,profile:SteadyProfile,gain:Double,
                         mode:Stability,precision:Bool) -> Point {
        guard mode != .off else { self = SteadyFilter(); return point }
        let scale = gain*mode.multiplier
        let x = horizontal.update(point.x,time:time,radius:profile.radius.x*scale,window:profile.window.x,
                                  strong:mode == .strong,precision:precision)
        let y = vertical.update(point.y,time:time,radius:profile.radius.y*scale,window:profile.window.y,
                                strong:mode == .strong,precision:precision)
        return Point(x,y).unit
    }
}
