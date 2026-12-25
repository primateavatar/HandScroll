import Foundation

private func clamp(_ x:Double, _ lo:Double, _ hi:Double) -> Double { min(max(x,lo),hi) }
private func median(_ xs:[Double]) -> Double {
    guard !xs.isEmpty else { return 0 }
    let v = xs.sorted()
    return (v[(v.count-1)/2]+v[v.count/2])/2
}
private func middle(_ ps:[Point]) -> Point { Point(median(ps.map(\.x)),median(ps.map(\.y))) }

// Camera x and y use different scales. Rotation, handles and minimum sizes
// must operate in physical camera-height units before normalising x.
struct ReachBox:Equatable {
    var center:Point
    var width:Double
    var height:Double
    var angle:Double // degrees, positive counterclockwise on the mirrored preview
    let aspect:Double
    var radians:Double { angle * .pi / 180 }
    var across:Point { Point(cos(radians)*width/aspect,sin(radians)*width) }
    var down:Point { Point(sin(radians)*height/aspect,-cos(radians)*height) }
    func camera(_ p:Point) -> Point { center + across*(p.x-0.5) + down*(p.y-0.5) }
    func local(_ p:Point) -> Point {
        let d = p-center, r = across, b = down
        return Calibration.mid + Point(d.cross(b)/r.cross(b),r.cross(d)/r.cross(b))
    }
    var corners:[Point] { Calibration.display.map(camera) }
    var handles:[Point] { corners + [center] }
    static func standard(near p:Point,aspect:Double) -> Self {
        var box = Self(center:p,width:min(0.50,aspect*0.46),height:0.31,angle:0,aspect:aspect)
        box.constrain()
        return box
    }
    mutating func constrain() {
        angle = clamp(angle,-32,32)
        width = clamp(width,0.22,min(1.12,aspect*0.90))
        height = clamp(height,0.17,0.76)
        let r = across, b = down
        let shrink = min(1,0.92/(abs(r.x)+abs(b.x)),0.88/(abs(r.y)+abs(b.y)))
        width *= shrink; height *= shrink
        let halfX = (abs(across.x)+abs(down.x))/2 + 0.036
        let halfY = (abs(across.y)+abs(down.y))/2 + 0.052
        center = Point(clamp(center.x,halfX,1-halfX),clamp(center.y,halfY,1-halfY))
    }
    func dragging(_ handle:Int, delta:Point) -> Self {
        var new = self
        if handle == 4 { new.center = center + delta }
        else if (0..<4).contains(handle) {
            let sign = Calibration.display[handle]
            let localDelta = local(center+delta)-Calibration.mid
            new.width = max(0.22,width*(1+localDelta.x*(sign.x*2-1)))
            new.height = max(0.17,height*(1+localDelta.y*(sign.y*2-1)))
            new.constrain()
            let opposite = (handle+2)%4
            new.center = center + (corners[opposite]-new.corners[opposite])
        }
        new.constrain()
        return new
    }
    func adjusted(_ offsets:[Double]) -> Self {
        // Fit one pair of parallel sides per axis. Use a small reserve at
        // the edge so reaching the menu bar never needs an extra stretch.
        guard offsets.count == 4 else { return self }
        let t = clamp(offsets[0]*0.65+0.012,0,0.045)
        let r = clamp(-offsets[1]*0.65+0.012,0,0.045)
        let b = clamp(-offsets[2]*0.65+0.012,0,0.045)
        let l = clamp(offsets[3]*0.65+0.012,0,0.045)
        var box = self
        box.center = camera(Point(0.5+(l-r)/2,0.5+(t-b)/2))
        box.width *= (1-l-r); box.height *= (1-t-b)
        box.constrain()
        return box
    }
}

