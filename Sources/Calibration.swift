import Foundation

extension Point {
    static func +(a:Point,b:Point) -> Point { Point(a.x+b.x,a.y+b.y) }
    static func -(a:Point,b:Point) -> Point { Point(a.x-b.x,a.y-b.y) }
    static func *(a:Point,b:Double) -> Point { Point(a.x*b,a.y*b) }
    func cross(_ p:Point) -> Double { x*p.y - y*p.x }
    var unit:Point { Point(min(1,max(0,x)),min(1,max(0,y))) }
    var inside:Bool { (0...1).contains(x) && (0...1).contains(y) }
}

// Camera coordinates are mirrored and y-up. Display coordinates are y-down.
// New fits use a single affine transform in physical camera coordinates.
// The four-triangle projection is retained only to read previous profiles.
struct Calibration: Codable, Equatable {
    static let display = [Point(0,0),Point(1,0),Point(1,1),Point(0,1)]
    static let legacyChecks = [Point(0.2,0.25),Point(0.8,0.75),Point(0.8,0.25),Point(0.2,0.75),Point(0.5,0.5)]
    static let mid = Point(0.5,0.5)
    var center = Point(0.5,0.405)
    var corners = [Point(0.23,0.665),Point(0.77,0.665),Point(0.77,0.145),Point(0.23,0.145)]
    var rest: Point?
    var openGap = 0.94
    var closedGap = 0.12
    var noise = 0.0024
    var corrections: [Point] = []
    var side: Side?
    var targets: [Point]? // nil for the original four-corner fit
    var steadiness:SteadyProfile?
    var guided:Bool { targets != nil }
    static func grid(for display: Point) -> [Point] {
        let x = min(0.07,max(0.024,48/display.x)), y = min(0.105,max(0.042,64/display.y))
        return [Point(x,y), Point(0.5,y), Point(1-x,y), Point(1-x,0.5), Point(1-x,1-y),
                Point(0.5,1-y), Point(x,1-y), Point(x,0.5), Self.mid]
    }
    var consistent:Bool {
        guard let targets else { return corrections.count <= 5 }
        guard targets.count == 9, targets.allSatisfy(\.inside), corrections.count <= targets.count,
              corners.count == 4 else { return false }
        return corners[0].toward(corners[2],0.5).distance(center) < 1e-6
            && corners[1].toward(corners[3],0.5).distance(center) < 1e-6
    }

    var shapeOK:Bool {
        guard corners.count == 4, center.inside, corners.allSatisfy(\.inside) else { return false }
        for i in 0..<4 {
            let a = corners[i], b = corners[(i+1)%4], c = corners[(i+2)%4]
            let edge = b-a, length = a.distance(b)
            guard length >= 0.066, edge.cross(c-b) < -0.0022,
                  edge.cross(center-a) < -0.022*length else { return false }
        }
        return corners[1].x-corners[0].x > 0.046 && corners[2].x-corners[3].x > 0.046 &&
               corners[1].y-corners[2].y > 0.057 && corners[0].y-corners[3].y > 0.057
    }
    var valid:Bool {
        shapeOK && (rest?.inside ?? true) && (0.52...3.5).contains(openGap)
        && (0...0.45).contains(closedGap) && openGap-closedGap >= 0.23
        && (0.001...0.012).contains(noise) && consistent && (steadiness?.valid ?? true)
        && corrections.allSatisfy { $0.distance(Point(0,0)) <= 0.045 }
    }
    var press:Double { max(0.21, min(0.43, closedGap + min(0.205,(openGap-closedGap)*0.28))) }
    var release:Double { min(openGap-0.045,max(press+0.115,closedGap+min(0.45,(openGap-closedGap)*0.54))) }
    var ready:Double { max(release+0.018,min(0.57,openGap*0.78)) }
    func normalized(_ h:Hand,_ aspect:Double) -> Point { Point(h.palm.x/aspect,h.palm.y) }
    func parked(_ h:Hand,_ aspect:Double) -> Bool {
        guard let rest, rest.distance(center) > 0.085 else { return false }
        return normalized(h,aspect).distance(rest) < 0.032 && !h.pointing && !h.fist
    }

