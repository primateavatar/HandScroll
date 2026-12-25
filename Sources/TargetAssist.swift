import AppKit
import ApplicationServices
import QuartzCore

struct AssistedAim {
    let point:Point
    var inside = false
}

// Movement is in Quartz points, so the field stays small on large displays.
// Braking is bounded and only applies while approaching. A nudge must stay
// inside the same control, and a departure releases immediately.
struct TargetMotion {
    private(set) var previous:CGPoint?
    private var stamp:Double?
    private var guided:CGPoint?
    private var previousRect:CGRect?
    static func distance(_ p:CGPoint,to rect:CGRect) -> Double {
        hypot(max(0,rect.minX-p.x,p.x-rect.maxX),max(0,rect.minY-p.y,p.y-rect.maxY))
    }
    static func eligible(_ role:String,enabled:Bool,rect:CGRect) -> Bool {
        guard enabled, (9...240).contains(rect.width), (9...66).contains(rect.height),
              rect.minX.isFinite,rect.minY.isFinite else { return false }
        return ["AXButton","AXCheckBox","AXRadioButton","AXPopUpButton","AXMenuButton","AXLink","AXSwitch"].contains(role)
    }
    static func nearest(_ p:CGPoint,_ rects:[CGRect]) -> CGRect? {
        let ranked = rects.map { ($0,distance(p,to:$0)) }.filter { $0.1 <= 15 }.sorted { $0.1 < $1.1 }
        guard let first = ranked.first else { return nil }
        if ranked.count > 1 && ranked[1].1-first.1 < 2 && !first.0.contains(p) { return nil }
        return first.0
    }
    mutating func step(_ p:Point,rect:CGRect?,bounds:CGRect,at time:Double) -> AssistedAim {
        let unmodified = AssistedAim(point:p)
        let dest = MouseDriver.location(p,bounds:bounds)
        let elapsed = time-(stamp ?? time)
        let prior = previous, oldRect = previousRect, oldGuide = guided
        previous = dest; stamp = time; previousRect = rect; guided = nil
        guard let rect,let prior, bounds.width > 1,bounds.height > 1,
              elapsed > 0, elapsed < 0.135 else { return unmodified }
        let dx = dest.x-prior.x, dy = dest.y-prior.y
        let speed = hypot(dx,dy)/max(0.009,elapsed)
        guard speed < 570 else { return unmodified }
        let strength = min(1,(570-speed)/325)
        let inside = rect.contains(dest)
        var result = dest
        if inside {
            let pulled = MouseDriver.location(AssistMath.pull(p,rect:rect,bounds:bounds),bounds:bounds)
            result = CGPoint(x:dest.x+(pulled.x-dest.x)*strength,y:dest.y+(pulled.y-dest.y)*strength)
            // Damp fine adjustments within a control. Never accumulate pull.
            if oldRect == rect,let q = oldGuide, rect.contains(q) {
                let brake = exp(-elapsed/0.034)*strength
                result.x += (q.x-result.x)*brake
                result.y += (q.y-result.y)*brake
            }
        } else {
            let distance = Self.distance(dest,to:rect)
            guard distance < 15, !rect.contains(prior), Self.distance(prior,to:rect) > distance else { return unmodified }
            let weight = min(0.42,2.8/max(0.001,hypot(dx,dy)))*(1-distance/15)*strength
            result = CGPoint(x:dest.x-weight*dx,y:dest.y-weight*dy)
            if rect.contains(result) { return unmodified }
        }
        let span = hypot(result.x-dest.x,result.y-dest.y)
        let limit = min(1,5/max(0.001,span))
        let tip = CGPoint(x:dest.x+(result.x-dest.x)*limit,y:dest.y+(result.y-dest.y)*limit)
        guard rect.contains(tip) == inside else { return unmodified }
        guided = tip
        let normalized = Point((tip.x-bounds.minX)/(bounds.width-1),(tip.y-bounds.minY)/(bounds.height-1)).unit
        return AssistedAim(point:normalized,inside:inside)
    }
}

