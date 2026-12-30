import Foundation

enum Lesson:String,CaseIterable {
    case welcome, aim, click, calibrate, scroll, drag, minimise, doubleClick, rightClick, swipe, voice, screenshot, zoom, lock, finish, done

    static func steps(_ tracking:Tracking, _ options:Options) -> [Lesson] {
        allCases.filter {
            switch $0 {
            case .swipe: return options.spaces
            case .voice: return options.voice
            case .minimise: return options.minimizeEnabled
            case .screenshot: return options.screenshotsEnabled
            case .zoom: return tracking.mode == .both && options.zoom
            case .lock: return tracking.mode == .both
            default: return true
            }
        }
    }

    var interactive:Bool {
        switch self {
        case .welcome, .calibrate, .finish, .done: return false
        default: return true
        }
    }

    // A checkpoint always names the first unfinished task. Never store camera samples.
    func resumed(on path:[Lesson], calibrated:Bool) -> Lesson {
        if !calibrated && self != .done && self != .welcome && self != .aim && self != .click { return .calibrate }
        return Self.allCases.drop(while:{ $0 != self }).first(where:path.contains) ?? .welcome
    }
}

struct LessonFeedback:Equatable {
    var point:Point?
    var phase:CursorPhase = .idle
    var progress = 0.0
    var hint = ""
    var scroll = 0.0
    var selection:CGRect?
    var checked = false
}

// This sandbox only returns view state. It has no desktop drivers, screen capture,
// workspace or network references. Each task starts with an empty recognizer.
struct LessonPractice {
    private var engine = Interaction()
    private var shot = ScreenSelection()
    private var origin:Point?
    private var travelled = 0.0
    private var scrolled = 0.0
    private var sawClick = false
    private var previous = -Double.infinity
    private var last:Lesson?
    private(set) var feedback = LessonFeedback()

    mutating func step(_ lesson:Lesson,_ hands:[Hand],at time:Double,aspect:Double,
                       tracking:Tracking = Tracking(),options:Options = Options(),profiles:Profiles = Profiles(),
                       gain:Double = 1,hold:Double = 0.30,precision:Bool = false,stability:Stability = .balanced) -> LessonFeedback {
        if lesson != last { self = Self(); last = lesson }
        guard lesson.interactive, !feedback.checked, time.isFinite, aspect.isFinite, aspect > 0.5 else { return feedback }
        if time <= previous || time-previous > 0.22 { self = Self(); last = lesson }
        previous = time
        if lesson == .screenshot {
            switch shot.step(hands,at:time,aspect:aspect,size:CGSize(width:1200,height:760),profiles:profiles,allowZoom:false) {
            case .idle,.cancel: feedback = LessonFeedback(hint:"Bring both pinches together")
            case .joining: feedback.hint = "Hold them together"
            case .preview(let view):
                feedback.selection = view.rect
                feedback.hint = view.stage == .ready ? "Release both pinches" : view.instruction
            case .capture(let rect):
                feedback.selection = rect
                feedback.checked = true
            }
            return feedback
        }
        let first = lesson == .aim || lesson == .click
        let fit = first ? Calibration() : profiles.forHand(tracking.side)
        let state = engine.step(hands,time:time,aspect:aspect,tracking:tracking,options:options,profile:fit,
                                gain:first ? 1 : gain,hold:hold,precision:!first && precision,
                                current:feedback.point ?? Calibration.mid,stability:stability)
        let cursor = state.cursor
        feedback.point = cursor.position
        feedback.phase = cursor.phase
        feedback.progress = state.progress
        feedback.hint = ""
        if hands.isEmpty { feedback.hint = "Bring your hand into view" }
        else if let side = tracking.side, !hands.contains(where:{ $0.side == side }) {
            feedback.hint = "Show your " + side.rawValue + " hand"
        } else if [.aim,.click,.doubleClick,.drag,.rightClick].contains(lesson) {
            switch cursor.phase {
            case .acquiring: feedback.hint = "Hold the L still for a moment"
            case .aiming: feedback.hint = lesson == .aim ? "Move your fist sideways" : "Now pinch your thumb and index"
            case .pinching: feedback.hint = lesson == .drag ? "Keep holding" : (lesson == .rightClick ? "Lift the other three fingers" : "Let go")
            case .dragging: feedback.hint = lesson == .rightClick ? "Lift the other three fingers" :
                (lesson == .drag ? (travelled > 0.045 ? "Release to drop" : "Move while holding") : "Release and try a quicker pinch")
            default: feedback.hint = "Start with an L"
            }
        }
        if lesson == .rightClick && state.gesture == nil && cursor.phase == .aiming {
            feedback.hint = "Pinch and lift your other fingers"
        }
        if lesson == .aim {
            if cursor.phase == .aiming, let p = cursor.position {
                let start = origin ?? p
                origin = start
                feedback.progress = min(1,start.distance(p)/0.09)
                feedback.checked = feedback.progress >= 1
            } else { origin = nil }
        }
        for event in cursor.events {
            switch (lesson,event) {
            case (.click,.click),(.doubleClick,.secondClick),(.rightClick,.rightClick): feedback.checked = true
            case (.doubleClick,.click): sawClick = true
            case (.drag,.down(let p)): origin = p; travelled = 0
            case (.drag,.drag(let p)): if let origin { travelled = max(travelled,p.distance(origin)) }
            case (.drag,.up):
                feedback.checked = cursor.phase == .dropped && travelled > 0.045
                origin = nil; travelled = 0
            default: break
            }
        }
        if lesson == .doubleClick && sawClick {
            if engine.busy { feedback.hint = "Pinch again" } else { sawClick = false }
        }
        switch (lesson,state.gesture?.action) {
        case (.scroll,.scroll(let delta)):
            scrolled += Double(delta)
            feedback.scroll = min(1,max(-1,scrolled/65))
            feedback.checked = abs(scrolled) >= 25
        case (.minimise,.minimize),(.voice,.voice),(.swipe,.space),(.zoom,.zoom),(.lock,.lock(true)):
            feedback.checked = true
        default: break
        }
        // An unrelated two-palm hold must never lock a later attempt.
        if engine.locked { engine.lock(false) }
        return feedback
    }
}
