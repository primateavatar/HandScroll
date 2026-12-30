import Foundation
import CoreGraphics
import ImageIO
import AVFoundation

var passed = 0
func expect(_ value: Bool, _ name: String) {
    if !value { print("FAIL",name); exit(1) }
    passed += 1; print("OK",name)
}
let openPalm = Hand(palm:Point(0.5,0.5), scale:0.17, grip:nil, gap:0.86, open:true,victory:false,pointing:false)
func pose(_ x:Double,_ y:Double = 0.50, _ pinch:Bool = false) -> Hand {
    var h = openPalm
    h.palm = Point(x,y)
    if pinch { h.open = false; h.gap = 0.14; h.grip = Point(x,y+0.10) }
    return h
}
func evaluate(_ frames:[[Hand]], _ options:Options = Options(), dt: Double = 0.04, tracking: Tracking = Tracking()) -> [Action] {
    var engine = Recognizer()
    return frames.enumerated().compactMap { k, frame in
        engine.step(frame, at:Double(k)*dt, aspect:16.0/9.0,options:options,tracking:tracking).action
    }
}
func peaceHand(_ x:Double,_ y:Double,side:Side? = nil) -> Hand {
    var h = pose(x,y)
    h.open = false; h.victory = true; h.side = side
    return h
}
func scrollReplay(_ input:[[Hand]],_ options:Options = Options(),dt:Double = 0.04,
                  tracking:Tracking = Tracking()) -> [Action] {
    var engine = Interaction()
    return input.enumerated().compactMap { n,hands in
        engine.step(hands,time:Double(n)*dt,aspect:1.78,tracking:tracking,options:options,
                    current:Point(0.2,0.3)).gesture?.action
    }
}
let rawPinch = (0..<12).map { [pose(0.70,0.35+Double($0)*0.021,true)] }
expect(evaluate(rawPinch).isEmpty && evaluate(rawPinch,Options(horizontalZoom:true)).isEmpty,
       "Vertical pinch has no wheel path in the shortcut recognizer")
let up = (0..<12).map { [peaceHand(0.70,0.35+Double($0)*0.021)] }
let scroll = scrollReplay(up)
expect(scroll.count == 11 && scroll.allSatisfy { if case .scroll(let n) = $0 { return n < 0 };return false }, "V lifts content on the first move")
expect(scrollReplay(up,Options(invertScroll:true)).allSatisfy { if case .scroll(let n) = $0 { return n > 0 };return false }, "Reverse scroll")
expect(scrollReplay((0..<70).map { [peaceHand(0.7,0.5+sin(Double($0))*0.003)] }).isEmpty, "Hand tremor rejected")
expect(scrollReplay([[peaceHand(0.70,0.35)],[],[peaceHand(0.70,0.68)]]).isEmpty, "Lost hand resets scroll")
expect(scrollReplay(up,dt:0.3).isEmpty,"Stale frames never scroll")
let right = (0...13).map { [pose(0.45+Double($0)*0.054)] }
let left = Array(right.reversed())
expect(evaluate(right) == [.space(-1)], "One desktop per right swipe")
expect(evaluate(left) == [.space(1)], "Left swipe opens next desktop")
expect(evaluate(right + left).count == 1, "Rebound suppressed")
expect(evaluate(right,Options(invertSpaces:true)) == [.space(1)], "Reverse desktop swipe")
expect(evaluate(right,Options(spaces:false)).isEmpty, "Disable swiping")
expect(evaluate((0...20).map{ [pose(0.4+Double($0)*0.021,0.3+Double($0)*0.023)] }).isEmpty, "Reject diagonal swipes")
expect(evaluate((0...40).map{ [pose(0.5+Double($0)*0.009)] }).isEmpty, "Reject slow palm drift")
let side = (0...11).map { [pose(0.60+0.028*Double($0),0.45,true)] }
expect(evaluate(side,Options(horizontalZoom:true)).first == .zoom(1) && evaluate(side,Options(horizontalZoom:true)).count >= 2,"One-hand zoom in")
expect(evaluate(Array(side.reversed()),Options(horizontalZoom:true)).first == .zoom(-1),"One-hand zoom out")
expect(evaluate(side,Options(horizontalZoom:false)).isEmpty, "No horizontal zoom when disabled")
let dual = Tracking(mode:.both)
let both = (0...12).map { i in [pose(0.6-Double(i)*0.016,0.5,true),pose(0.9+Double(i)*0.016,0.5,true)] }
expect(evaluate(both,tracking:dual).first == .zoom(1) && evaluate(both,tracking:dual).count >= 2,"Two-hand spread")
expect(evaluate(Array(both.reversed()),tracking:dual).first == .zoom(-1),"Two-hand close")
expect(evaluate(both,Options(zoom:false),tracking:dual).isEmpty,"Zoom disabled")
let lock = Array(repeating:[pose(0.45),pose(1.25)],count:34)
let rest = Array(repeating:[Hand](),count:15)
expect(scrollReplay(lock + rest + up + right,tracking:dual) == [.lock(true)], "Lock prevents all input")
expect(evaluate(lock + lock,tracking:dual) == [.lock(true)], "Holding doesn't unlock")
expect(evaluate(lock + rest + lock,tracking:dual) == [.lock(true),.lock(false)], "Hands-free unlock")
var v = openPalm; v.victory = true; v.open = false
let victory = Array(repeating:[v],count:55)
var shakaPose = openPalm; shakaPose.open = false; shakaPose.surfer = true
let shaka = Array(repeating:[shakaPose],count:55)
expect(evaluate(victory).isEmpty, "A held V never dictates")
expect(evaluate(shaka) == [.voice], "Surfer sign fires once on hold")
expect(evaluate(Array(shaka.prefix(10))).isEmpty,"Short surfer sign ignored")
expect(evaluate(shaka,Options(voice:false)).isEmpty,"Disable Skydive")
var point = openPalm; point.open = false; point.pointing = true; point.joints[.index] = Point(0.8,0.65)
let aim = Array(repeating:[point],count:10)
expect(evaluate(aim).isEmpty, "Pointer off by default")
expect(!evaluate(aim,Options(pointer:true)).isEmpty,"Point to move")
// Reproduce the café case: a second visible hand must not reset scroll.
let idleLeft = pose(0.25), idleRight = pose(1.4)
let leftInFrame = up.map { [idleLeft, $0[0]] }
let otherAppears = up.enumerated().map { k,f in k < 4 || k == 8 ? f : [idleRight, f[0]] }
let shuffled = up.enumerated().map { k,f in k.isMultiple(of:2) ? [idleRight,f[0]] : [f[0],idleRight] }
expect(Tracking().mode == .one && Tracking().side == nil, "One hand, either side by default")
expect(scrollReplay(leftInFrame) == scroll, "Right V with idle left visible")
expect(scrollReplay(shuffled) == scroll, "Left V unaffected by observation order")
expect(scrollReplay(otherAppears) == scroll, "Idle second hand enters and leaves mid-scroll")
expect(scrollReplay(leftInFrame,tracking:dual) == scroll, "Single V works in Both hands mode")
expect(scrollReplay(leftInFrame,Options(zoom:false),tracking:dual) == scroll, "Two candidates with zoom disabled")
expect(evaluate(lock + lock).isEmpty, "Two palms never lock in One hand mode")
expect(scrollReplay(lock + rest + up) == scroll, "No cooldown from a second visible hand")
let joins = up.enumerated().map { k,f in [f[0],pose(1.25+Double(k)*0.02,0.48,k>=4)] }
expect(scrollReplay(joins) == scroll, "Second pinch cannot steal an active scroll")
let crossing = up.enumerated().map { k,f in [pose(1.05-0.06*Double(k),0.23),f[0]] }
expect(scrollReplay(crossing) == scroll, "Crossing the other palm keeps the same scroll anchor")
let staticPinch = pose(0.25,0.48,true)
expect(scrollReplay(up.map { [staticPinch,$0[0]] }).count >= 7, "Moving V wins against an already still pinch")
expect(evaluate(shaka.map { [idleRight,$0[0]] }) == [.voice], "Surfer sign works with idle palm")
expect(evaluate(right.map { [idleRight,$0[0]] }) == [.space(-1)], "Swipe with another open palm")
func tagged(_ hand:Hand, _ side:Side) -> Hand { var h = hand; h.side = side; return h }
let named = up.map { [tagged(idleLeft,.left),tagged($0[0],.right)] }
expect(scrollReplay(named,tracking:Tracking(side:.left)).isEmpty,"Left selection ignores right V")
expect(scrollReplay(named,tracking:Tracking(side:.right)) == scroll,"Right selection ignores left palm")
expect(scrollReplay(up,tracking:Tracking(side:.right)).isEmpty,"Unidentified hand cannot claim a fixed side")
expect(scrollReplay(named,tracking:Tracking(mode:.both,side:.left)) == scroll,"Both ignores saved side filter")
let pref = Tracking(mode:.one,side:.left)
let saved = try JSONEncoder().encode(pref)
let restored = try JSONDecoder().decode(Tracking.self,from:saved)
expect(restored == pref, "Selection persists across launch")
var engine = Interaction()
for (k,f) in up.prefix(8).enumerated() {
    _ = engine.step(f,time:Double(k)*0.04,aspect:1.78,current:Point(0.2,0.3))
}
let switched = engine.step([peaceHand(0.7,0.57),idleLeft],time:0.32,aspect:1.78,tracking:dual,current:Point(0.2,0.3))
expect(switched.gesture?.action == nil, "Mode switch discards the previous scroll anchor")
let dropped = engine.step([peaceHand(1.30,0.33)],time:0.36,aspect:1.78,tracking:dual,current:Point(0.2,0.3))
expect(dropped.gesture?.action == nil, "Losing the controlling hand never posts a jump")
var preview = Interaction()
_ = preview.step(leftInFrame[0],time:0,aspect:1.78,current:Point(0.2,0.3))
expect(preview.controllingHand?.palm == up[0][0].palm, "Preview follows the chosen hand")
var j:[Joint:Point] = [.wrist:Point(0.56,0.3),.thumb:Point(0.39,0.47)]
for (i, group) in [[Joint.indexBase,.indexPIP,.index],[.middleBase,.middlePIP,.middle],[.ringBase,.ringPIP,.ring],[.littleBase,.littlePIP,.little]].enumerated() {
    let x = 0.48 + Double(i)*0.055
    j[group[0]]=Point(x,0.48); j[group[1]]=Point(x,0.56); j[group[2]]=Point(x,0.65)
}
expect(Hand.read(j)?.open == true, "Open palm geometry")
j[.ring] = Point(0.59,0.49); j[.little] = Point(0.64,0.50); j[.index] = Point(0.44,0.64)
expect(Hand.read(j)?.victory == true,"V geometry")
j[.thumb] = Point(0.44,0.635)
expect((Hand.read(j)?.gap ?? 1) < 0.32 && Hand.read(j)?.victory == false, "Pinch overrides V")
j[.wrist] = nil
expect(Hand.read(j) == nil, "Reject partial hand")
expect(Output.keyboard(.space(1))?.0 == 124 && Output.keyboard(.space(-1))?.0 == 123, "Arrow keys")
expect(Output.keyboard(.voice)?.0 == 49 && Output.keyboard(.voice)?.1 == .maskControl,"Skydive Control-Space")
expect(Output.keyboard(.zoom(1))?.0 == 24 && Output.keyboard(.zoom(-1))?.0 == 27,"App zoom shortcuts")
if let e = Output.scrollEvent(-45) {
    expect(e.type == .scrollWheel && e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -45, "Pixel wheel event, never posted")
} else {
    print("No event server in this session. Wheel event inspection skipped.")
}

// Cursor tests are entirely in memory. No synthetic input is sent to the desktop.
let mid = Point(0.5,0.5)
func finger(_ x:Double = 0.8,_ y:Double = 0.405,_ gap:Double = 0.92,_ side:Side = .right) -> Hand {
    var hand = pose(x,y,gap < 0.4)
    hand.open = false; hand.victory = false; hand.pointing = gap > 0.56
    hand.gap = gap; hand.side = side; hand.grip = Point(x,y+0.14)
    hand.joints[.index] = Point(x,y+0.22); hand.joints[.thumb] = Point(x+hand.scale*gap,y+0.22)
    return hand
}
let aimed = finger()
let pressed = finger(0.8,0.405,0.12)
func series(_ hand:Hand, _ count:Int) -> [[Hand]] { Array(repeating:[hand],count:count) }
let pointOn = series(aimed,8)
let squeeze = series(pressed,4)
let openAgain = series(aimed,2)
let noHand = Array(repeating:[Hand](),count:8)
let singleTap = pointOn + squeeze + openAgain
let holdOn = pointOn + series(pressed,11)
let dragPath = (1...7).map { [finger(0.8 + Double($0)*0.041, 0.405 + Double($0)*0.019,0.12)] }
func mouseFrames(_ input:[[Hand]],side:Side? = nil,dt:Double = 0.04,gain:Double = 1.0,hold:Double = 0.30) -> [CursorFrame] {
    var cursor = Pointer()
    return input.enumerated().map { index,hands in
        cursor.step(hands,time:Double(index)*dt,aspect:1.60,side:side,gain:gain,hold:hold)
    }
}
func mouseActions(_ input:[[Hand]],side:Side? = nil) -> [MouseAction] {
    mouseFrames(input,side:side).flatMap(\.events)
}
let shortActions = mouseActions(singleTap)
expect(mouseActions(series(aimed,3)).isEmpty,"Point requires a deliberate hold")
expect(mouseActions(pointOn) == [.move(mid)],"Point centers and settles the cursor")
expect(mouseActions(series(pressed,18)+openAgain).isEmpty,"Arriving pinched never presses")
expect(mouseActions(series(openPalm,25)).isEmpty,"Open palm parks mouse")
expect(mouseActions(victory).isEmpty,"V sign does not make mouse events")
expect(shortActions == [.move(mid),.click(mid)],"Tap is exactly one click at frozen target")
expect(mouseActions(pointOn + series(pressed,1) + openAgain) == [.move(mid)],"One-frame false pinch ignored")
expect(mouseActions(pointOn + squeeze + noHand) == [.move(mid)],"Disappearing in a tap cancels it")
let closing = series(finger(0.796,0.39,0.42),2) + series(finger(0.79,0.38,0.12),3)
expect(mouseActions(pointOn + closing + openAgain).last == .click(mid),"Closing thumb cannot move the click")
expect(mouseActions(holdOn + openAgain) == [.move(mid),.down(mid),.up(mid)],"Hold and release are balanced")
let dragActions = mouseActions(holdOn + dragPath + series(finger(1.087,0.538),2))
let dragPoints:[Point] = dragActions.compactMap { if case .drag(let p) = $0 { return p }; return nil }
expect(dragPoints.count >= 6 && dragPoints.last!.x > 0.78 && dragPoints.last!.y < 0.30,"Drag follows right and up")
expect(dragActions[1] == .down(mid) && dragActions.last == .up(dragPoints.last!),"Drop at last drag location")
expect(mouseActions(holdOn + noHand) == [.move(mid),.down(mid),.up(mid)],"Tracking loss releases exactly once")
expect(mouseActions(holdOn + [[]] + squeeze + openAgain) == [.move(mid),.down(mid),.up(mid)],"Single transient missed frame tolerated")
expect(mouseActions(pointOn + squeeze + [[aimed]] + squeeze + openAgain) == [.move(mid),.down(mid),.up(mid)],"Single false opening cannot split a drag")
expect(mouseActions(singleTap,side:.left).isEmpty,"Fixed side ignores the other hand")
expect(mouseActions(singleTap,side:.right) == shortActions,"Fixed side aims and clicks")
let intruder = finger(0.83,0.405,0.12,.left)
let mixed = singleTap.enumerated().map { $0.offset.isMultiple(of:2) ? $0.element + [intruder] : [intruder] + $0.element }
expect(mouseActions(mixed) == shortActions,"Second hand cannot steal control")
expect(mouseActions(holdOn + series(intruder,8)) == [.move(mid),.down(mid),.up(mid)],"Different hand cannot inherit a drag")
expect(mouseActions(holdOn + series(finger(1.6,0.10,0.12),8)) == [.move(mid),.down(mid),.up(mid)],"Jumping palm cannot move a held button")
let early = mouseActions(pointOn + series(pressed,2) + dragPath)
expect(early.contains(.down(mid)) && early.count > 3,"Prompt motion can start drag early")
expect(mouseFrames(pointOn + series(pressed,9),hold:0.50).last?.phase == .pinching,"Drag delay adjustable")
expect(mouseFrames(series(finger(1.4,0.8),8)).last?.position == Point(1,0),"Cursor constrained to top right")
expect(mouseFrames(series(finger(0.10,0.01),8)).last?.position == Point(0,1),"Cursor constrained to bottom left")
var loss = Pointer()
for (n,f) in holdOn.enumerated() { _ = loss.step(f,time:Double(n)*0.04,aspect:1.6,side:nil) }
expect(loss.isDown && loss.step([pressed],time:2,aspect:1.6,side:nil).events == [.up(mid)],"Stale camera frame releases drag")
expect(loss.cancel().events.isEmpty && !loss.isDown,"Cancelling twice is harmless")
var reset = Pointer()
for (n,f) in holdOn.enumerated() { _ = reset.step(f,time:Double(n)*0.04,aspect:1.6,side:nil) }
expect(reset.cancel().events == [.up(mid)] && !reset.hasControl,"Pause and mode changes release")
var drill = PracticeBoard()
let target = drill.goal, startPoint = drill.center
drill.accept(CursorFrame(phase:.clicked,position:startPoint,events:[.click(startPoint)]))
drill.accept(CursorFrame(phase:.dragging,position:target,events:[.down(startPoint),.drag(target)]))
drill.accept(CursorFrame(phase:.dropped,position:target,events:[.up(target)]))
expect(drill.drops == 1 && drill.clicks == 1 && drill.center == target && drill.offset == nil,"Practice pad counts click and successful drop")
let display = CGRect(x:0,y:0,width:1601,height:1001)
expect(MouseDriver.location(mid,bounds:display) == CGPoint(x:800,y:500),"Mac coordinates use display points")
var captured:[CGEvent] = []
let driver = MouseDriver { captured.append($0) }
if CGEvent(mouseEventSource:nil,mouseType:.mouseMoved,mouseCursorPosition:.zero,mouseButton:.left) != nil {
    for e in dragActions { _ = driver.apply(e,bounds:display,time:1) }
    expect(captured.first?.type == .mouseMoved && captured[1].type == .leftMouseDown && captured[2].type == .leftMouseDragged && captured.last?.type == .leftMouseUp,"Native macOS event sequence captured without posting")
    expect(captured.last!.location == captured[captured.count-2].location && !driver.isDown,"Native release uses final drag location")
    captured.removeAll()
    _ = driver.apply(.down(mid),bounds:display,time:2)
    driver.reset(); driver.reset()
    expect(captured.map(\.type) == [.leftMouseDown,.leftMouseUp],"Driver reset always pairs its own down")
    captured.removeAll()
    _ = driver.apply(.click(mid),bounds:display,time:3)
    expect(captured.map(\.type) == [.leftMouseDown,.leftMouseUp] && !driver.isDown,"Native click is a complete pair")
    _ = driver.apply(.click(mid),bounds:display,time:3.10)
    expect(captured.last?.getIntegerValueField(.mouseEventClickState) == 2,"Rapid second tap has double-click count")
    expect(!driver.apply(.drag(mid),bounds:display,time:4) && !driver.apply(.up(mid),bounds:display,time:4),"No drag or release without owned button")
} else { print("No native event server, skipped native event construction tests.") }