// AX round trips to other apps can take longer than a camera frame. Keep at
// most one request in flight and throw away stale answers. No labels, text,
// values, screenshots or AX actions are needed.
final class TargetAssist {
    private let queue = DispatchQueue(label:"local.handscroll.target",qos:.userInitiated)
    private var motion = TargetMotion()
    private var cached = [CGRect]()
    private var generation = 0
    private var busy = false
    private var requested = -100.0
    private var received = -100.0
    private var lastPosition:CGPoint?
    private var lastUse = -100.0
    func clear() {
        generation += 1; cached = []; motion = TargetMotion()
        requested = -100; received = -100; lastUse = -100; lastPosition = nil
    }
    func move(_ p:Point,bounds:CGRect,now:Double) -> AssistedAim {
        if now-lastUse > 0.13 { clear() }
        lastUse = now
        let point = MouseDriver.location(p,bounds:bounds)
        let delta = CGPoint(x:point.x-(motion.previous?.x ?? point.x),y:point.y-(motion.previous?.y ?? point.y))
        let changed = lastPosition.map { hypot(point.x-$0.x,point.y-$0.y) > 3 } ?? true
        if !busy,now-requested >= (changed ? 0.058 : 0.116) {
            busy = true; requested = now; lastPosition = point
            let ticket = generation
            queue.async { [weak self] in
                let rects = Self.nearby(point,delta:delta,bounds:bounds)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busy = false
                    guard ticket == self.generation, CACurrentMediaTime()-now < 0.115 else { return }
                    self.received = now; self.cached = rects
                }
            }
        }
        let target = now-received < 0.16 ? TargetMotion.nearest(point,cached) : nil
        return motion.step(p,rect:target,bounds:bounds,at:now)
    }
    private static func nearby(_ p:CGPoint,delta:CGPoint,bounds:CGRect) -> [CGRect] {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system,0.010)
        let length = hypot(delta.x,delta.y)
        var spots = [p]
        if length > 1 { spots.append(CGPoint(x:p.x+14*delta.x/length,y:p.y+14*delta.y/length)) }
        for offset in [(12,0),(-12,0),(0,12),(0,-12)] {
            spots.append(CGPoint(x:p.x+Double(offset.0),y:p.y+Double(offset.1)))
        }
        var found = [CGRect]()
        let deadline = CACurrentMediaTime()+0.035
        for spot in spots where bounds.contains(spot) {
            guard CACurrentMediaTime()<deadline else { break }
            guard let rect = control(system,spot), rect.contains(spot), !found.contains(rect) else { continue }
            if rect.contains(p) { return [rect] }
            found.append(rect)
        }
        return found
    }
    private static func control(_ system:AXUIElement,_ p:CGPoint) -> CGRect? {
        var hit:AXUIElement?
        guard AXUIElementCopyElementAtPosition(system,Float(p.x),Float(p.y),&hit) == .success,
              var item = hit else { return nil }
        var pid:pid_t = 0
        guard AXUIElementGetPid(item,&pid) == .success, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        func attribute(_ key:String) -> CFTypeRef? {
            var value:CFTypeRef?
            guard AXUIElementCopyAttributeValue(item,key as CFString,&value) == .success else { return nil }
            return value
        }
        for _ in 0..<3 {
            AXUIElementSetMessagingTimeout(item,0.010)
            guard let role = attribute(kAXRoleAttribute) as? String else { return nil }
            if ["AXStaticText","AXImage","AXGroup"].contains(role) {
                guard let parent = attribute(kAXParentAttribute),CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
                item = parent as! AXUIElement
                continue
            }
            guard let enabled = attribute(kAXEnabledAttribute) as? Bool, enabled,
                  let location = attribute(kAXPositionAttribute), let dimensions = attribute(kAXSizeAttribute),
                  CFGetTypeID(location) == AXValueGetTypeID(),CFGetTypeID(dimensions) == AXValueGetTypeID() else { return nil }
            var origin = CGPoint.zero, size = CGSize.zero
            guard AXValueGetValue(location as! AXValue,.cgPoint,&origin),
                  AXValueGetValue(dimensions as! AXValue,.cgSize,&size) else { return nil }
            let rect = CGRect(origin:origin,size:size)
            return TargetMotion.eligible(role,enabled:enabled,rect:rect) ? rect : nil
        }
        return nil
    }
}