struct Perimeter {
    static let names = ["Top","Right","Bottom","Left"]
    static let directions = ["right","down","left","up"]
    // Compare corresponding positions along each edge, independent of the
    // speed of the two laps. A paused hand cannot overweight an endpoint.
    private struct Edge {
        var bins = Array(repeating:[Double](),count:10)
        mutating func add(_ u:Double,_ error:Double) {
            let bin = Int(clamp(floor(u*10),0,9))
            if bins[bin].count < 20 { bins[bin].append(error) }
        }
        var samples:Int { bins.filter { !$0.isEmpty }.count }
        var bias:Double { median(bins.filter { !$0.isEmpty }.map(median)) }
        func difference(_ other:Edge) -> Double {
            let errors = zip(bins,other.bins).compactMap { a,b -> Double? in
                guard !a.isEmpty, !b.isEmpty else { return nil }
                return abs(median(a)-median(b))
            }.sorted()
            guard errors.count >= 5 else { return 1 }
            return errors[Int(Double(errors.count-1)*0.75)]
        }
    }
    private var edges = [Edge](repeating:Edge(),count:8)
    private(set) var index = 0
    private(set) var coverage = 0.0
    private(set) var guide = 0.0
    private(set) var started = false
    private(set) var retry = false
    private(set) var differences = [Double]()
    private(set) var trail:[Point] = []
    private var last = -100.0
    var finished:Bool { index >= 8 }
    var side:Int { index % 4 }
    var lap:Int { min(2,index/4+1) }
    var name:String { Self.names[side] }
    var progress:Double { min(1,(Double(index)+coverage)/8) }
    var start:Point { Calibration.display[side] }
    var end:Point { Calibration.display[(side+1)%4] }
    var target:Point { start.toward(end,guide) }
    var offsets:[Double] { (0..<4).map { (edges[$0].bias + edges[$0+4].bias)/2 } }

    mutating func restartEdge() {
        guard !finished else { return }
        edges[index] = Edge()
        coverage = 0; guide = 0; last = -100; started = false; trail = []
    }
    mutating func sample(_ q:Point,at t:Double) -> String {
        guard !finished else { return "Trace complete" }
        let dt = clamp(t-last,0,0.07)
        last = t
        let along = [q.x,q.y,1-q.x,1-q.y][side]
        let error = [q.y,q.x-1,q.y-1,q.x][side]
        if !started {
            guard q.distance(start) <= 0.115 else {
                return retry ? "\(name) edge differed. Return to the orange ring." : "Move your fist to the ring"
            }
            started = true
        }
        guard abs(error) < 0.135, along >= coverage-0.20, along <= coverage+0.24 else {
            return "Come back to the ring"
        }
        // A pacer that waits when tracking drops out and catches up when
        // the user moves quickly. Actual hand samples drive completion.
        edges[index].add(along,error)
        coverage = clamp(max(along,coverage),0,1)
        guide = min(1,coverage+0.13,max(coverage+0.045,guide+dt*0.60))
        if (trail.last?.distance(q) ?? 1) > 0.009 {
            trail.append(q)
            if trail.count > 320 { trail.removeFirst(24) }
        }
        guard along >= 0.935, abs(error) <= 0.09 else {
            return "Follow the ring " + Self.directions[side]
        }
        if edges[index].samples < 7 {
            retry = true; restartEdge()
            return "Too fast. Trace this edge again."
        }
        if index >= 4 {
            let diff = edges[index].difference(edges[side])
            guard diff <= 0.09 else {
                // Keep the latest lap for this edge only. The other seven
                // edges do not need to be repeated when one side disagrees.
                edges[side] = edges[index]
                retry = true; restartEdge()
                return "Trace the orange edge again"
            }
            differences.append(diff)
        }
        index += 1; retry = false
        if !finished { restartEdge() }
        return finished ? "Trace complete" : (index == 4 ? "One more lap" : "Turn " + Self.directions[side])
    }
}