// Replay the combined control path. No interaction with global system input.
func united(_ input:[[Hand]],_ selection:Tracking = Tracking(),_ settings: Options = Options(),
            profile:Calibration = Calibration()) -> [InteractionFrame] {
    var engine = Interaction()
    return input.enumerated().map { n, hands in
        engine.step(hands,time:Double(n)*0.04,aspect:1.6,tracking:selection,
                    options:settings,profile:profile,current:Point(0.2,0.3))
    }
}
func actions(_ stream:[InteractionFrame]) -> [Action] { stream.compactMap { $0.gesture?.action } }
func events(_ stream:[InteractionFrame]) -> [MouseAction] { stream.flatMap { $0.cursor.events } }
func middle(_ x:Double,_ y:Double, side:Side = .right) -> Hand {
    var h = finger(x,y,0.71,side); h.middleGap = 0.08; return h
}
let wheelPath = (0..<12).map { [peaceHand(0.8,0.405+0.017*Double($0),side:.right)] }
let wheelResult = united(pointOn+wheelPath+noHand)
let pixels = actions(wheelResult).compactMap { if case .scroll(let amount) = $0 { return amount }; return nil }
expect(pixels.count > 6 && pixels.allSatisfy { $0 < 0 }, "Peace sign scrolls without switching modes")
expect(events(wheelResult) == [.move(mid)], "Scroll does not move pointer or click")
expect(wheelResult.filter { $0.gesture?.action != nil }.allSatisfy { $0.cursor.position == mid }, "Anchor stays on the chosen window")
expect(united(wheelPath).last?.cursor.position == Point(0.2,0.3), "Can scroll at the system cursor without reacquiring aim")
expect(actions(united(wheelPath,Tracking(side:.left))).isEmpty,"Fixed left ignores a V on the right")
expect(actions(united(wheelPath,Tracking(),Options(invertScroll:true))).allSatisfy { if case .scroll(let n) = $0 { return n > 0 };return false }, "Combined scroll honours reverse")
expect(actions(united(pointOn+series(middle(0.8,0.405),25))).isEmpty, "Holding a middle pinch still is silent")
let otherScroll = peaceHand(0.25,0.5,side:.left)
let busyOther = wheelPath.enumerated().map { n, h in n.isMultiple(of:2) ? h+[otherScroll] : [otherScroll]+h }
expect(actions(united(pointOn+busyOther)) == actions(wheelResult), "A second hand cannot hijack a scroll")
expect(events(united(singleTap)) == shortActions && actions(united(singleTap)).isEmpty, "Index tap cannot scroll the page")
expect(actions(united(rawPinch)).isEmpty && events(united(rawPinch)).isEmpty, "Entering pinched is inert in unified mode")
expect(events(united(holdOn+dragPath+noHand)) == dragActions, "Single mode drag releases on hand loss")
expect(actions(united(holdOn+dragPath+noHand)).isEmpty, "Drag never activates zoom or desktop gestures")
expect(events(united(holdOn+dragPath.map { $0 + [staticPinch] }+noHand,dual)) == dragActions, "Two-hand zoom cannot interrupt an active drag")
expect(actions(united(both,dual)).contains(.zoom(1)) && events(united(both,dual)).isEmpty, "Both pinches zoom without clicking")
expect(actions(united(both)).isEmpty, "One-hand setting suppresses two-hand zoom")
expect(actions(united(lock+rest+singleTap+lock,dual)) == [.lock(true),.lock(false)], "Combined lock and unlock")
expect(events(united(lock+rest+singleTap,dual)).isEmpty, "Locked hands cannot click")
expect(actions(united(right)) == [.space(-1)],"Open palm switches desktops in combined mode")
expect(actions(united(pointOn+shaka)) == [.voice] && events(united(pointOn+shaka)) == [.move(mid)], "Surfer sign after aiming sends only Skydive")
expect(actions(united(shaka,Tracking(),Options(voice:false))).isEmpty,"Skydive can be disabled in combined mode")
let combo = united(singleTap+noHand+pointOn+wheelPath+noHand+shaka)
expect(events(combo) == shortActions + [.move(mid)] && actions(combo) == actions(wheelResult)+[.voice],"Click, scroll, dictate in sequence")
var bent = aimed; bent.fist = true; bent.pointing = false
expect(events(united(series(bent,8)+squeeze+series(bent,2))) == shortActions,"An angled fist can aim and click")
var partly = bent; partly.gap = 0.45; partly.palm = Point(0.79,0.402)
let compressed = united(series(bent,8)+series(partly,2))
expect(compressed.last!.cursor.aperture < 0.5 && compressed.last!.cursor.position != mid && compressed.last!.cursor.phase == .aiming,"Partial closure keeps steering without a click")
j[.wrist] = Point(0.56,0.3); j[.thumb] = Point(0.53,0.51); j[.middle] = Point(0.54,0.515)
expect(Hand.read(j)?.middlePinch(Calibration()) == true, "Real landmark geometry identifies thumb to middle")
if let e = Output.scrollEvent(-17,at:CGPoint(x:200,y:331)) {
    expect(e.location == CGPoint(x:200,y:331) && e.type == .scrollWheel,"Native scroll carries a fixed screen position")
}
var calibration = Calibrator(side:.right)
var clock = 0.0
func settle(_ list:[Hand],_ n:Int = 35) {
    for _ in 0..<n {
        calibration.sample(list,aspect:1.6,at:clock); clock += 0.04
    }
}
let neutral = tagged(pose(0.62,0.21),.right)
settle([tagged(neutral,.left)])
expect(calibration.step == .rest,"Calibration honours the selected hand")
settle([neutral],10); settle([],5); settle([neutral],10)
expect(calibration.step == .rest, "Calibration cannot bridge a lost hand")
settle([neutral])
expect(calibration.step == .center, "Rest captured")
settle([finger(0.86,0.46,0.72)])
expect(calibration.step == .edit,"Open gap and neutral centre captured")
let recommended = calibration.box
expect(recommended.center.distance(Point(0.86/1.6,0.46)) < 0.0001, "Box centred where the user rests")
var rotated = recommended; rotated.angle = -14; rotated.constrain()
let diagonal = rotated.dragging(0,delta:Point(-0.025,0.01))
expect(diagonal.corners[2].distance(rotated.corners[2]) < 1e-6 && diagonal.width > rotated.width,"Resizing preserves opposite corner")
expect(abs(diagonal.across.x*diagonal.down.x*1.6*1.6+diagonal.across.y*diagonal.down.y) < 1e-8,"Axes orthogonal in camera pixels after rotation")
expect(diagonal.dragging(4,delta:Point(-1,1)).corners.allSatisfy(\.inside),"Editor remains on screen")
for i in 0..<4 {
    let p = diagonal.corners[i]
    expect(diagonal.local(p).distance(Calibration.display[i]) < 0.0001,"Rotated handle \(i+1) maps back")
}
var adjustable = calibration
let handle = adjustable.box.corners[3]
func editorHand(_ p:Point,_ gap:Double) -> [Hand] { [finger(p.x*1.6,p.y,gap)] }
adjustable.sample(editorHand(handle,0.82),aspect:1.6,at:10)
adjustable.sample(editorHand(handle,0.12),aspect:1.6,at:10.04)
expect(adjustable.held == 3,"Air pinch grabs the chosen handle")
adjustable.sample(editorHand(handle+Point(-0.025,-0.018),0.12),aspect:1.6,at:10.08)
expect(adjustable.box.width > recommended.width && adjustable.box.height > recommended.height,"Hand resize updates both dimensions")
adjustable.sample([],aspect:1.6,at:10.12)
expect(adjustable.held == nil && adjustable.step == .edit,"Lost pinch during setup cannot control the desktop")
adjustable.recenter()
for n in 0..<38 { adjustable.sample(editorHand(adjustable.box.corners[0],0.82),aspect:1.6,at:11+Double(n)*0.04) }
expect(adjustable.step == .trace,"Hands-free dwell starts the trace")
calibration.beginTrace()
settle([finger(1.14,0.57)])
expect(calibration.trace.index == 0 && calibration.trace.coverage == 0,"Wrong starting corner cannot advance")
func walk(_ session:inout Calibrator,_ clock:inout Double,side:Side,other:[Hand] = [],offset:Double = 0,frames:Int = 28) {
    let box = session.box, edge = session.trace.side, current = session.trace.index
    for i in 0...frames {
        let u = Double(i)/Double(frames)
        let deviation = (u > 0.05 && u < 0.94) ? offset : 0
        let delta = edge.isMultiple(of:2) ? Point(0,deviation) : Point(deviation,0)
        let q = Calibration.display[edge].toward(Calibration.display[(edge+1)%4],u) + delta
        let p = box.camera(q)
        let h = finger(p.x*box.aspect,p.y,0.78,side)
        session.sample([h]+other,aspect:box.aspect,at:clock); clock += 0.04
        if session.trace.index != current { break }
    }
}
var jumping = calibration
var badClock = clock
walk(&jumping,&badClock,side:.right,frames:2)
expect(jumping.trace.index == 0,"Corner jumps cannot substitute for a measured edge")
for _ in 0..<4 { walk(&calibration,&clock,side:.right) }
expect(calibration.step == .trace && calibration.trace.lap == 2,"One lap alone cannot save a calibration")
var uneven = calibration
badClock = clock
walk(&uneven,&badClock,side:.right,offset:0.102)
expect(uneven.trace.retry && uneven.trace.index == 4,"Inconsistent top edge retries in isolation")
walk(&uneven,&badClock,side:.right,offset:0.072)
expect(uneven.trace.index == 5 && !uneven.trace.retry,"Repeatable new reach clears the flagged edge")
for _ in 0..<3 { walk(&uneven,&badClock,side:.right) }
expect(uneven.result.corners[0].y < recommended.corners[0].y-0.008,"Repeated undershoot refines top edge")
uneven.edit()
expect(uneven.step == .edit && uneven.trace.index == 0 && uneven.result.corrections.isEmpty,"Edit discards stale samples")
for _ in 0..<4 { walk(&calibration,&clock,side:.right,frames:40) }
expect(calibration.step == .squeeze && calibration.trace.differences.count == 4,"Clockwise laps at different speeds are compared by position")
settle([finger(0.86,0.46,0.20)])
expect(calibration.step == .verify && calibration.check == 0,"Refinement follows pinch capture")
func inverse(_ profile:Calibration,_ target:Point) -> Point {
    profile.center + (profile.corners[1]-profile.corners[0])*(target.x-0.5) + (profile.corners[3]-profile.corners[0])*(target.y-0.5)
}
let samples15 = calibration.result.targets!
expect(samples15.count == 9 && samples15[0].x < 0.05 && samples15[0].y < 0.08 && samples15[4].x > 0.95,"Nine checks cover actual edges")
settle([finger(0.86,0.46,0.72)])
expect(calibration.check == 0,"Centre cannot satisfy a corner check")
for (i,t) in samples15.enumerated() {
    let p = inverse(calibration.result,t)
    settle([finger(p.x*1.6,p.y,0.72)],17)
    expect(calibration.check == i+1,"Check \(i+1) recorded exactly once")
}
expect(calibration.step == .steady && calibration.check == 9,"All full fits enter personal steadiness measurement")
var skipLearning = calibration
skipLearning.skipMeasurement()
expect(skipLearning.step == .complete && skipLearning.result.steadiness == nil,"Can keep the fitted reach if learning is skipped")
settle([finger(0.86,0.46,0.72)],76)
let fit = calibration.result
expect(calibration.step == .complete && fit.valid && fit.closedGap == 0.2 && fit.openGap == 0.72,"Calibrated gap saved")
expect(fit.map(Point(0.86,0.46),1.6,gain:1).distance(mid) < 1e-8, "Personal centred aim")
expect(fit.map(Point(0.57,0.635),1.6,gain:1) == Point(0,0) && fit.map(Point(1.18,0.24),1.6,gain:1,precision:true) == Point(1,1),"Both edges reachable in precision mode")
expect(fit.map(Point(1.0,0.46),1.6,gain:1,precision:true).x < fit.map(Point(1.0,0.46),1.6,gain:1).x,"Precision reduces movement near the centre")
let reread = try JSONDecoder().decode(Calibration.self,from:JSONEncoder().encode(fit))
expect(reread == fit && reread.valid,"Personal settings survive restart")
var badFit = fit; badFit.corners[0] = fit.center
expect(!badFit.valid && events(united(singleTap,profile:badFit)).isEmpty,"Reject invalid calibration")
let sizedOpen = finger(0.86,0.46,0.72)
expect(events(united(series(sizedOpen,8)+series(finger(0.86,0.46,0.33),4)+series(sizedOpen,2),profile:fit)) == shortActions,"Personalized pinch threshold changes actual click recognition")
var many = Calibrator(side:nil)
for n in 0..<40 { many.sample([neutral,tagged(neutral,.left)],aspect:1.6,at:Double(n)*0.04) }
expect(many.step == .rest && many.progress == 0,"Two hands cannot contaminate one calibration")
expect(fit.map(Point(0.57,0.635),1.6,gain:0.7,precision:true) == Point(0,0),"Low sensitivity keeps corners reachable")
var missingTarget = Interaction()
expect(wheelPath.enumerated().allSatisfy { n,h in
    missingTarget.step(h,time:Double(n)*0.04,aspect:1.6).gesture?.action == nil
}, "No scroll without a real target")
// A deliberately skewed quadrilateral entirely left of the camera's midline.
let skew = [Point(0.12,0.59),Point(0.37,0.67),Point(0.40,0.39),Point(0.15,0.32)]
let leftFit = Calibration(center:Point(0.23,0.49),corners:skew,side:.left)
expect(leftFit.valid,"Left-hand tilted reach accepted")
for (i,k) in skew.enumerated() {
    expect(leftFit.map(Point(k.x*1.6,k.y),1.6,gain:1).distance(Calibration.display[i]) < 0.00001,"Skewed corner \(i+1) reaches actual edge")
    let b = skew[(i+1)%4]
    let a = k.toward(b,0.5)
    expect(leftFit.project(a).distance(Calibration.display[i].toward(Calibration.display[(i+1)%4],0.5)) < 0.000001,"Edge \(i+1) stays straight")
}
expect(leftFit.project(leftFit.center) == mid,"Left of camera maps to screen centre")
expect(!Calibration(center:mid,corners:[skew[2],skew[1],skew[0],skew[3]]).valid,"Reject crossed or reversed corners")
expect(!Calibration(center:mid,corners:skew).valid, "Reject neutral point outside reach")
expect(!Calibration(center:mid,corners:Array(repeating:mid,count:4)).valid,"Reject a degenerate reach")
expect(!Calibration(center:mid,corners:[]).valid,"Reject a malformed saved fit")
var book = Profiles(); book.save(leftFit)
expect(book.forHand(.left) == leftFit && book.forHand(.right).valid && book.forHand(.right).center.x > 0.5,"Second hand gets a mirrored fallback reach")
book.save(fit)
expect(book.forHand(.left) == leftFit && book.forHand(.right) == fit,"Separate hand profiles survive switching")
let savedProfiles = try JSONDecoder().decode(Profiles.self,from:JSONEncoder().encode(book))
expect(savedProfiles.left == leftFit && savedProfiles.right == fit,"Both hand profiles round-trip")
expect(fit.corrections.count == 9,"All nine precision targets sampled")
var relaxed = finger(0.8,0.405,0.8); relaxed.pointing = false
var displaced = relaxed; displaced.palm.x = 1.025
let clutch = united(pointOn+series(relaxed,6)+series(displaced,5)+series(finger(1.025),8))
expect(clutch.last?.cursor.position?.distance(mid) ?? 1 < 0.001, "Regripping away from the original position does not jump")
expect(events(clutch) == [.move(mid),.move(mid)],"Clutch never clicks or starts a drag")
var tucked = pressed; tucked.pinchReachable = false
expect(events(united(pointOn+series(tucked,12)+noHand)) == [.move(mid)],"Closing into a resting fist cannot click")
let buttonPoint = AssistMath.pull(mid,rect:CGRect(x:799,y:494,width:70,height:20),bounds:display)
expect(buttonPoint.x > 0.5 && buttonPoint.x < 0.504,"Optional assist nudges at most five display points")
expect(AssistMath.pull(mid,rect:CGRect(x:801,y:494,width:70,height:20),bounds:display) == mid,"No pull across control boundaries")
let rails = Rails(origin:Point(1320,905),display:Point(1601,1001))
func railHand(_ side:Side, _ rail:Rail, _ f:Double, _ gap:Double = 0.94) -> Hand {
    let px = (rails.origin.x+Rails.start+Rails.travel*f)/1600
    let py = (rails.origin.y+rail.y)/1000
    return finger((0.50+(px-0.5)*0.54)*1.6,0.405-(py-0.5)*0.52,gap,side)
}
func hudStream(_ frames:[[Hand]]) -> [RailResult] {
    var hud = HUDInput()
    return frames.enumerated().map { k,h in
        hud.step(h,time:Double(k)*0.04,aspect:1.6,rails:rails,profiles:Profiles(),primary:nil,cursor:nil,gain:1,scroll:1,precision:false)
    }
}
for hand in [Side.left,Side.right] {
    for r in Rail.allCases {
        let near = railHand(hand,r,0.35), contact = railHand(hand,r,0.35,0.10)
        let far = railHand(hand,r,1.24,0.1)
        let hover = series(near,6), holdFrames = series(contact,6)
        let feed = hudStream(hover+holdFrames+series(far,6)+series(near,4))
        let commits = feed.compactMap { $0.committed }
        expect(feed[4].cue?.rail == r && feed[4].cue?.grabbed == false,"\(hand) finds \(r) track")
        expect(feed[7].cue?.grabbed == true && feed.dropFirst(6).allSatisfy { $0.exclusive },"HUD captures pinch until released")
        expect(commits.count == 1 && commits[0].0 == r && commits[0].1 > 1.0,"\(hand) can adjust \(r) beyond screen rail")
        expect(hudStream(holdFrames+series(near,3)).allSatisfy { $0.committed == nil },"Arriving pinched cannot set speed")
        expect(hudStream(hover+holdFrames+noHand).allSatisfy { $0.committed == nil },"Missing hand cancels setting")
        let wrong = railHand(hand == .left ? .right : .left,r,0.35)
        expect(hudStream(hover+holdFrames+series(wrong,8)).allSatisfy { $0.committed == nil },"Another hand cannot release the captured slider")
    }
}
expect(hudStream(singleTap).allSatisfy { !$0.exclusive && $0.cue == nil },"Outside the HUD an ordinary click is untouched")
let second = railHand(.right,.pointer,0.46)
expect(HUDInput.approach([second],selected:.left,aspect:1.6,rails:rails,profiles:Profiles(),gain:1,precision:false) != nil,"Secondary aim cue appears near the speed rail")
expect(HUDInput.approach([aimed],selected:.left,aspect:1.6,rails:rails,profiles:Profiles(),gain:1,precision:false) == nil,"No secondary pointer on the rest of the desktop")
expect(HUDInput.approach([second],selected:.right,aspect:1.6,rails:rails,profiles:Profiles(),gain:1,precision:false) == nil,"Primary hand never gets a duplicate pointer")
var controlSession = Interaction(), hudSession = HUDInput()
let leftSteps = series(tagged(aimed,.left),8)
let adjustment = series(second,6) + series(railHand(.right,.pointer,0.46,0.12),3) + series(railHand(.right,.pointer,0.84,0.11),7) + series(second,4)
var emitted = [MouseAction](), settings = [(Rail,Double)]()
for (n,hands) in (leftSteps+adjustment.map { [tagged(aimed,.left)]+$0 }).enumerated() {
    let t = Double(n)*0.04
    let change = hudSession.step(hands,time:t,aspect:1.6,rails:rails,profiles:Profiles(),
                                 primary:controlSession.controllingHand,cursor:controlSession.aimed,gain:1,scroll:1,precision:false)
    if let setting = change.committed { settings.append(setting) }
    if change.exclusive { controlSession.cancel(); continue }
    let f = controlSession.step(hands,time:t,aspect:1.6,tracking:Tracking(side:.left))
    emitted.append(contentsOf:f.cursor.events)
}
expect(emitted == [.move(mid)] && settings.count == 1 && settings[0].1 > 1.35,"Right hand grabs HUD while left steers with zero desktop clicks")
var originalJoints = j
originalJoints[.index] = Point(0.4,0.63)
let oldKnuckles = Hand.read(originalJoints)!
originalJoints[.index] = Point(0.5,0.52); originalJoints[.thumb] = Point(0.5,0.52)
originalJoints[.indexBase] = Point(0.51,0.486)
expect(Hand.read(originalJoints)?.palm == oldKnuckles.palm,"Moving the thumb, index tip and index base cannot steer")
var leftCalibration = Calibrator(side:.left)
var time14 = 0.0
func feedLeft(_ p:Point, rest:Bool = false, closed:Bool = false) {
    for k in 0..<41 {
        var h = finger((p.x+sin(Double(k))*0.0007)*1.6,p.y,closed ? 0.13 : 1.1,.left)
        if rest { h.pointing = false }
        leftCalibration.sample([h,aimed],aspect:1.6,at:time14)
        time14 += 0.04
    }
}
feedLeft(Point(0.2,0.24),rest:true);feedLeft(leftFit.center)
expect(leftCalibration.step == .edit,"Left calibration ignores the right hand")
var tilt = leftCalibration.box; tilt.angle = 17; tilt.constrain()
leftCalibration.adjust(tilt,dragging:false)
leftCalibration.beginTrace()
for _ in 0..<8 { walk(&leftCalibration,&time14,side:.left,other:[aimed]) }
expect(leftCalibration.step == .squeeze,"Two tilted laps work with an idle second hand")
feedLeft(leftCalibration.result.center,closed:true)
expect(leftCalibration.step == .verify && leftCalibration.result.valid,"Full left fit reaches the precision test")
let rawFit = leftCalibration.result
for q in rawFit.targets! {
    let p = inverse(rawFit,q+Point(0.009,0.004))
    feedLeft(p)
}
feedLeft(rawFit.center)
feedLeft(rawFit.center)
let tuned = leftCalibration.result
expect(leftCalibration.step == .complete && tuned.side == .left && tuned.valid,"Left-hand verification finishes after nine holds")
expect(leftCalibration.averageMiss > 10 && leftCalibration.averageMiss < 18,"Display-point error measured before correction")
func project15(_ f:Calibration,_ q:Point) -> Point {
    let p = inverse(f,q)
    return f.map(Point(p.x*1.6,p.y),1.6,gain:1)
}
expect(rawFit.targets!.allSatisfy { project15(tuned,$0+Point(0.009,0.004)).distance($0) < 0.005 },"Offsets correct repeated deviations across the whole display")
expect(Calibration.display.allSatisfy { project15(tuned,$0).distance($0) < 1e-8 },"Tuning never blocks exact corners")
expect(tuned.reflected().valid && tuned.reflected().side == .right,"Guided profile mirrors to the other hand")
let tl = rawFit.corners[0], tr = rawFit.corners[1]
let stepDown = Point(0,-0.01)
expect((rawFit.project(tl+stepDown)-rawFit.project(tl)).distance(rawFit.project(tr+stepDown)-rawFit.project(tr)) < 1e-7,"Equal motion at both upper corners gives equal displacement")
var broken = tuned; broken.corners[0].y -= 0.05
expect(!broken.valid,"Reject skew in guided profiles")
var invalidTargets = tuned; invalidTargets.targets = []
expect(!invalidTargets.valid,"Reject corrupted target data")
var late = Pointer()
var moving = [Double]()
for i in 0..<45 {
    let p = inverse(rawFit,Point(0.15+0.014*Double(i),0.5))
    let h = finger(1.6*p.x,p.y,(i == 30 || i == 34) ? 1.21 : 1.30,.left)
    let frame = late.step([h],time:Double(i)/30,aspect:1.6,side:.left,profile:rawFit)
    if let p = frame.position { moving.append(p.x) }
}
expect(moving.count >= 38 && zip(moving,moving.dropFirst()).allSatisfy { $1 > $0+0.01 },"A 0.09 finger-gap change cannot freeze a sweep")
expect(abs(moving.last!-(0.15+0.014*44)) < 0.005,"Low-latency sweep stays close to the moving target")
let gentle = series(finger(0.8,0.405,0.86),2)+series(finger(0.805,0.404,0.70),1)+series(finger(0.81,0.403,0.45),1)
expect(mouseActions(pointOn+gentle+squeeze+openAgain).last == .click(mid),"Click looks back to steady aim after a moving squeeze")
var holdEngine = Pointer()
var holdDistances:[Double] = []
for n in 0..<100 {
    let f = Double(n)
    let h = finger(0.8+0.004*cos(f*2.8),0.405+0.002*sin(f*2.4))
    if let p = holdEngine.step([h],time:f/30,aspect:1.6,side:.right).position,n > 20 {
        holdDistances.append(p.distance(mid))
    }
}
expect(holdDistances.count == 79 && holdDistances.reduce(0,+)/79 < 0.002,"Damp alternating micro-movements while holding still")
let testDisplays = [Point(1024,640),Point(1440,900),Point(1728,1117),Point(3840,2160)]
expect(testDisplays.allSatisfy { display in
    Calibration.grid(for:display).allSatisfy { q in
        min(q.x,1-q.x)*display.x >= 47 && min(q.y,1-q.y)*display.y >= 60
    }
},"Rings stay visible near the edges of small and large displays")
var missing = Calibrator(side:.left)
for k in 0..<50 {
    let p = finger(0.8,0.405,0.82,.right)
    missing.sample([p],aspect:1.6,at:Double(k)/30)
}
expect(missing.step == .rest && missing.raw == nil,"Fixed hand cannot be replaced during calibration")
var warm = Perimeter()
for n in 0...4 { _ = warm.sample(Point(Double(n)*0.1,0),at:Double(n)*0.04) }
let progressBefore = warm.coverage
_ = warm.sample(Point(1,0),at:1.0)
expect(warm.coverage == progressBefore && warm.index == 0,"A lost section cannot be filled by jumping to a corner")
let loaded = try JSONDecoder().decode(Profiles.self,from:JSONEncoder().encode(Profiles(left:tuned,right:leftFit.reflected(),latest:.left)))
expect(loaded.left == tuned && loaded.right?.guided == false,"New and existing hand profiles persist together")
let unverified = Calibration(center:fit.center,corners:fit.corners,targets:fit.targets)
for gain in [0.7,1.0,1.8] {
    for precise in [false,true] {
        expect(zip(unverified.corners,Calibration.display).allSatisfy { p,edge in
            unverified.map(Point(p.x*1.6,p.y),1.6,gain:gain,precision:precise).distance(edge) < 1e-8
        },"Full screen stays reachable at \(gain)× with precision \(precise)")
    }
}

