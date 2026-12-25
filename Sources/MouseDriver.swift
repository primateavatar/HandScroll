import AppKit
import ApplicationServices

// The practice board consumes the same event stream as macOS without posting it.
struct PracticeBoard {
    var center = Point(0.25,0.50)
    var pointer: Point?
    var phase = CursorPhase.idle
    var aperture = 1.0
    var onTarget = false
    var message = "Click the disc, then drag it to the ring."
    var offset: Point?
    var clicks = 0
    var drops = 0
    var goal: Point { Point(drops.isMultiple(of:2) ? 0.75 : 0.25,0.50) }
    private func near(_ p: Point, _ q: Point) -> Bool { hypot((p.x-q.x)*380,(p.y-q.y)*148) <= 27 }
    mutating func accept(_ frame:CursorFrame) {
        pointer = frame.position
        phase = frame.phase
        aperture = frame.aperture
        onTarget = frame.onTarget
        for event in frame.events {
            let p = event.position
            switch event {
            case .move: break
            case .rightClick: message = "Right-click detected"
            case .secondClick: message = "Double-click detected"
            case .click:
                if near(center,p) { clicks += 1; message = "Click! Now hold the pinch and move." }
                else { message = "Aim at the mint disc and pinch." }
            case .down:
                if near(center,p) {
                    offset = Point(center.x-p.x,center.y-p.y)
                    message = "Move to the ring and release."
                }
            case .drag:
                if let offset {
                    center = Point(max(0.09,min(0.91,p.x+offset.x)),max(0.20,min(0.80,p.y+offset.y)))
                }
            case .up:
                if offset != nil {
                    if near(center,goal) {
                        center = goal; drops += 1; message = "Dropped! Try the other direction."
                    } else { message = "Released. Drag the disc into the ring." }
                }
                offset = nil
            }
        }
    }
}

final class MouseDriver {
    typealias Send = (CGEvent) -> Void
    private let send: Send
    private let source = CGEventSource(stateID:.privateState)
    private var reservedUp: CGEvent?
    private var last: CGPoint?
    private var previous: CGPoint?
    private var lastClick: (CGPoint,Double)?
    private var number: Int64 = 0
    var isDown: Bool { reservedUp != nil }
    init(send: @escaping Send = { $0.post(tap:.cghidEventTap) }) {
        self.send = send
        source?.localEventsSuppressionInterval = 0
    }
    static func location(_ p:Point, bounds: CGRect) -> CGPoint {
        CGPoint(x:bounds.minX+min(1,max(0,p.x))*max(0,bounds.width-1),
                y:bounds.minY+min(1,max(0,p.y))*max(0,bounds.height-1))
    }
    private func event(_ type:CGEventType,_ p:CGPoint, count:Int64 = 1) -> CGEvent? {
        let button:CGMouseButton = type == .rightMouseDown || type == .rightMouseUp ? .right : .left
        guard let e = CGEvent(mouseEventSource:source, mouseType:type,
                              mouseCursorPosition:p,mouseButton:button) else { return nil }
        e.flags = []
        e.setIntegerValueField(.mouseEventClickState,value: type == .mouseMoved ? 0 : count)
        e.setIntegerValueField(.mouseEventNumber,value:number)
        if type == .leftMouseDown || type == .rightMouseDown || type == .leftMouseDragged {
            e.setDoubleValueField(.mouseEventPressure,value:1)
        }
        if type == .leftMouseDragged, let last {
            e.setIntegerValueField(.mouseEventDeltaX,value:Int64((p.x-last.x).rounded()))
            e.setIntegerValueField(.mouseEventDeltaY,value:Int64((p.y-last.y).rounded()))
        }
        return e
    }
    func userTookOver() -> Bool {
        let flags = CGEventSource.flagsState(.hidSystemState)
        if !flags.intersection([.maskControl,.maskCommand,.maskAlternate,.maskShift]).isEmpty { return true }
        if CGEventSource.buttonState(.hidSystemState,button:.right) ||
           (!isDown && CGEventSource.buttonState(.hidSystemState,button:.left)) { return true }
        guard let last, let p = CGEvent(source:nil)?.location else { return false }
        if hypot(p.x-last.x,p.y-last.y) < 10 { return false }
        // Tolerate one queued move on a busy desktop.
        if let before = previous, hypot(p.x-before.x,p.y-before.y) < 10 {
            previous = nil; return false
        }
        return true
    }
    func watchScrollTarget(_ target:CGPoint) {
        if last == nil { last = target; previous = nil }
    }
    func release(at point:CGPoint? = nil) {
        guard let backup = reservedUp else { return }
        reservedUp = nil
        let destination = point ?? last ?? backup.location
        if let up = event(.leftMouseUp,destination) { send(up) }
        else { backup.location = destination; send(backup) }
    }
    func reset() {
        release()
        last = nil; previous = nil; lastClick = nil
    }
    func park() { release(); last = nil; previous = nil }

    // Only Controller calls this in live mode. Tests pass a capture closure instead.
    @discardableResult
    func apply(_ action:MouseAction, bounds:CGRect, time t:Double) -> Bool {
        var p = Self.location(action.position,bounds:bounds)
        switch action {
        case .move:
            guard !isDown, let e = event(.mouseMoved,p) else { return false }
            send(e)
        case .rightClick:
            guard !isDown else { return false }
            number += 1
            guard let down = event(.rightMouseDown,p), let up = event(.rightMouseUp,p) else { return false }
            lastClick = nil
            send(down); send(up)
        case .click, .secondClick:
            guard !isDown else { return false }
            var count: Int64 = 1
            // A process without a WindowServer connection reports zero.
            let setting = NSEvent.doubleClickInterval
            // A repeat pinch is timed from contact. Allow for releasing that
            // pinch before sending the second pair, never a third click.
            let interval:Double
            if case .secondClick = action { interval = max(0.75,setting) }
            else { interval = setting > 0 ? setting : 0.5 }
            if let (first,then) = lastClick, t >= then, t-then < interval,
               hypot(p.x-first.x,p.y-first.y) < 13 { count = 2; p = first }
            number += 1
            guard let down = event(.leftMouseDown,p,count:count),
                  let up = event(.leftMouseUp,p,count:count) else { return false }
            send(down); send(up)
            lastClick = count == 1 ? (p,t) : nil
        case .down:
            guard !isDown else { return false }
            number += 1
            guard let down = event(.leftMouseDown,p),
                  let up = event(.leftMouseUp,p) else { return false }
            reservedUp = up
            lastClick = nil; send(down)
        case .drag:
            guard isDown, let drag = event(.leftMouseDragged,p) else { return false }
            send(drag)
        case .up:
            guard isDown else { return false }
            release(at:p)
        }
        previous = last; last = p
        return true
    }
}

enum AssistMath {
    static func pull(_ p:Point,rect:CGRect,bounds:CGRect) -> Point {
        guard (9...240).contains(rect.width), (9...66).contains(rect.height),
              bounds.width > 1, bounds.height > 1 else { return p }
        let location = MouseDriver.location(p,bounds:bounds)
        guard rect.contains(location) else { return p }
        let x = rect.midX-location.x, y = rect.midY-location.y
        let amount = min(0.5,5/max(1,hypot(x,y)))
        return Point(p.x+x*amount/(bounds.width-1),p.y+y*amount/(bounds.height-1)).unit
    }
}