enum CalibrationStep:Int,CaseIterable {
    case rest,center,edit,trace,squeeze,verify,steady,complete
    var cameraVisible:Bool { rawValue < Self.verify.rawValue }
    var title:String {
        switch self {
        case .rest: return "Rest your elbow"
        case .center: return "Find your natural centre"
        case .edit: return "Set your reach"
        case .trace: return "Trace the box twice"
        case .squeeze: return "Calibrate your click"
        case .verify: return "Check your aim"
        case .steady: return "Learn steady aim"
        case .complete: return "Calibration saved"
        }
    }
    var guide:String {
        switch self {
        case .rest: return "Show a relaxed hand with your wrist in view."
        case .center: return "Make a loose fist with your thumb and index extended. Hold it where you feel comfortable."
        case .edit: return "Drag the centre or corners with your mouse, or aim the dot at a handle and pinch. Keep your elbow relaxed."
        case .trace: return "Keep the L shape. Steer the white dot clockwise around the box. The ring waits for you."
        case .squeeze: return "Bring your fist back to the centre ring. Touch thumb to index and hold."
        case .verify: return "Extend thumb and index. Steer with your fist and hold the dot in each ring."
        case .steady: return "Rest your elbow. Keep your thumb and index extended and hold naturally."
        case .complete: return "Use Practice to try a click or drag."
        }
    }
}

struct Calibrator {
    private struct Sample { let position:Point; let gap:Double; let time:Double }
    private struct Grab { let handle:Int; let source:ReachBox; let start:Point }
    private(set) var step = CalibrationStep.rest
    private(set) var progress = 0.0
    private(set) var hint = "Show your hand"
    private(set) var result = Calibration()
    private(set) var indicator:Point?
    private(set) var raw:Point?
    private(set) var box = ReachBox.standard(near:Calibration.mid,aspect:16/9.0)
    private(set) var trace = Perimeter()
    private(set) var misses:[Double] = []
    private(set) var hover:Int?
    private(set) var manual = false
    private(set) var display:Point
    private var measurement = SteadyMeasurement()
    private(set) var quick = false
    private var natural = Calibration.mid
    private var side:Side?
    private var precision:Bool
    private var samples:[Sample] = []
    private var neutral:[Point] = []
    private var jitter:[Double] = []
    private var grab:Grab?
    private var waitUntil = -1.0
    private var lastTime = -100.0
    private var hoverTime = -100.0
    private var armedAt:Double?
    var held:Int? { grab?.handle }
    var check:Int { misses.count }
    var target:Point? {
        guard step == .verify, let targets = result.targets, targets.indices.contains(check) else { return nil }
        return targets[check]
    }
    var radius:Double { clamp(min(display.x,display.y)*0.044,30,46) }
    var averageMiss:Double { misses.reduce(0,+)/Double(max(1,misses.count)) }