// Per-hand motion training and target acquisition use deterministic positions.
// No Accessibility calls, screenshots or desktop events are needed here.
let quietProfile = SteadyProfile(radius:Point(0.009,0.003),window:Point(0.16,0.11))
func vibration(_ t:Double,rate:Double = 6.0) -> Point {
    let phase = 2*Double.pi*t
    return Point(0.011*sin(rate*phase)+0.0018*sin(10.7*phase),
                 0.004*cos(4.3*phase)+0.0008*cos(8.8*phase))
}
func train(fps:Double,rate:Double=6.0) -> SteadyProfile? {
    var m = SteadyMeasurement()
    for i in 0...Int(3*fps) {
        let t = Double(i)/fps
        if let result = m.add(mid+vibration(t,rate:rate),time:t) { return result }
    }
    return nil
}
for frequency in [4.5,6.0,8.0] {
    for fps in [24.0,30.0,60.0] {
        let learned = train(fps:fps,rate:frequency)!
        expect(learned.valid && learned.radius.x > learned.radius.y*1.9 && abs(learned.radius.x-0.011) < 0.003,"Per-axis amplitude \(frequency) at \(fps) fps")
        expect(abs(learned.window.x-1/frequency) < 0.025 && abs(learned.window.y-1/4.3) < 0.035,"Time-based period estimate \(frequency) at \(fps) fps")
        var damp = SteadyFilter()
        var rawEnergy = 0.0, filteredEnergy = 0.0
        for n in 0..<Int(fps*4) {
            let time = Double(n)/fps
            let signal = vibration(time+0.34,rate:frequency+0.22)
            let raw = mid+signal*1.5
            let stable = damp.update(raw,at:time,profile:learned,gain:1.5,mode:.balanced,precision:false)
            if time > 0.65 {
                rawEnergy += pow(raw.distance(mid),2)
                filteredEnergy += pow(stable.distance(mid),2)
            }
        }
        expect(filteredEnergy < rawEnergy*0.17,"Stabilisation tolerates a changed rhythm \(frequency) at \(fps) fps")
    }
}
var shortHold = SteadyMeasurement()
for i in 0..<40 { _ = shortHold.add(mid,time:Double(i)/30) }
shortHold.interrupt(2)
expect(shortHold.progress == 0,"Tracking loss resets the measurement")
var sweeping = SteadyMeasurement()
expect((0...100).allSatisfy { n in sweeping.add(Point(0.2+Double(n)*0.005,0.5),time:Double(n)/30) == nil },"A sweep cannot teach the filter to cancel intended motion")
var trainingFit = tuned
trainingFit.steadiness = nil
var learn = Calibrator(refining:trainingFit,display:Point(1440,900))
for n in 0..<90 { learn.sample([finger(0.7,0.4,1.1,.right)],aspect:1.6,at:Double(n)/30) }
expect(learn.step == .steady && learn.progress == 0,"Quick training cannot learn the wrong hand")
for n in 0..<87 {
    let t = Double(n)/30
    let pt = inverse(trainingFit,mid+vibration(t))
    learn.sample([finger(pt.x*1.6,pt.y,0.8,.left),aimed],aspect:1.6,at:4+t)
}
var comparison = learn.result
let fittedMotion = comparison.steadiness
comparison.steadiness = nil
expect(learn.step == .complete && comparison == trainingFit && fittedMotion?.valid == true,"Quick hold adds shake measurements without changing reach or pinch")
let restored16 = try JSONDecoder().decode(Calibration.self,from:JSONEncoder().encode(learn.result))
expect(restored16 == learn.result && restored16.reflected().steadiness == nil,"Motion profile survives restart without copying it to the opposite hand")
var malformed = learn.result; malformed.steadiness = SteadyProfile(radius:mid,window:mid)
expect(!malformed.valid,"Malformed stabilisation data rejected")
var fastCheck = SteadyFilter(), lagValues = [Double](), stopValues = [Double]()
for i in 0...65 {
    let t = Double(i)/30
    let raw = Point(0.1+min(0.8,0.8*t),0.5)
    let q = fastCheck.update(raw,at:t,profile:quietProfile,gain:1.5,mode:.balanced,precision:false)
    if i >= 5 && i < 30 { lagValues.append(abs(q.x-raw.x)/0.8) }
    if i > 30 { stopValues.append(q.x) }
}
expect(stopValues.allSatisfy { $0 <= 0.90001 },"No overshoot after stopping")
expect(lagValues.max()! < 0.030,"Fast continuous sweeps stay under one frame of filter delay at 30 fps")
var fineCheck = SteadyFilter(), fine = mid
for i in 0...60 {
    let raw = Point(0.5+min(0.006,Double(i)*0.00018),0.5)
    fine = fineCheck.update(raw,at:Double(i)/30,profile:quietProfile,gain:1.5,mode:.balanced,precision:false)
}
expect(fine.x > 0.504,"Deliberate fine movements within the learned range still work")
expect(fineCheck.update(Point(0.16,0.82),at:3.5,profile:quietProfile,gain:1,mode:.strong,precision:false) == Point(0.16,0.82),"No old filtering state after lost tracking")
let tinyButton = CGRect(x:810,y:487,width:32,height:26)
let adjacent = CGRect(x:846,y:487,width:32,height:26)
func atButton(_ x:Double) -> Point { Point(x/1600,0.5) }
var field = TargetMotion()
let initial = field.step(atButton(793),rect:nil,bounds:display,at:0)
let approach = field.step(atButton(801),rect:tinyButton,bounds:display,at:0.04)
expect(approach.point.x < atButton(801).x && approach.point.x > initial.point.x && !approach.inside,"Approach slows near the target without crossing its boundary")
let acquired = field.step(atButton(811),rect:tinyButton,bounds:display,at:0.08)
expect(acquired.inside && acquired.point.x > atButton(811).x && acquired.point.x <= atButton(816).x,"Guide only inside the button by at most five points")
let escape = field.step(atButton(807),rect:tinyButton,bounds:display,at:0.12)
expect(escape.point == atButton(807) && !escape.inside,"Leaving a control releases instantly")
let pass = field.step(atButton(830),rect:tinyButton,bounds:display,at:0.14)
expect(pass.point == atButton(830) && !pass.inside,"Quick passes stay free of magnetic clicks")
expect(TargetMotion.nearest(CGPoint(x:844,y:500),[tinyButton,adjacent]) == nil,"Ambiguous gap between controls ignored")
expect(TargetMotion.nearest(CGPoint(x:848,y:500),[tinyButton,adjacent]) == adjacent,"Direct hit wins over neighbour")
for kind in ["AXButton","AXPopUpButton","AXCheckBox","AXRadioButton","AXLink","AXSwitch"] {
    expect(TargetMotion.eligible(kind,enabled:true,rect:tinyButton) && !TargetMotion.eligible(kind,enabled:false,rect:tinyButton),"Only enabled \(kind) eligible")
}
expect(!TargetMotion.eligible("AXTextField",enabled:true,rect:tinyButton) && !TargetMotion.eligible("AXButton",enabled:true,rect:display),"No pull on text fields or large surfaces")
var aimedClicks = [MouseAction](), assistedPointer = Pointer(), targetCalls = 0
let nudged = Point(0.502,0.5)
for (i,h) in singleTap.enumerated() {
    let output = assistedPointer.step(h,time:Double(i)*0.04,aspect:1.6,side:.right,assist:{ _ in
        targetCalls += 1; return AssistedAim(point:nudged,inside:true)
    })
    aimedClicks.append(contentsOf:output.events)
}
expect(aimedClicks == [.move(nudged),.click(nudged)] && targetCalls == pointOn.count,"One click lands at the assisted pointer location with no new assist during pinch")
var scrollingHelp = Interaction(), scrollCalls = 0
for (n,frame) in (pointOn+wheelPath).enumerated() {
    _ = scrollingHelp.step(frame,time:Double(n)*0.04,aspect:1.6,assist:{ p in
        scrollCalls += 1;return AssistedAim(point:p)
    })
}
expect(scrollCalls == pointOn.count,"Scroll locks out target assistance")
var draggingHelp = Pointer(), dragCalls = 0
for (n,frame) in (holdOn+dragPath).enumerated() {
    _ = draggingHelp.step(frame,time:Double(n)*0.04,aspect:1.6,side:.right,assist:{ p in
        dragCalls += 1;return AssistedAim(point:p)
    })
}
expect(dragCalls == pointOn.count,"An active drag never grabs a passing button")
var slowEngine = SteadyFilter(), slowLag = [Double]()
let broadMotion = SteadyProfile(radius:Point(0.020,0.020),window:Point(0.10,0.12))
for n in 0..<100 {
    let t = Double(n)/30
    let physical = Point(0.2+0.25*max(0,t-0.5),0.5)
    let p = slowEngine.update(physical,at:t,profile:broadMotion,gain:1.5,mode:.balanced,precision:false)
    if t > 1.1 { slowLag.append(abs(physical.x-p.x)/0.25) }
}
expect(slowLag.max()! < 0.02,"Large shake measurements do not suppress a sustained slow approach")
var reachEdge = SteadyFilter()
for i in 0...30 {
    let t = Double(i)/30
    let edge = reachEdge.update(i < 15 ? mid : Point(1,0),at:t,profile:broadMotion,gain:1.5,mode:.strong,precision:true)
    if i == 30 { expect(edge == Point(1,0),"Strong damping still reaches exact display boundaries") }
}
var practiceHelp = TargetMotion(), lastNudge = mid
let buttonBox = CGRect(x:799,y:494,width:70,height:20)
for k in 0..<150 { lastNudge = practiceHelp.step(mid,rect:buttonBox,bounds:display,at:Double(k)/30).point }
expect(lastNudge.distance(mid) < 0.004 && lastNudge.x > mid.x,"Guidance cannot build up while dwelling")