    // Unclamped coordinates let a user finish an off-screen drag without sticking.
    func project(_ p:Point) -> Point {
        let d = p-center
        if guided, corners.count == 4 {
            let across = corners[1]-corners[0], down = corners[3]-corners[0]
            let area = across.cross(down)
            guard abs(area) > 0.00001 else { return Self.mid }
            return Self.mid + Point(d.cross(down)/area,across.cross(d)/area)
        }
        for i in 0..<4 {
            let next = (i+1)%4
            let a = corners[i]-center, b = corners[next]-center
            let area = a.cross(b)
            guard area < -0.00001 else { continue }
            let u = d.cross(b)/area, v = a.cross(d)/area
            if u >= -0.000001 && v >= -0.000001 {
                let mid = Self.mid
                return mid + (Self.display[i]-mid)*u + (Self.display[next]-mid)*v
            }
        }
        return Self.mid
    }
    func map(_ palm:Point,_ aspect:Double,gain:Double,precision:Bool = false) -> Point {
        var mapped = project(Point(palm.x/aspect,palm.y))
        let raw = mapped
        if let targets {
            // Bounded, smoothly weighted residuals. At a display boundary
            // the normal component goes to zero so the last pixel stays reachable.
            var shift = Point(0,0), total = 0.0
            for (target, offset) in zip(targets,corrections) {
                let r = raw.distance(target)/0.32
                guard r < 1 else { continue }
                let weight = (1-r*r)*(1-r*r)
                shift = shift + offset*weight
                total += weight
            }
            func taper(_ v:Double) -> Double { min(1,max(0,min(v,1-v)/0.027)) }
            mapped = raw + Point(shift.x*taper(raw.x),shift.y*taper(raw.y))*(1/max(1,total))
        } else {
            for (i,correction) in corrections.enumerated() where i < 4 {
                let d = raw.distance(Self.legacyChecks[i])/0.19
                if d < 1 { mapped = mapped + correction*((1-d*d)*(1-d*d)) }
            }
        }
        func axis(_ value:Double) -> Double {
            let d = (value-0.5)*2
            let radius = min(1,abs(d))
            let curve = precision ? 0.77 + 0.23*radius : 1
            let speed = gain < 1 ? gain + (1-gain)*radius*radius*radius : gain
            let output = 0.5 + 0.5*d*curve*speed
            if output < 1e-10 { return 0 }
            if output > 1-1e-10 { return 1 }
            return output
        }
        return Point(axis(mapped.x),axis(mapped.y)).unit
    }
    func reflected() -> Self {
        var copy = self
        func flip(_ p:Point) -> Point { Point(1-p.x,p.y) }
        copy.corners = [1,0,3,2].map { flip(corners[$0]) }
        copy.center = flip(center); copy.rest = rest.map(flip)
        copy.side = side.map { $0 == .left ? .right : .left }
        copy.corrections = []; copy.steadiness = nil
        return copy
    }
}

struct Profiles: Codable {
    var left: Calibration?
    var right: Calibration?
    var fallback: Calibration?
    var latest: Side?
    func exact(_ side:Side?) -> Calibration? {
        switch side {
        case .left: return left
        case .right: return right
        case nil: return fallback ?? (latest == .right ? right : left) ?? left ?? right
        }
    }
    func forHand(_ side:Side?) -> Calibration {
        if let found = exact(side) { return found }
        if let fallback { return fallback }
        if let other = side == .left ? right : left { return other.reflected() }
        return Calibration()
    }
    mutating func save(_ fit:Calibration) {
        guard fit.valid else { return }
        latest = fit.side
        switch fit.side {
        case .left: left = fit
        case .right: right = fit
        case nil: fallback = fit
        }
        if fit.side != nil { fallback = nil }
    }
    mutating func clear(_ side:Side?) {
        if side == .left { left = nil }
        else if side == .right { right = nil }
        else if fallback != nil { fallback = nil }
        else if latest == .right { right = nil } else { left = nil }
        latest = left != nil ? .left : (right != nil ? .right : nil)
    }
}