    init(side:Side?,display:Point = Point(1440,900),precision:Bool = false) {
        self.side = side; result.side = side; self.display = display; self.precision = precision
    }
    init(refining fit:Calibration,display:Point) {
        self.init(side:fit.side,display:display)
        quick = true; result = fit; step = .steady
        hint = "Make an L with your thumb and index"
    }
    mutating func skipMeasurement() {
        guard step == .steady, !quick, check == 9 else { return }
        step = .complete; reset("Saved")
    }
    private mutating func reset(_ message:String) {
        samples.removeAll(keepingCapacity:true); armedAt = nil
        progress = 0; hint = message
    }
    private mutating func updateNoise() {
        guard !jitter.isEmpty else { return }
        result.noise = clamp(median(jitter)*0.68,0.0015,0.007)
    }
    mutating func edit() {
        guard !quick, step.rawValue >= CalibrationStep.edit.rawValue, step != .complete else { return }
        step = .edit; trace = Perimeter(); indicator = nil; misses = []; jitter = []
        grab = nil; hover = nil; manual = false; waitUntil = -1
        measurement = SteadyMeasurement(); result.steadiness = nil
        result.targets = nil; result.corrections = []; result.closedGap = 0.12
        reset("Adjust the box or start tracing")
    }
    mutating func adjust(_ newBox:ReachBox,dragging:Bool) {
        guard step == .edit else { return }
        box = newBox; box.constrain(); manual = dragging
        grab = nil; hover = nil; reset("Keep all four corners within reach")
    }
    mutating func recenter() {
        adjust(.standard(near:natural,aspect:box.aspect),dragging:false)
    }
    mutating func beginTrace() {
        guard step == .edit else { return }
        step = .trace; trace = Perimeter(); grab = nil; hover = nil; manual = false
        reset("Move to the top left ring")
    }
    mutating func retryEdge() {
        guard step == .trace else { return }
        trace.restartEdge(); reset("Return to the ring")
    }
    private mutating func fitTrace() {
        let fitted = box.adjusted(trace.offsets)
        result.center = fitted.center; result.corners = fitted.corners
        result.targets = Calibration.grid(for:display)
        guard result.shapeOK else { edit(); hint = "Widen the box and try again"; return }
        step = .squeeze; reset("Return to centre")
    }
    private mutating func editHand(_ p:Point,_ hand:Hand,_ t:Double,aim:Bool) {
        guard !manual else { return }
        if let grip = grab {
            guard hand.grip != nil, hand.gap.isFinite, hand.gap < result.release else {
                grab = nil; hover = nil; reset("Box adjusted"); return
            }
            box = grip.source.dragging(grip.handle,delta:p-grip.start)
            hint = "Release to place"
            return
        }
        if let handle = hover, t-hoverTime < 0.22, hand.grip != nil, hand.pinchReachable,
           hand.gap < result.press, hand.middleGap > hand.gap+0.06,
           box.local(p).distance(handle == 4 ? Calibration.mid : Calibration.display[handle]) < 0.23 {
            grab = Grab(handle:handle,source:box,start:p); reset("Pinched"); return
        }
        guard aim else {
            if t-hoverTime > 0.22 { hover = nil }
            reset("Extend thumb and index to adjust by hand")
            return
        }
        let distances = box.handles.map { hypot((p.x-$0.x)*box.aspect,p.y-$0.y) }
        let closest = distances.indices.min { distances[$0] < distances[$1] }!
        hover = distances[closest] < min(0.058,box.height*0.25) ? closest : nil
        hoverTime = t
        if hover == 0 {
            if armedAt == nil { armedAt = t }
            progress = min(1,(t-(armedAt ?? t))/1.15)
            hint = "Hold to start, pinch to resize"
            if progress >= 1 { beginTrace() }
        } else {
            reset(hover == nil ? "Hold on the top left to start hands-free" : (hover == 4 ? "Pinch to move" : "Pinch to resize"))
        }
    }