// A folded index can touch the thumb throughout the gesture. Exercise the
// actual landmark decoder before the combined pointer/gesture dispatcher.
let raisedJoints:[Joint:Point] = [
    .wrist:Point(0.80,0.29), .thumb:Point(0.737,0.464),
    .indexBase:Point(0.735,0.461), .indexPIP:Point(0.732,0.518), .index:Point(0.739,0.465),
    .middleBase:Point(0.79,0.475), .middlePIP:Point(0.794,0.56), .middle:Point(0.795,0.655),
    .ringBase:Point(0.845,0.463), .ringPIP:Point(0.851,0.525), .ring:Point(0.844,0.46),
    .littleBase:Point(0.895,0.438), .littlePIP:Point(0.898,0.495), .little:Point(0.887,0.448)
]
let raisedRight = tagged(Hand.read(raisedJoints)!,.right)
let raisedLeft = tagged(Hand.read(raisedJoints.mapValues { Point(1.6-$0.x,$0.y) })!,.left)
let bird = series(raisedRight,32)
expect(raisedRight.middleRaised && raisedLeft.middleRaised,"Isolated raised middle finger works on either hand")
expect(raisedRight.gap < 0.1 && !raisedRight.pinched() && !raisedRight.pinchReachable &&
       !raisedRight.middlePinch(Calibration()) && !raisedRight.canAim(Calibration()),
       "Tucked thumb cannot initiate click, scroll, aim or HUD pinch")
var unseenThumb = raisedJoints
unseenThumb[.thumb] = nil
expect(Hand.read(unseenThumb)?.middleRaised == true,"A hidden thumb is allowed")
for key in [Joint.index, .ring, .little, .middle, .indexPIP, .ringPIP, .middlePIP, .littlePIP] {
    var incomplete = raisedJoints
    incomplete[key] = nil
    expect(Hand.read(incomplete)?.middleRaised != true,"Missing \(key) cannot prove a raised middle finger")
}
for key in [Joint.index,.ring,.little] {
    var extraFinger = raisedJoints
    extraFinger[key]!.y = 0.636
    expect(Hand.read(extraFinger)?.middleRaised == false,"Another extended \(key) rejects minimise")
}
var foldedJoints = raisedJoints
foldedJoints[.middle] = Point(0.79,0.449)
expect(Hand.read(foldedJoints)?.middleRaised == false,"Relaxed fist ignored")
var obscured = raisedJoints
obscured[.ring] = nil
obscured[.ringDIP] = Point(0.848,0.49)
let hiddenTip = tagged(Hand.read(obscured)!,.right)
let intermittent = (0...28).map { [$0.isMultiple(of:3) ? hiddenTip : raisedRight] }
expect(actions(united(intermittent)) == [.minimize],"Intermittently hidden tip with a visibly curled joint keeps the same countdown")
obscured[.ringDIP] = Point(0.848,0.565)
expect(Hand.read(obscured)?.middleRaised == false,"An upward last joint with no tip cannot count as folded")
obscured[.ringDIP] = Point(0.848,0.49)
obscured[.index] = nil
obscured[.indexDIP] = Point(0.732,0.485)
expect(Hand.read(obscured)?.middleRaised == false,"Two missing folded tips are too ambiguous")
let slantedSign = raisedJoints.mapValues { p in
    let dx = p.x-0.80, dy = p.y-0.29
    return Point(0.80+0.866*dx-0.5*dy,0.29+0.5*dx+0.866*dy)
}
expect(Hand.read(slantedSign)?.middleRaised == true,"Thirty degrees of wrist tilt still works")
let sidewaysSign = raisedJoints.mapValues { Point(0.8 + $0.y - 0.46,0.5 - $0.x + 0.8) }
expect(Hand.read(sidewaysSign)?.middleRaised == false,"Sideways and horizontal poses ignored")
var thumbNearTip = raisedJoints
thumbNearTip[.thumb] = Point(0.795,0.65)
expect(Hand.read(thumbNearTip)?.middleRaised == false,"Touching the middle fingertip is never the raised sign")
let longBird = united(series(raisedRight,220))
expect(actions(longBird) == [.minimize] && events(longBird).isEmpty,"Long hold minimises one window only, without mouse events")
expect(longBird[0].beganMinimize && abs(longBird[4].progress - 0.8) < 0.001 &&
       longBird.firstIndex(where:{ $0.gesture?.action == .minimize }) == 5,"Minimise fires at 200 ms at 25 fps")
for fps in [15, 24, 30, 60] {
    var input = Interaction()
    let frames = (0...fps).map { input.step([raisedLeft],time:Double($0)/Double(fps),aspect:1.6,tracking:pref) }
    let first = frames.firstIndex { $0.gesture?.action == .minimize }
    expect(first == Int(ceil(0.2*Double(fps))) && actions(frames) == [.minimize] && events(frames).isEmpty,
           "Minimise once at the first frame at or after 200 ms at \(fps) fps")
}
var sparseSign = Interaction()
expect(actions([0.0, 0.1, 0.2].map { sparseSign.step([raisedRight],time:$0,aspect:1.6) }).isEmpty,
       "Three widely spaced sightings cannot trigger a minimise")
expect(actions(united(series(raisedRight,5)+rest)).isEmpty,"Lowering at 160 ms cancels")
expect(actions(united(series(raisedRight,5)+[[],[],[]]+series(raisedRight,5))).isEmpty,"A missing hand interrupts the countdown")
expect(actions(united(bird+noHand+bird)) == [.minimize],"Brief loss cannot minimise a second window")
expect(actions(united(bird+rest+bird)) == [.minimize,.minimize],"Lowering and raising again minimises once more")
expect(actions(united(bird,Tracking(side:.left))).isEmpty,"Unselected hand cannot minimise")
expect(actions(united(series(raisedLeft,30),pref)) == [.minimize],"Left-hand selection can minimise")
expect(actions(united(bird.map { $0+[idleRight] },dual)) == [.minimize],"Visible idle hand in Both does not block minimise")
expect(actions(united(Array(repeating:[raisedLeft,raisedRight],count:40),dual)).isEmpty,"Two simultaneous signs are ambiguous")
expect(actions(united(series(raisedRight,5)+series(raisedLeft,5))).isEmpty,"Cannot hand off an unfinished countdown")
var farSign = raisedRight
farSign.palm.x += 0.26
expect(actions(united(series(raisedRight,5)+series(farSign,5))).isEmpty,"A fast hand jump resets the hold")
var drifting = raisedRight
let naturalMotion = (0..<36).map { n -> [Hand] in
    drifting.palm.x = raisedRight.palm.x + sin(Double(n))*0.012
    return [drifting]
}
expect(actions(united(naturalMotion)) == [.minimize],"Small variations in position still permit a deliberate hold")
let toBird = united(pointOn+bird+rest)
expect(actions(toBird) == [.minimize] && events(toBird) == [.move(mid)],"Raising from active aim avoids clicks")
expect(events(united(pointOn+squeeze+bird)) == [.move(mid)],"Folding into the sign cancels an uncommitted tap")
let birdAndDrag = united(holdOn + Array(repeating:[pressed,raisedLeft],count:32) + openAgain,dual)
expect(actions(birdAndDrag).isEmpty && events(birdAndDrag) == [.move(mid),.down(mid),.up(mid)],"Another hand cannot interrupt a drag")
let birdAndScroll = united(Array(repeating:[peaceHand(0.8,0.405,side:.right),raisedLeft],count:36),dual)
expect(actions(birdAndScroll).isEmpty && birdAndScroll.last?.cursor.phase == .scrolling,"A second sign cannot hijack scrolling")
let birdPlusPinch = united(Array(repeating:[pressed,raisedLeft],count:35),dual)
expect(actions(birdPlusPinch).isEmpty && events(birdPlusPinch).isEmpty,"Tucked thumb and another pinch cannot zoom")
expect(actions(united(lock+bird+rest+lock,dual)) == [.lock(true),.lock(false)],"Locked mode blocks minimising")
expect(actions(united(shaka+rest+bird)) == [.voice,.minimize],"Surfer sign and minimise remain distinct")
expect(Output.keyboard(.minimize) == nil,"Minimise never sends a key to the foreground app")
let oldSettings = Data(#"{"speed":1.5,"invertScroll":true,"invertSpaces":false,"spaces":true,"zoom":true,"horizontalZoom":false,"voice":false,"pointer":false}"#.utf8)
var legacySettings = try JSONDecoder().decode(Options.self,from:oldSettings)
expect(legacySettings.minimizeEnabled && !legacySettings.voice && legacySettings.speed == 1.5 && legacySettings.invertScroll,
       "1.6 gesture settings survive migration with minimise enabled")
legacySettings.minimizeEnabled = false
let birdOff = try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(legacySettings))
expect(!birdOff.minimizeEnabled && actions(united(bird,Tracking(),birdOff)).isEmpty,"Minimise toggle persists and disables action")
var interrupted = Interaction()
for n in 0..<5 { _ = interrupted.step([raisedRight],time:Double(n)*0.04,aspect:1.6) }
expect(interrupted.step([raisedRight],time:1.1,aspect:1.6).beganMinimize,"Stale camera frames restart the full hold")
interrupted.cancel()
expect(interrupted.step([raisedRight],time:1.2,aspect:1.6).beganMinimize,"Input reset drops all partial progress")

// Focus can change between windows of the same app. Exercise the production
// commit path using fake targets so tests cannot minimise the user's windows.
var focusID:Int? = 11
var reads = 0
var minimized = [Int]()
var allowedWindow = true
var windows = WindowMinimizer(focused:{ reads += 1; return focusID },minimize:{ id in
    if allowedWindow { minimized.append(id) }
    return allowedWindow
})
let begin = longBird[0], partial = longBird[4], commit = longBird[5]
_ = windows.update(begin,pending:true,live:false)
expect(windows.update(commit,pending:false,live:false) == "Minimise detected" && reads == 0 && minimized.isEmpty,
       "Practice reports the sign without even querying real windows")
_ = windows.update(begin,pending:true,live:true)
focusID = 12
_ = windows.update(partial,pending:true,live:true)
expect(windows.update(commit,pending:false,live:true) == "Window changed" && minimized.isEmpty,"Changing focus during a hold cancels the action")
focusID = nil
_ = windows.update(begin,pending:true,live:true)
focusID = 13
expect(windows.update(commit,pending:false,live:true) == "No window available" && minimized.isEmpty,"A window that appears late cannot be targeted")
_ = windows.update(begin,pending:true,live:true)
_ = windows.update(InteractionFrame(),pending:false,live:true)
expect(windows.update(commit,pending:false,live:true) == "No window available" && minimized.isEmpty,"Cancellation releases the bound window")
_ = windows.update(begin,pending:true,live:true)
allowedWindow = false
expect(windows.update(commit,pending:false,live:true) == "Can't minimise" && minimized.isEmpty,"Unsupported windows do not fall back to another action")
allowedWindow = true
_ = windows.update(begin,pending:true,live:true)
expect(windows.update(commit,pending:false,live:true) == "Minimised" && minimized == [13],"Exactly the initially focused window minimises")
_ = windows.update(commit,pending:false,live:true)
expect(minimized == [13],"Already committed target cannot be reused")

// Check the same route used by Controller for every frame and panel transition.
func setupStep(camera:AVAuthorizationStatus = .authorized, asking:Bool = false, access:Bool = true,
               ready:Bool = true, paused:Bool = false, locked:Bool = false, problem:String? = nil,
               calibrating:Bool = false, calibrated:Bool = true) -> DesktopSetup {
    .next(camera:camera,asking:asking,accessibility:access,ready:ready,paused:paused,locked:locked,
          problem:problem,calibrating:calibrating,calibrated:calibrated)
}
let missingAX = setupStep(access:false)
expect(missingAX == .accessibility && missingAX.button == "Allow mouse control",
       "A camera alone is insufficient for mouse control")
expect(missingAX.detail.contains("Fingermouse") && missingAX.detail.contains("HandScroll"),"Prompt identifies the exact Accessibility entry")
expect(setupStep(camera:.notDetermined,access:false,ready:false) == .requestCamera,"First launch starts at Camera")
expect(setupStep(camera:.denied,access:false,ready:false) == .cameraSettings,"Denied Camera directs users to Settings")
expect(setupStep(camera:.restricted) == .restricted,"Camera restrictions are explained")
expect(setupStep(asking:true).button == nil,"One camera prompt at a time")
expect(setupStep(ready:false) == .warmingUp,"Requires a real camera frame")
expect(setupStep(locked:true) == .unlock && setupStep(locked:true).surface(settings:false) == .hud,
       "A lock stays locked and either gesture or HUD can unlock")
expect(setupStep(paused:true) == .resume && setupStep(access:false,paused:true) == .resume,"Explicit pause wins")
expect(setupStep(problem:"Camera unavailable").detail == "Camera unavailable","Show the real failure")
expect(setupStep(calibrating:true).surface(settings:true) == .guide,"Calibration over Settings is exclusive")
expect(setupStep(calibrated:false) == .calibrate && setupStep(calibrated:false).accepts(.calibrate),
       "Only an uncalibrated hand sees the calibration prompt")
expect(setupStep().surface(settings:false) == .hud && setupStep().button == nil,"No start button or setup after launch")
expect(setupStep().surface(settings:true) == .settings && !setupStep().allowsInput(settings:true,sleeping:false),
       "A refresh never defeats deliberate Settings or Practice")
expect(!missingAX.accepts(.calibrate) && !setupStep().accepts(.accessibility),
       "Permission changes invalidate stale prompt actions")
let regrant19 = [setupStep(ready:false),setupStep(),missingAX,missingAX,setupStep(),setupStep(paused:true),
                 setupStep(ready:false),setupStep(),setupStep(calibrating:true),setupStep()]
expect(regrant19.map { $0.allowsInput(settings:false,sleeping:false) } ==
       [false,true,false,false,true,false,false,true,false,true],"Automatic startup, revoke, regrant, resume and finish calibration")
var combinations19 = 0
var allowed19 = 0
for authorization in [AVAuthorizationStatus.notDetermined,.denied,.restricted,.authorized] {
    for bits in 0..<1024 {
        let step = setupStep(camera:authorization,asking:bits&1 != 0,access:bits&2 != 0,ready:bits&4 != 0,
                             paused:bits&8 != 0,locked:bits&16 != 0,problem:bits&32 != 0 ? "Busy" : nil,
                             calibrating:bits&64 != 0,calibrated:bits&128 != 0)
        let settings = bits&256 != 0, sleeping = bits&512 != 0
        let enabled = step.allowsInput(settings:settings,sleeping:sleeping)
        combinations19 += 1
        if enabled { allowed19 += 1 }
        precondition(enabled == (authorization == .authorized && bits == 134))
        if enabled { precondition(step.surface(settings:settings) == .hud && step.button == nil) }
        precondition(step.button?.isEmpty != true && !step.detail.isEmpty)
    }
}
expect(combinations19 == 4096 && allowed19 == 1,"Only fully ready can drive macOS across 4,096 states")
let tapMiddle = series(middle(0.8,0.405),4)
let aimedSecondary = pointOn + tapMiddle + openAgain
expect(events(united(aimedSecondary)) == [.move(mid),.rightClick(mid)],"Middle tap is one right-click at the original aim")
expect(events(united(tapMiddle+openAgain)).isEmpty,"Arriving with thumb and middle joined cannot right-click")
expect(events(united(pointOn+tapMiddle+noHand)) == [.move(mid)],"Losing the hand cancels a secondary click")
expect(events(united(pointOn+series(middle(0.8,0.405),15)+openAgain)) == [.move(mid)],"Lingering never right-clicks")
expect(events(united(pointOn+wheelPath+openAgain)) == [.move(mid)],"A scroll cannot also right-click")
expect(events(united(pointOn+tapMiddle+series(intruder,3))) == [.move(mid)],"Other hand cannot release a secondary click")
var noSecondary = Options(); noSecondary.rightClickEnabled = false
expect(events(united(aimedSecondary,Tracking(),noSecondary)) == [.move(mid)],"Secondary click can be disabled")
var secondaryEvents = [CGEvent]()
let secondaryDriver = MouseDriver { secondaryEvents.append($0) }
expect(secondaryDriver.apply(.rightClick(mid),bounds:display,time:0) &&
       secondaryEvents.map(\.type) == [.rightMouseDown,.rightMouseUp] &&
       secondaryEvents.allSatisfy { $0.getIntegerValueField(.mouseEventButtonNumber) == 1 && $0.location == CGPoint(x:800,y:500) },
       "Real native right-click events captured in memory")
let rotatedSign = raisedJoints.mapValues { p -> Point in
    let x = p.x - 0.8, y = p.y - 0.29
    return Point(0.8 + 0.53*x - 0.848*y,0.29 + 0.848*x + 0.53*y)
}
expect(Hand.read(rotatedSign)?.middleRaised == true,"A 58-degree wrist tilt is valid")
let brokenSign = united(series(raisedRight,5)+[[]]+series(raisedRight,4))
expect(brokenSign.firstIndex { $0.gesture?.action == .minimize } == 7 && actions(brokenSign) == [.minimize],
       "Brief loss pauses progress, and reacquiring alone cannot finish the hold")
expect(actions(united(series(raisedRight,5)+[[],[],[]])).isEmpty,"A missing pose cannot finish minimising")
let shortSweep = (0...7).map { [pose(0.52+Double($0)*0.028,0.5+Double($0)*0.009)] }
var patchySweep = shortSweep; patchySweep[4] = []
expect(actions(united(series(pose(0.52),20)+shortSweep)) == [.space(-1)],"A paused palm can start a short sweep")
expect(actions(united(patchySweep)) == [.space(-1)],"One missed frame does not eat a swipe")
expect(actions(united(shortSweep+Array(shortSweep.reversed()))) == [.space(-1)],"Return sweep is suppressed")
expect(actions(united(series(pose(0.52),6)+series(pose(0.72),7))).isEmpty,"A tracking jump is not a swipe")

// The real landmark decoder must see all three extended fingers and contact.
var circleJoints = raisedJoints
circleJoints[.ring] = Point(0.856,0.628)
circleJoints[.little] = Point(0.914,0.589)
circleJoints[.thumb] = Point(0.720,0.51)
circleJoints[.index] = Point(0.723,0.513)
let circleHand = tagged(Hand.read(circleJoints)!,.right)
let circleLeft = tagged(Hand.read(circleJoints.mapValues { Point(1.6-$0.x,$0.y) })!,.left)
expect(circleHand.raisedPinch(Calibration()) && circleLeft.raisedPinch(Calibration()) &&
       !circleHand.middleRaised && !circleHand.open,"Raised pinch is distinct on both hands")
for key in [Joint.middle,.ring,.little,.index,.thumb] {
    var partial = circleJoints
    partial[key] = nil
    expect(Hand.read(partial)?.raisedPinch(Calibration()) != true,"Missing \(key) cannot generate a shortcut")
}
var circle = pressed; circle.threeRaised = true
let shortcutHold = series(circle,30)
expect(events(united(pointOn+shortcutHold)) == [.move(mid),.rightClick(mid)],"Three fingers after aiming fire exactly one right-click")
expect(events(united(pointOn+squeeze+shortcutHold+openAgain)) == [.move(mid),.rightClick(mid)],"Fingers raised during a pinch consume the ordinary tap")
expect(events(united(shortcutHold+openAgain)).isEmpty,"Entering with a raised pinch is inert")
expect(events(united(pointOn+series(circle,1)+openAgain)) == [.move(mid)],"One uncertain frame cannot trigger a shortcut")
expect(events(united(pointOn+series(circle,2)+[[]]+shortcutHold)) == [.move(mid)],"Hand loss disarms a pending click")
var wrongCircle = circle; wrongCircle.side = .left
expect(events(united(pointOn+series(wrongCircle,12))) == [.move(mid)],"Other hand cannot borrow the active target")
let leftAim = series(finger(0.8,0.405,0.92,.left),8)
expect(events(united(leftAim+series(wrongCircle,9),Tracking(side:.left))) == [.move(mid),.rightClick(mid)],"Left hand alone can right-click")
let leftAndRight = (leftAim+series(wrongCircle,9)).map { $0+[aimed] }
expect(events(united(leftAndRight,Tracking(side:.left))) == [.move(mid),.rightClick(mid)],"Left hand still works with right hand in view")
let lastDrag = dragPoints.last!
var endCircle = finger(1.087,0.538,0.12); endCircle.threeRaised = true
let menuHold = series(endCircle,20)
let highlighted = holdOn + dragPath
let releasedText = series(finger(1.087,0.538),2)
let copySequence = united(highlighted + menuHold)
expect(events(copySequence) == dragActions+[.rightClick(lastDrag)],"Highlight then raise fingers sends left-up before one context click")
expect(actions(copySequence).isEmpty,"No swipe, scroll, minimise or zoom while opening the menu")
expect(events(united(highlighted+releasedText+menuHold)) == dragActions+[.rightClick(lastDrag)],"Right-click also works just after a drop")
expect(events(united(highlighted+releasedText+noHand+menuHold)) == dragActions,"Losing the hand clears selection context")
expect(events(united(highlighted+releasedText+shortcutHold)) == dragActions,"A distant pinch cannot open a stale menu")
expect(events(united(pointOn+shortcutHold.map { $0+[staticPinch] },dual)) == [.move(mid)],"Two-hand zoom takes priority over a raised pinch")
expect(events(united(singleTap+squeeze+openAgain)) == [.move(mid),.click(mid),.secondClick(mid)],"Two ordinary taps work without reacquiring aim")
expect(events(united(singleTap+[[]]+squeeze+openAgain)) == shortActions,"Losing the hand disarms repeat tap")
var doubleEvents = [CGEvent]()
let dDriver = MouseDriver { doubleEvents.append($0) }
let nearlyClosed = series(finger(0.804,0.4,0.42),3)
expect(events(united(singleTap+nearlyClosed+squeeze+openAgain)).last == .secondClick(mid),
       "The interval between two contacts need not contain a new L")
let dragGlitch = events(united(holdOn+[[circle]]+squeeze+dragPath+releasedText))
expect(dragGlitch.count == dragActions.count && dragGlitch.last == .up(dragGlitch[dragGlitch.count-2].position)
       && dragGlitch.last!.position.distance(lastDrag) < 1e-8,
       "A one-frame shortcut misclassification cannot drop a drag")
let quickRepeat = united(singleTap+squeeze+openAgain)
for (n,frame) in quickRepeat.enumerated() {
    for event in frame.cursor.events { _ = dDriver.apply(event,bounds:display,time:Double(n)*0.04) }
}
expect(!dDriver.isDown && quickRepeat.last?.caption == "Double-click" &&
       doubleEvents.map(\.type) == [.mouseMoved,.leftMouseDown,.leftMouseUp,.leftMouseDown,.leftMouseUp] &&
       doubleEvents.map { $0.getIntegerValueField(.mouseEventClickState) } == [0,1,1,2,2] &&
       doubleEvents.allSatisfy { $0.location == CGPoint(x:800,y:500) },
       "Double-pinch is a native double-click in two pairs at one pixel")
let afterDouble = united(singleTap+squeeze+openAgain+shortcutHold)
expect(events(afterDouble) == [.move(mid),.click(mid),.secondClick(mid),.rightClick(mid)],
       "A double-selected word can be right-clicked without re-aiming")
expect(events(united(singleTap+series(finger(0.813,0.408,0.11),4)+openAgain)).last == .secondClick(mid),
       "A little motion during the second pinch stays on the first pixel")
expect(events(united(singleTap+series(finger(0.85,0.46,0.11),4)+openAgain)) == shortActions,
       "Moving away cancels a repeat pinch")
expect(events(united(singleTap+series(finger(0.8,0.405,0.12,.left),5)+openAgain)) == shortActions,
       "The other hand cannot finish a double-click")
expect(events(united(singleTap+shortcutHold)) == [.move(mid),.click(mid),.rightClick(mid)],
       "Three raised fingers always right-click even after a click")
expect(events(united(holdOn+shortcutHold)) == [.move(mid),.down(mid),.up(mid),.rightClick(mid)],
       "Three fingers release a stationary hold before the context menu")
expect(events(united(pointOn+shortcutHold,Tracking(),noSecondary)) == [.move(mid),.rightClick(mid)],
       "Disabling middle taps leaves the three-finger menu available")
var copied = [CGEvent]()
let textDriver = MouseDriver { copied.append($0) }
for event in events(copySequence) { _ = textDriver.apply(event,bounds:display,time:1) }
expect(copied.suffix(3).map(\.type) == [.leftMouseUp,.rightMouseDown,.rightMouseUp] &&
       copied.filter({ $0.type == .leftMouseDown }).count == 1 && !textDriver.isDown,
       "Opening Copy sends no extra left press")
for dir in [-1,1] {
    let keys = Output.keyPair(.space(dir))!
    expect(keys.0.type == .keyDown && keys.0.flags.contains(.maskControl) &&
           keys.1.type == .keyUp && !keys.1.flags.contains(.maskControl) &&
           keys.0.getIntegerValueField(.keyboardEventKeycode) == keys.1.getIntegerValueField(.keyboardEventKeycode),
           "Space \(dir) releases Control without mouse input")
}
for notified in [false,true] {
    var crossing = SpaceTransition(), controls = Interaction()
    var changes = 0, afterSwitch = [MouseAction]()
    for (index,hands) in (shortSweep+series(aimed,24)+squeeze+openAgain).enumerated() {
        let t = Double(index)*0.04
        if notified && index == 12 { crossing.arrived(at:t); controls.cancel() }
        if !crossing.canControl(frameTime:t) { continue }
        let frame = controls.step(hands,time:t,aspect:1.6)
        if case .space = frame.gesture?.action {
            changes += 1
            controls.cancel(); crossing.sent(at:t)
            expect(!crossing.canControl(frameTime:t+0.012),"Ignore queued pre-transition input")
        }
        if changes > 0 { afterSwitch += frame.cursor.events }
    }
    expect(changes == 1 && afterSwitch == [.move(mid),.click(mid)],
           "Aim and click after swipe with no mouse move, notification \(notified)")
}
var switchCancel = Interaction()
for (k,hands) in (pointOn+series(circle,2)).enumerated() {
    _ = switchCancel.step(hands,time:Double(k)*0.04,aspect:1.6)
}
switchCancel.cancel()
expect((0..<20).flatMap { switchCancel.step([circle],time:0.4+Double($0)*0.04,aspect:1.6).cursor.events }.isEmpty,
       "A click cannot cross desktops")
// Real cameras sample both the closing and opening, with variable cadence.
// Exercise a word selection followed by the Copy menu on either control hand.
for hz in [15,24,30,60] {
    for side in [Side.left,.right] {
        var model = Interaction()
        var stream = [MouseAction]()
        let selection = Tracking(side:side)
        for i in 0..<(hz*2) {
            let t = (Double(i)+0.10*sin(Double(i)*1.8))/Double(hz)
            let gap:Double
            switch t {
            case 0.33..<0.48,0.64..<0.79,1.01...: gap = 0.11
            case 0.29..<0.33,0.48..<0.52,0.60..<0.64,0.79..<0.83,0.97..<1.01: gap = 0.43
            default: gap = 0.92
            }
            var hand = finger(0.80+0.003*sin(9*t),0.405+0.003*cos(7*t),gap,side)
            hand.threeRaised = t >= 1.01
            let frame = model.step([hand],time:t,aspect:1.6,tracking:selection)
            stream += frame.cursor.events.filter { if case .move = $0 { return false }; return true }
        }
        let p = stream.first?.position ?? mid
        expect(stream == [.click(p),.secondClick(p),.rightClick(p)],"Select word and open Copy with \(side) at \(hz) fps")
    }
}

// Decode both poses from actual joint sets, including a mirrored hand and
// rotation, before checking event dispatch. No camera or keyboard is used.
var surfJoints = raisedJoints
surfJoints[.thumbIP] = Point(0.687,0.395)
surfJoints[.thumb] = Point(0.631,0.402)
surfJoints[.middle] = Point(0.793,0.469)
surfJoints[.littlePIP] = Point(0.932,0.507)
surfJoints[.little] = Point(0.982,0.573)
var peaceJoints = raisedJoints
peaceJoints[.index] = Point(0.675,0.615)
peaceJoints[.indexPIP] = Point(0.708,0.541)
for mirror in [1.0,-1.0] {
    for angle in [0.0,-0.75,1.22] {
        func transform(_ p:Point) -> Point {
            let x = (p.x-0.8)*mirror, y = p.y-0.29
            return Point(0.8 + x*cos(angle) - y*sin(angle), 0.4 + x*sin(angle) + y*cos(angle))
        }
        let surfer = Hand.read(surfJoints.mapValues(transform))!
        let vHand = Hand.read(peaceJoints.mapValues(transform))!
        expect(surfer.surfer && !surfer.victory && !surfer.pinched() && !surfer.middleRaised &&
               !surfer.canAim(Calibration()) && !surfer.middlePinch(Calibration()),
               "Surfer sign works with either face at \(angle), mirror \(mirror)")
        expect(vHand.victory && !vHand.surfer && !vHand.open && !vHand.middleRaised,
               "V geometry tolerates rotation and reflection \(angle), \(mirror)")
        expect(actions(united(series(surfer,45))) == [.voice] && actions(united(series(vHand,45))).isEmpty,
               "Only the surfer sign invokes Skydive \(angle), \(mirror)")
    }
}
var tuckedSurf = surfJoints
tuckedSurf[.thumb] = Point(0.79,0.44)
expect(Hand.read(tuckedSurf)?.surfer == false,"Little finger alone cannot start Skydive")
var hiddenSurf = surfJoints
hiddenSurf[.ring] = nil
expect(Hand.read(hiddenSurf)?.surfer == false,"No guessing when folded-finger evidence is absent")
hiddenSurf[.ringDIP] = Point(0.848,0.495)
expect(Hand.read(hiddenSurf)?.surfer == true,"A folded joint can confirm one occluded fingertip")
for key in [Joint.index, .middle, .ring] {
    var extended = surfJoints
    extended[key] = Point(extended[key]!.x,0.675)
    expect(Hand.read(extended)?.surfer == false,"Extra \(key) rejects the surfer sign")
}
expect(actions(united(series(shakaPose,8)+[[]]+series(shakaPose,7))) == [.voice],
       "One missed recognition pauses the surfer hold")