    mutating func sample(_ hands:[Hand],aspect:Double,at t:Double) {
        guard step != .complete, t.isFinite, t >= waitUntil else { return }
        let selected = hands.filter { side == nil || $0.side == side }
        guard selected.count == 1, let h = selected.first, (0.65...3.5).contains(aspect),
              h.palm.x.isFinite, h.palm.y.isFinite else {
            indicator = nil; raw = nil; grab = nil; hover = nil
            if step == .steady { measurement.interrupt(t) }
            reset(selected.count > 1 ? "Show one hand" :
                (side.map { "Show your " + $0.rawValue + " hand" } ?? "Keep your wrist visible"))
            return
        }
        if t-lastTime > 0.22 || t <= lastTime {
            reset("Hold still"); indicator = nil; grab = nil; hover = nil
        }
        lastTime = t
        let pos = result.normalized(h,aspect)
        raw = pos
        let aim = (h.pointing || h.fist) && h.grip != nil && (0.52...3.5).contains(h.gap)
            && !h.open && !h.victory && !h.middlePinch(result)
        if step == .steady {
            guard aim else {
                measurement.interrupt(t); hint = measurement.message
                progress = measurement.progress; return
            }
            if side == nil { side = h.side; result.side = h.side }
            // This hold has no moving dot to chase. Sample the unfiltered,
            // unclamped reach before the sensitivity slider can amplify it.
            if let learned = measurement.add(result.project(pos),time:t) {
                result.steadiness = learned
                step = .complete; reset("Saved")
            } else {
                progress = measurement.progress; hint = measurement.message
            }
            return
        }
        if step == .edit { editHand(pos,h,t,aim:aim); return }
        if step == .center || step == .trace || step == .verify {
            guard aim else { indicator = nil; reset("Extend your thumb and index"); return }
        }
        switch step {
        case .rest:
            if h.victory || h.pointing || h.fist { reset("Relax your fingers"); return }
        case .center:
            guard (0.115...0.885).contains(pos.x), (0.15...0.85).contains(pos.y) else {
                reset("Move slightly closer to the middle of the camera view"); return
            }
        case .trace:
            hint = trace.sample(box.local(pos),at:t)
            progress = trace.progress
            if trace.finished { fitTrace() }
            return
        case .squeeze:
            guard result.project(pos).distance(Calibration.mid) < 0.34 else { reset("Move to the centre ring"); return }
            guard h.grip != nil, h.pinchReachable, h.gap >= 0, h.gap <= min(0.405,result.openGap-0.24),
                  h.middleGap > h.gap+0.06 else { reset("Touch thumb to index"); return }
        case .verify:
            // Use display points, not a circle in stretched camera coordinates.
            // No second smoothing filter between the hand and the visible dot.
            let mapped = result.map(h.palm,aspect,gain:1,precision:precision)
            indicator = mapped
            let projected = result.project(pos)
            guard let target, pixelError(mapped,target) <= radius,
                  projected.inside else { reset("Steer into the ring"); return }
        case .edit,.steady,.complete: return
        }
        let gap = step == .rest ? 0 : h.gap
        if let first = samples.first, first.position.distance(pos) > 0.024 ||
            ((step == .center || step == .squeeze) && abs(first.gap-gap) > 0.32) { reset("Hold steady") }
        samples.append(Sample(position:pos,gap:gap,time:t))
        guard let first = samples.first else { return }
        let duration = step == .verify ? 0.32 : (step == .rest ? 0.48 : 0.53)
        progress = clamp((t-first.time)/duration,0,1); hint = "Hold steady"
        guard progress >= 1 && samples.count >= 5 else { return }
        let stable = middle(samples.map(\.position))
        switch step {
        case .rest:
            result.rest = stable; step = .center
        case .center:
            if side == nil { side = h.side; result.side = h.side }
            result.openGap = median(samples.map(\.gap))
            natural = stable; neutral = samples.map(\.position)
            box = .standard(near:stable,aspect:aspect)
            step = .edit
        case .squeeze:
            result.closedGap = median(samples.map(\.gap))
            let neutralMedian = result.project(natural)
            jitter = neutral.map { result.project($0).distance(neutralMedian) }
            updateNoise(); step = .verify
        case .verify:
            guard let target else { return }
            let observed = result.project(stable)
            let mapped = result.map(Point(stable.x*aspect,stable.y),aspect,gain:1,precision:precision)
            let error = pixelError(mapped,target)
            guard error <= radius else { reset("Hold in the ring"); return }
            // Reject a moving pass through the target. Re-sample just this point.
            let scatter = samples.map { pixelError(result.project($0.position),observed) }
            guard median(scatter) < radius*0.50 else { reset("Steady your fist inside the ring"); return }
            let delta = target-mapped
            let weight = min(0.72,0.013/max(0.0001,delta.distance(Point(0,0))))
            result.corrections.append(delta*weight)
            misses.append(error)
            jitter.append(contentsOf:samples.map { result.project($0.position).distance(observed) })
            updateNoise()
            if check == 9 { step = .steady; indicator = nil }
        default: return
        }
        waitUntil = t + (step == .verify ? 0.14 : 0.22)
        reset(step == .complete ? "Saved" : "Get ready")
    }
    private func pixelError(_ a:Point,_ b:Point) -> Double {
        hypot((a.x-b.x)*(display.x-1),(a.y-b.y)*(display.y-1))
    }
}