expect(actions(united(shaka+rest+shaka)) == [.voice,.voice],"Releasing re-arms Skydive once")
expect(actions(united(series(tagged(shakaPose,.right),22),Tracking(side:.left))).isEmpty,
       "Other hand cannot dictate")
expect(actions(united(pointOn+victory)).isEmpty && united(pointOn+victory).last?.cursor.phase == .scrolling,
       "A stationary V engages scrolling immediately and stays silent")
let noMiddleScroll = (0..<12).map { [middle(0.8,0.405+Double($0)*0.016)] }
expect(actions(united(pointOn+noMiddleScroll+openAgain)).isEmpty &&
       events(united(pointOn+noMiddleScroll+openAgain)) == [.move(mid)],
       "Old middle pinch motion never scrolls or right-clicks")
expect(actions(united(pointOn+noMiddleScroll,Tracking(),Options(horizontalZoom:true))).isEmpty,
       "Optional horizontal zoom cannot re-enable vertical pinch scrolling")
let midZoom = (0..<13).map { [middle(0.8+Double($0)*0.026,0.405)] }
expect(actions(united(pointOn+midZoom,Tracking(),Options(horizontalZoom:true))).contains(.zoom(1)),
       "Optional sideways middle-pinch zoom is retained")
func travel(_ frames:[InteractionFrame]) -> Int {
    actions(frames).reduce(0) { total,a in if case .scroll(let n) = a { return total+Int(n) }; return total }
}
let flickV = (0...5).map { [peaceHand(0.8,0.405+Double($0)*0.05,side:.right)] }
let tailFrames = Array(repeating:[Hand](),count:60)
let idleV = series(flickV.last![0],58)
let glideRun = united(pointOn+flickV+tailFrames)
let trailing = Array(glideRun.dropFirst(pointOn.count+flickV.count))
expect(travel(trailing) < -1000 && travel(Array(trailing.suffix(10))) == 0,
       "Upward flick coasts toward the bottom and comes to rest")
expect(trailing.filter { $0.gesture?.action != nil }.allSatisfy { $0.cursor.position == mid },
       "Momentum retains the original window")
expect(travel(Array(trailing.prefix(6))) < travel(Array(trailing.dropFirst(6).prefix(6))),
       "Inertia loses velocity each interval")
expect(travel(united(flickV+idleV)) < travel(united(flickV))-1000,
       "A fast flick can finish with fingers still extended")
expect(travel(united(Array(flickV.reversed())+tailFrames)) == -travel(united(flickV+tailFrames)),
       "Flicks work in both directions")
expect(travel(united(flickV+tailFrames,Tracking(),Options(invertScroll:true))) == -travel(united(flickV+tailFrames)),
       "Reverse scroll also reverses glide")
for brake in [aimed,openPalm,shakaPose] {
    let stopped = united(flickV+[[],[]]+series(brake,16))
    expect(travel(Array(stopped.suffix(16))) == 0,"New gestures stop momentum immediately")
}
expect(travel(Array(united(flickV+[[],[]]+idleV).suffix(58))) == 0,"A new V catches a moving page")
expect(travel(Array(united(flickV+series(peaceHand(0.8,0.63,side:.right),15)).suffix(10))) == 0,
       "Quick reversal cancels the flick without a delayed glide")
let tinySteps = (0..<70).map { [peaceHand(0.7,0.4+Double($0)*0.00045)] }
let fineMotion = united(tinySteps+tailFrames)
expect((-45 ... -20).contains(travel(fineMotion)) && travel(Array(fineMotion.suffix(60))) == 0,
       "Subpixel steps accumulate without coasting")
expect(scrollReplay((0..<20).map { [peaceHand(0.4+Double($0)*0.03,0.5)] }).isEmpty,
       "Lateral V cannot trigger swipe or zoom")
expect(scrollReplay([[peaceHand(0.7,0.3)],[peaceHand(0.7,0.32)],[peaceHand(0.7,0.7)]]+tailFrames).count == 1,
       "An isolated tracking jump cannot launch momentum")
var interruptedGlide = Interaction()
for (i,hands) in flickV.enumerated() { _ = interruptedGlide.step(hands,time:Double(i)/25,aspect:1.6,current:mid) }
interruptedGlide.cancel()
expect(interruptedGlide.step([],time:0.24,aspect:1.6,current:mid).gesture?.action == nil && !interruptedGlide.busy,
       "Cancelling input also ends pending inertia")
var totals = [Int]()
for hz in [15,24,30,60] {
    let flick = (0...Int(Double(hz)*0.2)).map { [peaceHand(0.7,0.31+1.18*Double($0)/Double(hz))] }
    let stream = scrollReplay(flick+Array(repeating:[],count:hz*2),dt:1/Double(hz))
    let total = stream.reduce(0) { s,a in if case .scroll(let n) = a { return s + Int(n) }; return s }
    totals.append(total)
    expect(total < -1500 && total > -3400 && stream.allSatisfy { if case .scroll(let n) = $0 { return n < 0 }; return false },
           "Bounded glide at \(hz) fps travels \(-total) px")
}
expect(totals.max()! - totals.min()! < 250,"Flick distance is stable across camera frame rates")

// A small, unambiguous control acquires from outside. Ordinary links retain
// their bounded interior guidance. The blue ring reflects the real hit test.
let stopRect = CGRect(x:820,y:492,width:16,height:16)
var magnet23 = TargetMotion(), nearStop = AssistedAim(point:mid)
let slowMiss = atButton(795)
expect(TargetMotion.nearest(CGPoint(x:795,y:500),[stopRect]) == stopRect &&
       TargetMotion.nearest(CGPoint(x:794,y:500),[stopRect]) == nil,"25 point magnetic field for small buttons")
expect(TargetMotion.nearest(CGPoint(x:795,y:500),[CGRect(x:820,y:490,width:120,height:20)]) == nil,
       "No expanded hit area for large controls")
for i in 0...9 { nearStop = magnet23.step(slowMiss,rect:stopRect,bounds:display,at:Double(i)*0.032) }
expect(nearStop.inside && nearStop.point.distance(atButton(828)) < 0.0001,"A slow near miss settles on the centre of Stop")
expect(magnet23.step(slowMiss,rect:nil,bounds:display,at:0.32).point == slowMiss,"Disappearing control releases the cursor")
var fastMiss = TargetMotion()
for i in 0...6 {
    let raw = atButton(760+Double(i)*20)
    let out = fastMiss.step(raw,rect:stopRect,bounds:display,at:Double(i)/60)
    expect(!out.inside && out.point == raw,"Fast fly-by stays free")
}
var pinLock = Pointer(), lockedClick = [MouseAction]()
let closing23 = [finger(0.810,0.405,0.78),finger(0.819,0.405,0.58),finger(0.821,0.405,0.43)]
let click23 = pointOn + closing23.map { [$0] } + series(finger(0.82,0.405,0.10),4) + openAgain
for (i,frame) in click23.enumerated() {
    let f = pinLock.step(frame,time:Double(i)*0.04,aspect:1.6,side:.right,
                         assist:{ p in i<8 ? AssistedAim(point:nudged,inside:true) : AssistedAim(point:p) })
    if (8...10).contains(i) { expect(f.position == nudged && f.onTarget,"Blue aim stays held while closing") }
    lockedClick += f.events
}
expect(lockedClick == [.move(nudged),.click(nudged)],"Wrist drift during a pinch cannot displace a held target")
var lockEscape = Pointer()
for i in 0...10 {
    let h = i < 8 ? aimed : (i == 8 ? closing23[0] : finger(0.842,0.405,0.94))
    let frame = lockEscape.step([h],time:Double(i)*0.04,aspect:1.6,side:.right,
                                assist:{ p in i<8 ? AssistedAim(point:nudged,inside:true) : AssistedAim(point:p) })
    if i == 10 { expect(!frame.onTarget && frame.position != nudged,"Reopening a partial pinch restores free aim") }
}
expect(SkydiveVoice.choose(enabled:["Stop Skydive and Hide Composer","Stop Voice","Stop Skydive"],visible:true) == .stop,
       "An active voice session uses the exact Stop Voice action")
expect(SkydiveVoice.choose(enabled:["Stop Skydive","Stop Skydive and Hide Composer"],visible:true) == .show,
       "Session termination commands are never matched")
expect(SkydiveVoice.choose(enabled:["Stop Voice"],visible:false) == .show &&
       SkydiveVoice.choose(enabled:["Start Voice"],visible:true) == .start,"A hidden composer reopens and explicit voice start wins when available")
expect(legacySettings.screenshotsEnabled,"Existing saved options retain gestures and can use screenshots")
var noShots = legacySettings
noShots.screenshotsEnabled = false
let persistedShots = try JSONDecoder().decode(Options.self,from:JSONEncoder().encode(noShots))
expect(!persistedShots.screenshotsEnabled,"Screenshot opt-out survives restart")

let shotSize = CGSize(width:1440,height:900)
// Keep the palms apart while all four fingertips converge. Mimic the wrong
// handedness and changing observation order common at a two-hand contact.
func pinches25(_ x:Double = 0,_ y:Double = 0,_ shift:Point = Point(0,0),
               left:Double = 0.17,right:Double = 0.17) -> [Hand] {
    let centre = Point(0.8,0.46)+shift
    let l = centre+Point(-x,y), r = centre+Point(x,-y)
    var a = finger(l.x-0.135,l.y-0.075,left,.right)
    var b = finger(r.x+0.135,r.y-0.075,right,.left)
    a.grip = l; b.grip = r
    return [a,b]
}
func shoot(_ frames:[[Hand]],hz:Double = 30,available:Bool = true,profiles:Profiles = Profiles()) -> [ShotAction] {
    var selector = ScreenSelection()
    return frames.enumerated().map { i,hands in
        selector.step(i.isMultiple(of:2) ? hands : Array(hands.reversed()),at:Double(i)/hz,aspect:1.6,
                      size:shotSize,profiles:profiles,available:available)
    }
}
func captures(_ shots:[ShotAction]) -> [CGRect] {
    shots.compactMap { if case .capture(let r) = $0 { return r }; return nil }
}
func preview25(_ shots:[ShotAction]) -> ShotPreview? {
    if case .preview(let p) = shots.last { return p }
    return nil
}
func draw25(x:Double,y:Double,count:Int = 14) -> [[Hand]] {
    (0...count).map { pinches25(x*Double($0)/Double(count),y*Double($0)/Double(count)) }
        + Array(repeating:pinches25(x,y),count:6)
}
let oldArms = Array(repeating:[finger(0.60,0.42,0.94,.left),finger(1.00,0.42,0.86,.right)],count:22)
let together25 = Array(repeating:pinches25(),count:7)
let pull25 = draw25(x:0.165,y:0.024)
let released25 = Array(repeating:pinches25(0.165,0,left:0.92,right:0.92),count:8)
let releaseLeft25 = Array(repeating:pinches25(0.165,0,left:0.9),count:7)
let shot25 = pull25+released25
expect(shoot(oldArms).allSatisfy({ $0 == .idle }),"Two L poses no longer initiate a screenshot")
expect(shoot(pointOn+singleTap+holdOn).allSatisfy({ $0 == .idle }),"Single-hand clicks bypass the selector")
expect(shoot(both).allSatisfy({ $0 == .idle }),"Normal separated pinch zoom never opens a screenshot")
expect(shoot(shot25,available:false).allSatisfy({ $0 == .idle }),"Locks, drags and sliders cannot arm a screenshot")
expect(preview25(shoot([pinches25()]))?.stage == .joined,"First clear contact starts immediately, without an L pose")
expect(preview25(shoot(together25))?.rect == CGRect(x:720,y:450,width:0,height:0),
       "Four fingertips together put one point at the screen centre")
expect(preview25(shoot([pinches25(0.03,0,Point(0.15,-0.15))]))?.stage == .joined,
       "Contact tolerates a small gap and an off-centre starting hand")
expect(shoot([pinches25(0,0,Point(0.55,0))]) == [.idle],"Peripheral pinches cannot arm")
expect(shoot([pinches25(0,0,left:0.9)]) == [.idle],"Both thumb/index pinches are required")
expect(shoot([[pressed,pressed]]) == [.idle],"A duplicate observation of one hand cannot arm")
expect(shoot([pinches25(0.065)]) == [.joining],"Near but separate fingertips wait for actual contact")
expect(captures(shoot(together25+released25)).isEmpty,"No capture if the hands never pull apart")
expect(captures(shoot(pull25)).isEmpty,"Holding a valid frame never takes a picture")
for shift in [Point(-0.20,0.11),Point(0.20,-0.11)] {
    let contact = pinches25(0,0,shift)
    let start = preview25(shoot([contact]))!.rect
    expect((start.midX-720)*shift.x > 20 && (450-start.midY)*shift.y > 9,
           "The start follows the joined fingertips across both axes")
    let frames = (0...12).map { pinches25(0.085*Double($0)/12,0.034*Double($0)/12,shift) }
    let held = frames + Array(repeating:pinches25(0.085,0.034,shift),count:8)
    let frame = preview25(shoot(held))!.rect
    expect(abs(frame.midX-start.midX)<=1 && abs(frame.midY-start.midY)<=1,
           "Pulling equally keeps the measured contact point")
    let ended = held + Array(repeating:pinches25(0.085,0,shift,left:0.95,right:0.95),count:6)
    expect(captures(shoot(ended)) == [frame],"Release captures exactly the off-centre preview")
    let closer = preview25(shoot([pinches25(0.030,0,shift*0.9),contact]))
    expect(closer?.rect == start,"Closest observed touch refines the origin before pulling")
}
expect(preview25(shoot([pinches25(0,0,Point(0.02,-0.014))]))?.rect.origin == CGPoint(x:720,y:450),
       "Small contact tremor near centre stays centred")
let wide25 = captures(shoot(shot25))
expect(wide25.count == 1 && wide25[0].width > 4*wide25[0].height && wide25[0].height >= 28 &&
       wide25[0].width > 400 && abs(wide25[0].midX-720) <= 1 && abs(wide25[0].midY-450) <= 1,
       "A shallow diagonal yields a wide rectangle immediately")
let shake25 = (0..<32).map { pinches25(0.165, 0.024+($0.isMultiple(of:2) ? 0.005 : -0.005)) }
let afterShake25 = captures(shoot(pull25+shake25+released25))
expect(afterShake25.count == 1 && afterShake25[0].width > 3*afterShake25[0].height &&
       abs(afterShake25[0].width-wide25[0].width) <= 5,
       "Vertical tremor never affects the width")
let level25 = draw25(x:0.165,y:0)
let rise25 = draw25(x:0,y:0.14)
expect(preview25(shoot(level25))?.stage == .framing && preview25(shoot(level25))?.rect.height == 0 &&
       captures(shoot(level25+released25)).isEmpty,"A purely sideways pull guides, never invents a square")
expect(preview25(shoot(rise25))?.stage == .framing && captures(shoot(rise25+released25)).isEmpty,
       "A purely vertical pull guides without saving a blank rectangle")
let tall25 = captures(shoot(rise25+Array(repeating:pinches25(0.017,0.14),count:10)+released25))
expect(tall25.count == 1 && tall25[0].height > 4*tall25[0].width,"A vertical start allows a narrow portrait crop")
let resized25 = level25+Array(repeating:pinches25(0.165,0.045),count:15)
let shallow25 = preview25(shoot(resized25))!.rect
expect(shallow25.height > wide25[0].height*1.7 && shallow25.width == wide25[0].width &&
       captures(shoot(resized25+released25)) == [shallow25],"Height changes independently after a sideways start")
let narrower25 = resized25+Array(repeating:pinches25(0.063,0.045),count:15)
let narrowRect25 = preview25(shoot(narrower25))!.rect
expect(narrowRect25.width < shallow25.width/2 && narrowRect25.height == shallow25.height,
       "Width changes independently during the same pinch")
let flipped25 = narrower25+Array(repeating:pinches25(0.063,-0.045),count:15)
expect(preview25(shoot(flipped25))?.leftHigh == false &&
       captures(shoot(flipped25+released25)).count == 1,"Crossing a level line keeps both corners live")
let move25 = Array(repeating:pinches25(0.165,0.024,Point(0.095,0.085)),count:10)
let moved25 = captures(shoot(pull25+move25+released25))
expect(moved25.count == 1 && abs(moved25[0].width-wide25[0].width) <= 5 && moved25[0].midX > 820 &&
       moved25[0].midY < 365,"Both pinches together move the selection without resizing it")
let diagonal25 = draw25(x:0.19,y:0.106)
let diagonalRect25 = captures(shoot(diagonal25+released25))
expect(diagonalRect25.count == 1 && diagonalRect25[0].width != diagonalRect25[0].height &&
       diagonalRect25[0].height > 300,"Diagonal pull preserves a free rectangle")
expect(captures(shoot(draw25(x:0.19,y:-0.106)+released25)) == diagonalRect25,
       "Either diagonal gives the same region")
expect(captures(shoot(pull25+releaseLeft25)).isEmpty &&
       preview25(shoot(pull25+releaseLeft25))?.stage == .releaseOther,"First release freezes and prompts for the second")
let other25 = Array(repeating:[pinches25(0.105,0.055,right:0.95)[1]],count:6)
expect(captures(shoot(pull25+releaseLeft25+other25)) == wide25,
       "A released hand can leave the camera before the other opens")
expect(captures(shoot(pull25+[[]]+released25)) == wide25,"A brief tracking gap followed by two confirmed openings still saves")
expect(captures(shoot(pull25+noHand+Array(repeating:[],count:8)+released25)).isEmpty,
       "Sustained loss before opening cancels instead of capturing")
expect(captures(shoot(pull25+releaseLeft25+noHand)).isEmpty,"One opening and a lost hand never commit")
expect(captures(shoot(pull25+[released25[0]]+Array(repeating:pinches25(0.165),count:6))).isEmpty,
       "One noisy opening cannot capture")
expect(captures(shoot(pull25+[released25[0]]+noHand)).isEmpty,"A missing observation is not a release")
expect(captures(shoot(shot25+shot25)).count == 2,"Touch again to rearm without lowering both hands")
expect(captures(shoot(shot25+Array(repeating:pinches25(0.165),count:15)+released25)).count == 1,
       "Repeated openings without renewed contact cannot duplicate a shot")
expect(captures(shoot(together25+[[],[],[]]+shot25)) == wide25,"Short fingertip occlusion at contact retains the origin")
expect(captures(shoot(pull25+Array(pull25.reversed())+released25)).isEmpty,"Close the selection to cancel before releasing")
for hz in [15,24,30,60] {
    let route = draw25(x:0.16,y:-0.021,count:hz/2)
    let delay = Array(repeating:pinches25(0.16,0,left:0.9),count:hz/4)
    let rects = captures(shoot(route+delay+released25,hz:Double(hz)))
    expect(rects.count == 1 && rects[0].width > 4*rects[0].height &&
           rects[0].minY >= 0 && rects[0].maxY <= 900,"Staggered release at \(hz) fps")
}
var pending25 = Interaction()
for (i,h) in (pointOn+[[pressed]]).enumerated() {
    _ = pending25.step(h,time:Double(i)/30,aspect:1.6)
}
expect(!pending25.canUseHUD && pending25.canStartShot,"The second pinch can take over a pending tap before mouse-down")
for i in 9...24 { _ = pending25.step([pressed],time:Double(i)/30,aspect:1.6) }
expect(!pending25.canStartShot,"An established drag keeps ownership over a screenshot")
var reserve25 = ScreenSelection()
expect(reserve25.step(pinches25(0.16),at:0,aspect:1.6,size:shotSize,profiles:Profiles(),allowZoom:false) == .joining &&
       reserve25.step(pinches25(),at:0.06,aspect:1.6,size:shotSize,profiles:Profiles(),allowZoom:false) != .idle &&
       reserve25.active,"Single-hand tracking reserves two converging pinches for capture")
let overlap25 = together25+Array(repeating:[pinches25()[0]],count:12)+shot25
expect(captures(shoot(overlap25)).count == 1,"Overlapping fingertips may temporarily hide one hand before the pull")
let sampleRect23 = CGRect(x:61,y:47,width:103,height:87)
let cfg23 = try RegionCapture.configuration(sampleRect23,size:shotSize,scale:2)
expect(cfg23.sourceRect == sampleRect23 && cfg23.width == 206 && cfg23.height == 174 &&
       !cfg23.capturesAudio && !cfg23.showsCursor,"Retina crop is exact, silent and cursor-free")
for rect in [CGRect.zero,CGRect(x:-1,y:10,width:80,height:80),CGRect(x:1400,y:100,width:60,height:50)] {
    expect((try? RegionCapture.configuration(rect,size:shotSize,scale:1)) == nil,"Invalid region never falls back to full screen")
}
// A small calibration on one side changes only sensitivity. It cannot
// offset the common starting point or prevent reach to either diagonal.
func calibratedShot(_ calibrated:Side, _ reversed:Bool) -> CGRect? {
    var reach = Calibration()
    reach.center = Point(0.245,0.28)
    reach.corners = [Point(0.11,0.43),Point(0.38,0.43),Point(0.38,0.13),Point(0.11,0.13)]
    reach.side = .left
    var saved = Profiles()
    saved.save(calibrated == .right ? reach.reflected() : reach)
    let y = reversed ? -0.205 : 0.205
    let finish = Array(repeating:pinches25(0.36,y,left:0.92,right:0.92),count:6)
    return captures(shoot(draw25(x:0.36,y:y,count:18)+finish,profiles:saved)).first
}
for side in [Side.left,.right] {
    for reversed in [false,true] {
        expect(calibratedShot(side,reversed) == CGRect(origin:.zero,size:shotSize),
               "One compact fit covers both diagonals, including mirrored hand and swapped labels")
    }
}
let desktop292 = FileManager.default.urls(for:.desktopDirectory,in:.userDomainMask)[0]
expect(RegionCapture.destination(nil) == desktop292 && RegionCapture.destination("") == desktop292 &&
       RegionCapture.destination("relative/path") == desktop292,"No custom save folder uses the macOS desktop")
let sample292 = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/My Shots",isDirectory:true)
for setting in ["~/Documents/My Shots",sample292.path,sample292.absoluteString] {
    expect(RegionCapture.destination(setting).path == sample292.path,"User-selected Screenshot folder is respected")
}
expect(RegionCapture.label(sample292) == "~/Documents/My Shots","Saved confirmation shows the real destination")
print("Screenshot destination: \(RegionCapture.label(RegionCapture.folder))")
func checkPNG23() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("HandScroll-Test-\(UUID())")
    defer { try? FileManager.default.removeItem(at:folder) }
    let ctx = CGContext(data:nil,width:206,height:174,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(red:0.0,green:0.8,blue:0.6,alpha:1)
    ctx.fill(CGRect(x:0,y:0,width:206,height:174))
    let image = ctx.makeImage()!
    let file = try RegionCapture.save(image,in:folder)
    let other = try RegionCapture.save(image,in:folder)
    let source = CGImageSourceCreateWithURL(file as CFURL,nil)!
    let decoded = CGImageSourceCreateImageAtIndex(source,0,nil)!
    expect(file != other && file.pathExtension == "png" && decoded.width == 206 && decoded.height == 174,
           "Synthetic PNG round-trip and no overwriting simultaneous saves")
    expect((try? RegionCapture.save(image,in:file)) == nil,"Write failure cannot report a saved screenshot")
}
try checkPNG23()
func verifyFreehandLoops() {
    func snaps(_ samples:[Point]) -> Bool {
        var s=InkStroke(samples[0],InkStyle(),0)
        for (i,p) in samples.dropFirst().enumerated() { s.move(p,Double(i+1)/30) }
        s.finish(Double(samples.count)/30)
        if case .circle = s.shape { return true }
        return false
    }
    for count in [7,9,14,28,54] {
        for direction in [-1.0,1.0] {
            for amount in [0.88,1.0,1.09] {
                let loop=(0...count).map { i -> Point in
                    let a = 0.42 + direction*amount*2*Double.pi*Double(i)/Double(count)
                    return Point(400+115*cos(a)+2*sin(5*a),300+90*sin(a))
                }
                expect(snaps(loop),"Freehand loop at \(count) steps, direction \(direction), \(amount) turns")
            }
        }
    }
    for angle in [0.0,0.38,0.78] {
        let corners=[Point(-80,-80),Point(-80,80),Point(80,80),Point(80,-80),Point(-80,-80)]
        var square=[Point]()
        for (a,b) in zip(corners,corners.dropFirst()) {
            for i in 0..<12 {
                let q=a.toward(b,Double(i)/12)
                square.append(Point(q.x*cos(angle)-q.y*sin(angle),q.x*sin(angle)+q.y*cos(angle)))
            }
        }
        square.append(square[0])
        expect(!snaps(square),"A square remains freehand at angle \(angle)")
    }
    for kind in ["arc","two laps","backtrack","thin oval","figure eight"] {
        let path=(0...60).map { i -> Point in
            var a=2*Double.pi*Double(i)/60
            if kind=="arc" {a *= 0.75}
            if kind=="two laps" {a *= 2}
            if kind=="backtrack" && i>30 {a=2*Double.pi-a}
            let b=kind=="figure eight" ? 2*a : a
            return Point(100*cos(a),(kind=="thin oval" ? 45 : 95)*sin(b))
        }
        expect(!snaps(path),"Preserve freehand \(kind)")
    }
}
verifyFreehandLoops()

func checkStrokeContinuity() {
    func sample(_ x:Double,_ y:Double,_ gap:Double = 0.13) -> Hand {
        var h=pose(x,y,true)
        h.gap=gap; h.side = .left; h.pointing = gap > 0.65
        return h
    }
    func trace(_ points:[[Hand]],dt:Double=0.04) -> (InkBoard,[InkEvent]) {
        var tracker=InkTracker(), events:[InkEvent]=[]
        let board=InkBoard()
        for (i,hands) in points.enumerated() {
            let t=Double(i)*dt
            let event=tracker.step(hands,time:t,aspect:1,size:Point(1081,1041),side:.left,profiles:Profiles(),
                                   gain:1,precision:false,stability:.off)
            board.accept(event,origin:Point(2000,1000),time:t)
            events.append(event)
        }
        return (board,events)
    }
    let aim=sample(0.42,0.42,0.85),start=sample(0.42,0.42),end=sample(0.60,0.42)
    let lifted=sample(0.60,0.42,0.81)
    let prefix=[[aim],[start],[sample(0.45,0.42)]]
    var blind=sample(0.5,0.42)
    blind.grip=nil;blind.gap = .infinity
    var unsure=sample(0.52,0.42); unsure.side=nil
    var tilted=sample(0.52,0.42,0.47); tilted.scale=0.12
    var falseAim=sample(0.52,0.42,0.68); falseAim.scale=0.12
    var mislabeled=sample(0.52,0.42); mislabeled.side = .right
    let noisy=[sample(0.48,0.42,0.27),sample(0.51,0.42,0.31),sample(0.54,0.42,0.42),sample(0.56,0.42,0.19)]
    let cases:[(String,[[Hand]])]=[
        ("slanted pinch and one noisy reading",noisy.map{[$0]}),
        ("missing tips and unknown side",[[blind],[unsure]]),
        ("shortened palm under tilt",[[tilted],[tilted],[tilted]]),
        ("a false pointing pose under tilt",[[falseAim]]),
        ("one incorrect side label",[[mislabeled]]),
        ("two missing frames",[[],[]]),
        ("quick sweep",[[sample(0.67,0.42)]]),
        ("large one-frame opening with no open pose",[[sample(0.52,0.42,0.63)]])
    ]
    for (name,mid) in cases {
        let (board,events)=trace(prefix+mid+[[end],[lifted]])
        expect(events.filter{$0 == .lift}.count == 1 && events.last == .lift && board.strokes.count == 1 &&
               (board.strokes.first?.points.last?.x ?? 0)>700,"One continuous stroke through "+name)
    }
    let interrupted=trace(prefix+Array(repeating:[],count:6)+[[end],[lifted]])
    expect(interrupted.0.strokes.count==1 && interrupted.0.strokes[0].points.last!.x<520,"Long loss cannot join separate strokes")
    let isolated=trace(prefix+[[sample(0.99,0.86)],[end],[lifted]])
    expect(isolated.0.strokes.count==1 && isolated.0.strokes[0].points.allSatisfy{$0.x<760},"A remote sample cannot draw a stray segment")
    let openAfterGap=trace(prefix+[[],[lifted]])
    expect(openAfterGap.1.last == .lift && openAfterGap.0.strokes[0].points.last!.x<520,"Opening while obscured finishes at the last supported point")
    let opening=trace(prefix+[[sample(0.49,0.42,0.43)],[sample(0.54,0.42,0.46)]])
    expect(opening.1.last == .lift && opening.0.strokes[0].points.last!.x<520,"Confirmed release adds no trailing segment")
    let loop=trace([[sample(0.615,0.405,0.85)]] + (0...10).map { i -> [Hand] in
        let a=Double(i)*Double.pi/5
        if i==6 {return []}
        return [sample(0.5+0.115*cos(a),0.405+0.11*sin(a),i==3 ? 0.48 : 0.15)]
    } + [[sample(0.615,0.405,0.85)]])
    expect(loop.0.strokes.count==1 && loop.1.last == .lift,"Fast loop survives noisy gap and camera dropout")
    if case .circle = loop.0.strokes.first?.shape {expect(true,"Fast stroke becomes a circle on release")}
    else {expect(false,"Fast stroke becomes a circle on release")}
}
checkStrokeContinuity()

// Draw mode receives synthetic camera frames. It has no mouse driver.
func verifyInk() {
    var pen = InkTracker()
    var t = 0.0
    func input(_ hands:[Hand],_ dt:Double=0.04) -> InkEvent {
        t += dt
        return pen.step(hands,time:t,aspect:1,size:Point(1001,701),side:.left,profiles:Profiles(),
                        gain:1,precision:false,stability:.off)
    }
    func hand(_ x:Double = 0.5, _ pinched:Bool = false) -> Hand {
        var h = pose(x,0.405,pinched)
        h.side = .left; h.pointing = !pinched; h.open = false
        h.grip = h.palm; h.gap = pinched ? 0.1 : 0.85
        return h
    }
    let closed = hand(0.505,true)
    expect(input([closed]) == .lost,"Held pinch cannot mark on Draw entry")
    guard case .hover(let aim) = input([hand()]) else { expect(false,"Pen aims"); return }
    expect(input([closed]) == .begin(aim),"Pen starts at the visible pre-pinch point")
    guard case .move(let p) = input([hand(0.565,true)]) else { expect(false,"Pen moves"); return }
    expect(p.x > aim.x+60,"Pen moves immediately without the mouse drag delay")
    var part = hand(0.565,true)
    part.gap = 0.176
    guard case .move = input([part]) else { expect(false,"Noise keeps pen down"); return }
    part.gap = 0.225
    guard case .move = input([part]) else { expect(false,"A small gap while tilted keeps contact"); return }
    part.gap = 0.43
    expect(input([part]) == .hold,"An uncertain release holds its last point")
    expect(input([part]) == .lift,"A confirmed opening lifts without a trailing point")
    guard case .hover = input([part]) else { expect(false,"No re-trigger while barely apart"); return }
    guard case .begin = input([closed]) else { expect(false,"Re-pinch without spreading fingers"); return }
    expect(input([hand(0.565)]) == .lift,"Open fingers end a stroke immediately")
    var other = closed; other.side = .right
    _ = input([hand()]); _ = input([closed])
    expect(input([other]) == .hold && input([other],0.21) == .lost && input([closed]) == .lost,"A second hand cannot inherit a stroke")
    _ = input([hand()]); _ = input([closed])
    expect(input([closed],0.3) == .lost,"Lost frames cannot bridge two strokes")
    func wave(_ xs:[Double],swipe:Bool = true) -> [InkPalm.Result] {
        var scrub = InkPalm(), result:[InkPalm.Result] = []
        for (i,x) in xs.enumerated() {
            var palm = pose(x); palm.side = .left
            let action = scrub.step([palm],side:.left,time:Double(i)*0.04,swipe:swipe && i == 4 ? -1 : nil)
            if action != .none { result.append(action) }
        }
        return result
    }
    let pass = (0...5).map { 0.4+Double($0)*0.04 }
    let back = Array(pass.reversed())
    expect(wave(Array(repeating:0.5,count:42),swipe:false).isEmpty,"Holding a palm never clears")
    expect(wave(pass+back+pass+back) == [.clear],"Scrub clears once without switching Spaces")
    expect(wave(back+pass+back,swipe:false) == [.clear],"Reverse scrub works with swipes disabled")
    expect(wave(pass+back).isEmpty,"A rebound cancels a swipe without clearing")
    expect(wave(pass+Array(repeating:0.60,count:12)) == [.space(-1)],"A one-way swipe still switches desktop")
    expect(wave((0..<38).map { 0.5+0.008*sin(Double($0)) },swipe:false).isEmpty,"Palm jitter never erases")
    var interactions = Interaction()
    let focus = Point(0.83,0.21)
    func gesture(_ hands:[Hand]) -> InteractionFrame {
        t += 0.04
        return interactions.step(hands,time:t,aspect:1,current:focus,annotating:true)
    }
    for _ in 0..<8 { _ = gesture([hand()]) }
    let scroll = gesture([peaceHand(0.5,0.405,side:.left)])
    expect(scroll.cursor.position == focus && scroll.cursor.phase == .scrolling,"V scroll targets the pen")
    if case .scroll = gesture([peaceHand(0.5,0.445,side:.left)]).gesture?.action {
        expect(true,"V scroll moves immediately during drawing")
    } else { expect(false,"Wheel passed to desktop while drawing") }
    for _ in 0..<8 { _ = gesture([hand()]) }
    let clicks = (0..<15).flatMap { i in gesture([i<12 ? closed : hand()]).cursor.events }
    expect(clicks.allSatisfy { if case .move = $0 { return true };return false },"No desktop press, click or drag on ink release")
    let board = InkBoard(), origin = Point(600,500)
    @discardableResult func send(_ event:InkEvent) -> InkTool? {
        t += 0.04; return board.accept(event,origin:origin,time:t)
    }
    send(.begin(Point(656,520)))
    expect(board.style.width == 2,"Minimum brush width")
    send(.move(Point(749,520)))
    expect(board.style.width == 17,"Thickness follows the pinch")
    send(.move(Point(1110,240))); send(.lift)
    expect(board.style.width == 32 && board.strokes.isEmpty,"A slider grab stays captured off the HUD")
    send(.begin(Point(120,120))); send(.move(Point(845,605)))
    expect(send(.lift) == nil && board.strokes.count == 1,"Crossing Done while drawing does not exit")
    send(.begin(Point(844,607))); expect(send(.lift) == .done,"A deliberate pinch on Done exits")
    send(.begin(Point(722,602))); send(.lost)
    expect(board.strokes.count == 1 && board.tool == nil,"Losing a control never activates it")
    board.style.width = 3; send(.begin(Point(100,60))); send(.lift)
    expect(board.strokes.map{$0.style.width} == [32,3],"Existing marks keep their own width and a tap makes a dot")
    board.undo(at:t); expect(board.strokes.count == 1,"Undo removes one stroke")
    board.clear();board.clear()
    expect(board.strokes.isEmpty,"Scrub removes all strokes")
    board.undo(at:t)
    expect(board.strokes.count == 1,"Undo restores a mistaken scrub once")
    board.fade = true; board.expire(t+6)
    expect(board.strokes.isEmpty,"Timed ink disappears after five seconds")
    for mode in InkMode.allCases {
        let p = Point(origin.x+30+60*Double(mode.rawValue),origin.y+145)
        send(.begin(p)); expect(send(.lift) == .mode(mode),"HUD selects tool by pinch")
    }
    let target = Point(12,690), size = Point(1024,710)
    var arrow = InkStroke(target,InkStyle(),0,mode:.arrow,display:size)
    let tail = arrow.points[0]
    expect(arrow.shape == .arrow && tail.x > target.x && tail.y < target.y && arrow.points.last == target,"Arrow points to bottom-left on tap")
    arrow.move(target,0.1,rotation:0.3)
    expect(arrow.points.first != tail && arrow.points.last == target,"Wrist rotates around the fixed arrowhead")
    arrow.move(Point(256,381),0.2)
    expect(arrow.points == [Point(256,381),target],"Pull the tail to size and direct an arrow")
    board.mode = .circle; board.fade = false
    send(.begin(Point(150,100)));send(.move(Point(180,140)));send(.lift)
    board.mode = .square
    send(.begin(Point(240,150)));send(.move(Point(190,165)));send(.lift)
    expect(board.strokes.map{$0.shape} == [.circle(Point(150,100),50),.square(Point(240,150),50)],"Resize centred circle and square")
    send(.begin(target)); send(.lost)
    expect(board.strokes.count == 2,"No phantom shape on lost hand")
    board.mode = .mouse
    send(.begin(target));send(.lift)
    expect(board.strokes.count == 2,"Mouse mode retains annotations without new marks")
    var line = InkStroke(Point(30,70),InkStyle(),0)
    line.move(Point(110,72),0.1);line.move(Point(194,70),0.2)
    line.move(Point(194,70),0.54)
    expect(line.shape == .free,"Ordinary line stays freehand")
    line.move(Point(196,70),0.7)
    expect(line.shape == .arrow,"Holding a straight stroke adds an arrowhead")
    line.move(Point(248,120),0.74)
    expect(line.shape == .free,"Continuing restores freehand")
    var circle = InkStroke(Point(200,120),InkStyle(),0)
    for i in 1...30 {
        let a = Double(i)*Double.pi/15
        circle.move(Point(120+80*cos(a),120+76*sin(a)),Double(i)/30)
    }
    circle.finish(1)
    if case .circle(_,let r) = circle.shape { expect(abs(r-78)<2,"Closed loop snaps to a circle") }
    else { expect(false,"Circle recognition") }
    let ctx = CGContext(data:nil,width:310,height:230,bitsPerComponent:8,bytesPerRow:310*4,space:CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    board.strokes[1].paint(ctx,opacity:1)
    let border = ctx.data!.assumingMemoryBound(to:UInt8.self)
    expect(border[(80*310+190)*4+3] > 200 && border[(80*310+240)*4+3] == 0,"Square has a transparent centre")
    ctx.clear(CGRect(x:0,y:0,width:310,height:230))
    circle.paint(ctx,opacity:1)
    let pixels = ctx.data!.assumingMemoryBound(to:UInt8.self)
    expect(pixels[(120*310+198)*4+3] > 220 && pixels[(120*310+120)*4+3] == 0,
           "Native paint draws an opaque rim and leaves the desktop transparent")
    board.reset()
    expect(board.tip == nil && board.active == nil && board.strokes.isEmpty,"Leaving Draw drops all temporary ink")
}
verifyInk()
// Replay the actual joint parser. The wrist stays put and the fingers
// move on a short arc. No camera frames or desktop events are needed.
func verifyScrubMotion() {
    func waving(_ angle:Double, _ offset:Point = Point(0,0), partial:Bool = false) -> Hand {
        let base = Point(0.68,0.32)+offset
        func project(_ x:Double,_ y:Double) -> Point {
            base + Point(x*cos(angle)-y*sin(angle),x*sin(angle)+y*cos(angle))
        }
        var joints:[Joint:Point] = [.wrist:base,.thumb:project(-0.14,0.18)]
        for (i,group) in [[Joint.indexBase,.indexPIP,.index],[.middleBase,.middlePIP,.middle],
                         [.ringBase,.ringPIP,.ring],[.littleBase,.littlePIP,.little]].enumerated() {
            let x = Double(i)*0.046-0.069
            joints[group[0]] = project(x,0.16)
            joints[group[1]] = project(x,0.245)
            joints[group[2]] = project(x,0.316)
        }
        if partial { joints[.littlePIP] = nil; joints[.indexPIP] = nil }
        var h = Hand.read(joints)!
        h.side = .left
        return h
    }
    let pass = (0...4).map { Double($0)*0.5-1 }
    let path = pass + pass.reversed() + pass
    func replay(_ frames:[[Hand]],_ dt:Double = 0.04,side:Side? = .left,swipe:Int? = nil) -> [InkPalm.Result] {
        var scrub = InkPalm(), result:[InkPalm.Result] = []
        for (i,hands) in frames.enumerated() {
            let event = scrub.step(hands,side:side,time:Double(i)*dt,swipe:i==3 ? swipe : nil)
            if event != .none { result.append(event) }
        }
        return result
    }
    let wrist = path.map { [waving($0*0.155)] }
    expect(replay(wrist) == [.clear],"Waving at the wrist clears even when the palm hardly moves")
    // Start midway between the extrema, as a hand resting upright would.
    // At 15 fps one lost frame can hide a whole peak in a brisk wave.
    for fps in [15.0,24.0,30.0,60.0] {
        for hz in [1.5,2.25,3.0,3.75] {
            for sign in [-1.0,1.0] {
                for drop in [false,true] {
                    func shake(_ angle:Double) -> [InkPalm.Result] {
                        let frames:[[Hand]] = (0...Int(ceil(fps*2/hz))).map { i in
                            if drop && i%8 == 3 { return [] }
                            let phase = Double(i)*2*Double.pi*hz/fps
                            return [waving(angle*sign*sin(phase),partial:i%4==0)]
                        }
                        return replay(frames,1/fps)
                    }
                    expect(shake(0.15) == [.clear],"Centred wrist wave clears once at \(fps) fps and \(hz) Hz, direction \(sign), gaps \(drop)")
                    expect(shake(0.06).isEmpty,"Small oscillations keep marks at \(fps) fps and \(hz) Hz, direction \(sign), gaps \(drop)")
                }
            }
        }
    }
    expect(replay(path.map { [waving(0,Point($0*0.029,$0*0.009))] }) == [.clear],"A small, natural open-hand shake clears")
    expect(replay(path.map { [waving(0,Point($0*0.044,$0*0.069))] }) == [.clear],"A diagonal shake clears")
    expect(replay(path.map { [waving(0,Point(0,$0*0.055))] }) == [.clear],"Vertical open-hand shake clears")
    expect(replay(path.map { [waving($0*0.19,partial:true)] }) == [.clear],"Gaps in the finger joints do not disable scrub")
    var interrupted = wrist
    interrupted[2] = []; interrupted[6] = []; interrupted[7] = []
    interrupted[11][0].side = nil
    interrupted[12][0].side = .right
    expect(replay(interrupted,0.068) == [.clear],"Short camera gaps and hand-label changes preserve motion")
    var restHand = pose(1.35); restHand.open = false; restHand.side = .right
    expect(replay(wrist.map { [restHand]+$0 },side:nil) == [.clear],"Resting second hand is ignored")
    expect(replay(wrist,side:.right) == [.clear],"Either hand can use the eraser without changing pointer preference")
    let fast = [-0.14,0.135,-0.13,0.148,0.15].map { [waving(0,Point($0,0))] }
    expect(replay(fast,0.085) == [.clear],"A rapid shake at low camera speed stays tracked")
    let rest = Array(repeating:[waving(0)],count:15)
    expect(replay(wrist+rest,swipe:-1) == [.clear],"A shake wins over a pending desktop change")
    expect(replay(Array(wrist.prefix(6)) + Array(repeating:[],count:10) + Array(wrist.suffix(8))).isEmpty,"Stale samples cannot join different gestures")
    expect(replay(path.map { [waving($0*0.03)] }).isEmpty,"Finger tremor does not clear")
    expect(replay(path.map { [peaceHand(0.65+0.1*$0,0.4+0.1*$0,side:.left)] }).isEmpty,"Moving peace signs cannot clear")
    expect(replay(path.map { [pose(0.5+$0*0.1,0.6,true)] },side:nil).isEmpty,"Moving pinches cannot clear")
}
verifyScrubMotion()
// Drive recogniser and palm gate together. Dispatch no OS actions.
for fps in [15, 24, 30, 60] {
  for mirrored in [-1.0,1.0] {
    for kind in ["swipe","scrub","jitter","brake"]{
      var palm = InkPalm()
      var input = Interaction()
      var events = [InkPalm.Result]()
      let n = Int(round(0.24*Double(fps)))
      for i in 0...n*5 {
        let t = Double(i)/Double(fps)
        let segment = min(kind=="scrub" ? 3 : kind=="brake" ? 2 : 1,Double(i)/Double(n))
        let u = (segment < 1 ? segment : segment < 2 ? 2-segment : segment-2)
        let x = 0.72 + mirrored*(kind=="jitter" ? sin(t*50)*0.022 : 0.23*u)
        let hand = Hand(palm:Point(x,0.48+sin(t*9)*0.014),scale:0.17,grip:Point(x,0.61),gap:0.75,open:true,victory:false,pointing:false,side:.left)
        var frame = input.step([hand],time:t,aspect:1.6,tracking:Tracking(side:.left),annotating:true)
        var swipe:Int?
        if case .space(let s) = frame.gesture?.action { swipe=s;frame.gesture=nil }
        if frame.gesture?.action != nil { palm=InkPalm() }
        let result=palm.step([hand],side:.left,time:t,swipe:swipe)
        if result != .none { events.append(result) }
        precondition(frame.cursor.events.isEmpty)
      }
      let expected:[InkPalm.Result] = kind=="swipe" ? [.space(mirrored > 0 ? -1:1)] : kind=="scrub" ? [.clear] : []
      expect(events == expected,"Draw \(kind) at \(fps) fps in direction \(mirrored)")
    }
  }
}

do {
    var cadence = TrackingCadence(), idleCount=0
    for i in 0..<120 {
        let t=Double(i)/30
        if cadence.shouldProcess(at:t,preview:false) {
            if i>=60 { idleCount+=1 }
            cadence.detected(false,at:t)
        }
    }
    expect((19...21).contains(idleCount),"Idle probes at 10 Hz on a 30 fps camera")
    expect(cadence.shouldProcess(at:4.2,preview:false),"Idle probe")
    expect(cadence.shouldProcess(at:4.23,preview:true),"Calibration runs at full rate")
    cadence.detected(true,at:4.23)
    expect(cadence.shouldProcess(at:4.26,preview:false),"First hand restores full speed")
    var meter=TrackingPower()
    for i in 0...40 {
        meter.record(.init(time:Double(i),cpu:Double(i)/20,nanojoules:UInt64(i)*250_000_000,frames:i*10))
    }
    expect(meter.average?.seconds==30 && meter.average?.cpuPercent==5 && meter.average?.watts==0.25 && meter.average?.rate==10,"Process energy and rolling CPU")
    meter.record(.init(time:50,cpu:3,nanojoules:0,frames:500))
    expect(meter.average==nil,"Discard stale measurements after sleep")
}

do {
    var watch = FrameWatchdog()
    expect(watch.poll(at:0,lastFrame:0,ready:true,modal:false) == .wait,"Frame watcher starts normally")
    expect(watch.poll(at:9,lastFrame:0,ready:true,modal:false) == .resume,"Long menu or blocked alert cannot cause a camera timeout")
    expect(watch.poll(at:10,lastFrame:9.9,ready:true,modal:true) == .suspend,"Modal alerts suspend input")
    expect(watch.poll(at:18,lastFrame:9.9,ready:true,modal:true) == .suspend,"Keep input suspended for the full dialog")
    expect(watch.poll(at:19,lastFrame:9.9,ready:true,modal:false) == .resume,"Restart the frame deadline on dismissal")
    for t in 20...23 { precondition(watch.poll(at:Double(t),lastFrame:19,ready:true,modal:false) == .wait) }
    expect(watch.poll(at:24,lastFrame:19,ready:true,modal:false) == .timeout,"Real loss of camera frames still times out")
    var cold = FrameWatchdog()
    for t in 0...12 { precondition(cold.poll(at:Double(t),lastFrame:0,ready:false,modal:false) == .wait) }
    expect(cold.poll(at:13,lastFrame:0,ready:false,modal:false) == .timeout,"Cold-start deadline remains enforced")
}

// Feed live recognizers in practice without creating a driver or capture service.
func taught(_ lesson:Lesson,_ frames:[[Hand]],_ tracking:Tracking = Tracking()) -> Bool {
    var practice = LessonPractice()
    for (i,hands) in frames.enumerated() {
        _ = practice.step(lesson,hands,at:Double(i)*0.04,aspect:1.6,tracking:tracking)
    }
    return practice.feedback.checked
}
let tourAim = pointOn + (1...9).map { [finger(0.8+Double($0)*0.025)] }
expect(taught(.aim,tourAim) && !taught(.aim,pointOn),"Aim needs cursor travel")
expect(!taught(.aim,tourAim,Tracking(side:.left)),"Wrong hand cannot earn progress")
expect(taught(.click,singleTap) && !taught(.click,holdOn+openAgain),"Practice click requires an actual tap")
expect(taught(.drag,highlighted+releasedText) && !taught(.drag,highlighted+noHand) && !taught(.drag,holdOn+openAgain),"Practice drag needs travel and deliberate release")
expect(taught(.scroll,up) && !taught(.scroll,pointOn),"Peace scroll moves sample")
expect(taught(.doubleClick,singleTap+squeeze+openAgain) && !taught(.doubleClick,singleTap),"Double click needs a pair")
expect(taught(.rightClick,pointOn+shortcutHold) && !taught(.rightClick,singleTap),"Context click")
expect(taught(.minimise,bird) && !taught(.minimise,Array(bird.prefix(4))),"Minimise needs sustained pose")
expect(taught(.swipe,right) && !taught(.swipe,bird),"Switch practice desktop")
expect(taught(.voice,shaka) && !taught(.voice,up),"Practise voice shortcut locally")
expect(taught(.screenshot,shot25) && !taught(.screenshot,pull25),"Practice capture needs actual release")
expect(taught(.zoom,both,dual) && taught(.lock,lock,dual),"Optional two-hand training")
let oneTour = Lesson.steps(Tracking(),Options())
expect(!oneTour.contains(.zoom) && oneTour.prefix(4) == [.welcome,.aim,.click,.calibrate],"Aim and click before reach")
expect(Lesson.minimise.resumed(on:oneTour,calibrated:false) == .calibrate,"No missing profile bypass")
expect(Lesson.swipe.resumed(on:Lesson.steps(Tracking(),Options(spaces:false)),calibrated:true) == .voice,"Disabled gesture never blocks return")
expect(!taught(.calibrate,tourAim) && !taught(.finish,singleTap),"Only a valid calibration and explicit finish can advance")
expect(DesktopSetup.accessibility.surface(settings:false,learning:true) == .prompt && DesktopSetup.calibrating.surface(settings:false,learning:true) == .guide,"Permission and calibration surfaces take priority")
expect(DesktopSetup.active.surface(settings:true,learning:true) == .settings && DesktopSetup.active.surface(settings:false,learning:false) == .hud,"Settings and completed walkthrough routes")
expect(DesktopSetup.calibrate.surface(settings:false,learning:true) == .lessons && DesktopSetup.active.surface(settings:false,learning:true) == .lessons,"Practice owns both sides of calibration")
print("\(passed) checks passed. No system input posted.")
