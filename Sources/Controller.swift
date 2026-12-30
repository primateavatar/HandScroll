import AppKit
import AVFoundation
import SwiftUI
import QuartzCore

final class Controller: ObservableObject {
    enum WindowHint: Equatable {
        case hold(Double)
        case result(String)
    }
    private let camera = Camera()
    private(set) var power = TrackingPower()
    private var input = Interaction()
    private var minimizer = WindowMinimizer(focused:FocusedWindow.current, minimize:{ $0.minimize() })
    @Published private(set) var windowHint: WindowHint?
    private var hintUntil = -100.0
    private let driver = MouseDriver()
    private var hud = HUDInput()
    private var selection = ScreenSelection()
    private var voiceRequest = 0
    private var shotTask:Task<Void,Never>?
    private var askedForCapture = false
    @Published private(set) var captureAllowed = false
    var showShot: ((ShotDisplay) -> Void)?
    var showInk: ((InkBoard?,CGRect) -> Void)?
    var inkTools = CGRect.zero
    @Published private(set) var drawing = false
    @Published private(set) var brush:InkStyle = {
        let defaults = UserDefaults.standard
        let w = defaults.object(forKey:"brushWidth") as? Int ?? 8
        let c = defaults.integer(forKey:"brushColor")
        return InkStyle(width:min(32,max(2,w)),color:InkStyle.palette.indices.contains(c) ? c : 0)
    }()
    @Published private(set) var autoFade = UserDefaults.standard.bool(forKey:"inkFade")
    @Published private(set) var clearProgress = 0.0
    @Published private(set) var arrowReady = false
    private let ink = InkBoard()
    private var pen = InkTracker()
    private var scrub = InkPalm()
    private var inkFocus:Point?
    @Published private(set) var inkMode:InkMode = .pen
    private var annotating:Bool { drawing && inkMode != .mouse }
    private let targets = TargetAssist()
    private var practiceMotion = TargetMotion()
    var railGeometry: Rails?
    @Published private(set) var cue: RailCue?
    @Published var assist = (UserDefaults.standard.object(forKey:"assistButtons") as? Bool) ?? true {
        didSet { resetInput(); UserDefaults.standard.set(assist,forKey:"assistButtons") }
    }
    @Published var stability = Stability(rawValue:UserDefaults.standard.string(forKey:"stabilityMode") ?? "") ?? .balanced {
        didSet { resetInput(); UserDefaults.standard.set(stability.rawValue,forKey:"stabilityMode") }
    }
    private var watchdog: Timer?
    private var timer: Timer?
    private var suspendedUntil = -100.0
    private var running = false
    private var generation = 0
    private var lastFrame = 0.0
    private var frameWatchdog = FrameWatchdog()
    private var lastUI = 0.0
    private var lastPreview = -100.0
    private var spaceChange = SpaceTransition()
    var showOnCurrentSpace: (() -> Void)?
    private var inactive = Set<Notification.Name>()
    private var sleeping: Bool { !inactive.isEmpty }
    @Published private(set) var askedAX = false
    @Published private var askingCamera = false
    private var icon = ""
    private var until = -100.0
    private var recent = ""
    var updateIcon: ((String,String) -> Void)?
    var drawPointer: ((CursorFrame?) -> Void)?
    var resize: (() -> Void)?

    @Published private(set) var settingsOpen = false
    private var lastSurface:Surface?
    @Published private var checkpoint = Lesson(rawValue:UserDefaults.standard.string(forKey:"gestureCourseV1") ?? "") ?? .welcome {
        didSet { UserDefaults.standard.set(checkpoint.rawValue,forKey:"gestureCourseV1") }
    }
    @Published private(set) var feedback = LessonFeedback()
    private var practice = LessonPractice()
    private var checkedAt:Double?
    var course:[Lesson] { Lesson.steps(tracking,options) }
    var lesson:Lesson { checkpoint.resumed(on:course,calibrated:profile != nil) }
    var surface:Surface { nextStep.surface(settings:settingsOpen,learning:checkpoint != .done) }

    private func restartPractice() {
        practice = LessonPractice(); checkedAt = nil
        if feedback != LessonFeedback() { feedback = LessonFeedback() }
    }
    private func setLesson(_ value:Lesson) {
        restartPractice()
        checkpoint = value
    }
    func replayLessons() {
        guard !calibrating else { return }
        setLesson(.welcome)
        settingsOpen = false
        refresh()
    }
    func previousLesson() {
        guard surface == .lessons, let i = course.firstIndex(of:lesson), i > 0 else { return }
        setLesson(course[i-1])
    }
    func startLesson(_ displayed:Lesson) {
        guard surface == .lessons, lesson == displayed else { return }
        switch displayed {
        case .welcome: setLesson(.aim)
        case .calibrate: calibrate()
        case .finish: useDesktop()
        default: break
        }
    }
    func useDesktop() {
        guard surface == .lessons, profile != nil, lesson == .welcome || lesson == .finish else { return }
        setLesson(.done)
        refresh()
    }
    private func advanceLesson() {
        if let i = course.firstIndex(of:lesson), i+1 < course.count { setLesson(course[i+1]) }
    }
    private func practise(_ frame:HandFrame) {
        guard lesson.interactive else { return }
        if let checkedAt {
            if frame.time-checkedAt >= 1.05 { advanceLesson() }
            return
        }
        let result = practice.step(lesson,frame.hands,at:frame.time,aspect:frame.aspect,
                                   tracking:tracking,options:options,profiles:profiles,
                                   gain:gain,hold:hold,precision:precision,stability:stability)
        if result != feedback { feedback = result }
        if result.checked { checkedAt = frame.time }
    }
    private var setupOpen:Bool { surface != .hud }
    @Published var showMonitor = (UserDefaults.standard.object(forKey:"handMonitor") as? Bool) ?? true {
        didSet {
            if !showMonitor { hands = [] }
            UserDefaults.standard.set(showMonitor,forKey:"handMonitor")
            resize?()
        }
    }
    @Published var setupHeight:CGFloat = 700
    @Published private(set) var board = PracticeBoard()
    @Published var gain = (UserDefaults.standard.object(forKey:"mouseGain") as? Double) ?? 1.0 {
        didSet { resetInput(); UserDefaults.standard.set(gain,forKey:"mouseGain") }
    }
    @Published var hold = (UserDefaults.standard.object(forKey:"mouseHold") as? Double) ?? 0.30 {
        didSet { resetInput(); UserDefaults.standard.set(hold,forKey:"mouseHold") }
    }
    @Published var precision = UserDefaults.standard.bool(forKey:"marblePrecision") {
        didSet { resetInput(); UserDefaults.standard.set(precision,forKey:"marblePrecision") }
    }
    @Published private(set) var tracking: Tracking = {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey:"fistHand"), let value = try? JSONDecoder().decode(Tracking.self,from:data) { return value }
        if let data = defaults.data(forKey:"handSelection"), let old = try? JSONDecoder().decode(Tracking.self,from:data),
           old.side != nil || old.mode == .both { return old }
        return Tracking(side:.left)
    }() {
        didSet {
            guard tracking != oldValue else { return }
            resetInput(); calibrator = nil
            UserDefaults.standard.set(try? JSONEncoder().encode(tracking),forKey:"fistHand")
        }
    }
    @Published var options: Options = {
        guard let data = UserDefaults.standard.data(forKey:"gestureOptions"),
              var value = try? JSONDecoder().decode(Options.self,from:data) else { return Options() }
        value.pointer = false
        return value
    }() {
        didSet {
            resetInput()
            UserDefaults.standard.set(try? JSONEncoder().encode(options),forKey:"gestureOptions")
        }
    }
    @Published private(set) var profiles:Profiles = {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey:"reachProfiles16") ?? defaults.data(forKey:"reachProfiles15") ?? defaults.data(forKey:"reachProfiles14"),
              let saved = try? JSONDecoder().decode(Profiles.self,from:data),
              [saved.left,saved.right,saved.fallback].compactMap({ $0 }).allSatisfy(\.valid) else { return Profiles() }
        return saved
    }()
    var profile: Calibration? { profiles.exact(tracking.side) }
    var calibrating: Bool { calibrator != nil && calibrator?.step != .complete }
    var calibrationSide:String {
        let selected = calibrator?.result.side ?? tracking.side
        return selected.map { $0.rawValue.capitalized + " hand" } ?? "One hand"
    }
    private func persistFits() {
        UserDefaults.standard.set(try? JSONEncoder().encode(profiles),forKey:"reachProfiles16")
    }
    private(set) var preview:CGImage?
    @Published private(set) var calibrator: Calibrator? {
        didSet {
            let show = calibrator?.step.cameraVisible == true
            if show != (oldValue?.step.cameraVisible == true) { camera.setPreview(show) }
            if !show { preview = nil }
        }
    }
    @Published private(set) var cameraStatus = AVCaptureDevice.authorizationStatus(for:.video)
    @Published private(set) var accessible = Output.trusted
    @Published private(set) var skydive = Output.skydiveRunning
    @Published private(set) var paused = false
    @Published private(set) var locked = false
    @Published private(set) var problem: String?
    @Published private(set) var hands: [Hand] = []
    @Published private(set) var aspect = 16.0/9.0
    @Published private(set) var label = "Starting"
    @Published private(set) var progress = 0.0
    @Published private(set) var phase:CursorPhase = .idle
    @Published private(set) var ready = false
    var needsSetup: Bool { cameraStatus != .authorized || !accessible }
    var nextStep: DesktopSetup {
        .next(camera:cameraStatus,asking:askingCamera,accessibility:accessible,ready:ready,
              paused:paused,locked:locked,problem:problem,calibrating:calibrating,calibrated:profile != nil)
    }
    var live: Bool { surface == .hud && nextStep.allowsInput(settings:settingsOpen,sleeping:sleeping) }
    var status: String {
        if drawing { return "Draw mode" }
        if calibrating { return "Calibrating" }
        if settingsOpen { return "Settings" }
        if surface == .lessons { return "Gesture walkthrough" }
        if live { return "Live" }
        return nextStep.detail
    }

    func toggleSettings() {
        guard !calibrating else { return }
        if drawing { endDrawing(); return }
        resetInput()
        settingsOpen.toggle()
        refresh()
    }
    func selectHand(_ selection:Tracking) {
        guard !calibrating, settingsOpen || nextStep == .calibrate || surface == .lessons else { return }
        if checkpoint != .done && selection != tracking { setLesson(.welcome) }
        tracking = selection
        refresh()
    }
    func performStep(_ displayed:DesktopSetup) {
        refresh()
        guard surface == .prompt, !sleeping, nextStep.accepts(displayed) else { return }
        switch displayed {
        case .requestCamera, .cameraSettings: authorizeCamera()
        case .accessibility: authorizeInput()
        case .retry: retry()
        case .resume: togglePause()
        case .calibrate: calibrate()
        case .restricted, .waitingForCamera, .warmingUp, .calibrating, .active, .unlock: break
        }
    }
    func calibrate() {
        guard setupOpen, ready, cameraStatus == .authorized, !paused else { return }
        resetInput()
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let display = Point(max(1,bounds.width),max(1,bounds.height))
        calibrator = Calibrator(side:tracking.mode == .one ? tracking.side : nil,display:display,precision:precision)
        refreshIcon(); resize?()
    }
    func learnAim() {
        guard setupOpen, ready, cameraStatus == .authorized, !paused, let fit = profile else { return }
        resetInput()
        let bounds = CGDisplayBounds(CGMainDisplayID())
        calibrator = Calibrator(refining:fit,display:Point(bounds.width,bounds.height))
        refreshIcon(); resize?()
    }
    func keepReach() {
        guard var session = calibrator else { return }
        session.skipMeasurement(); finishFit(session)
    }
    func cancelCalibration() { calibrator = nil; resetInput(); refreshIcon(); resize?() }
    func finishFit(_ session:Calibrator) {
        guard session.step == .complete, session.quick || session.check == 9, session.result.valid else { return }
        let learningReach = lesson == .calibrate && !session.quick
        profiles.save(session.result)
        persistFits()
        if !session.quick { gain = 1 }
        if session.result.steadiness != nil && stability == .off { stability = .balanced }
        resetInput()
        calibrator = nil
        if learningReach && profile != nil { setLesson(.scroll) }
        settingsOpen = false
        refresh()
    }
    func editBox() { calibrator?.edit() }
    func adjustBox(_ box:ReachBox, dragging:Bool = false) {
        calibrator?.adjust(box,dragging:dragging)
    }
    func recenterBox() { calibrator?.recenter() }
    func startTrace() { calibrator?.beginTrace() }
    func retryEdge() { calibrator?.retryEdge() }
    func railValue(_ rail:Rail) -> Double {
        if let cue, cue.rail == rail, cue.grabbed { return rail.value(cue.fraction) }
        return rail == .pointer ? gain : options.speed
    }
    func setRail(_ rail:Rail, _ value:Double) {
        if rail == .pointer { gain = value }
        else { options.speed = value }
    }

    func startDrawing() {
        guard live, !drawing, !selection.busy, shotTask == nil else { return }
        resetInput(keepPreview:true)
        pen = InkTracker(); ink.reset(); inkMode = .pen; ink.mode = .pen
        ink.style = brush; ink.fade = autoFade
        drawing = true; label = "Draw"; hands = []
        suspendedUntil = CACurrentMediaTime()+0.16
        resize?(); refreshIcon()
    }
    func endDrawing() {
        guard drawing else { return }
        resetInput()
        suspendedUntil = CACurrentMediaTime()+0.35
        refreshIcon()
    }
    func setThickness(_ width:Int) {
        guard drawing else { return }
        ink.style.width = min(32,max(2,width))
        updateBrush()
    }
    private func updateBrush() {
        if brush != ink.style {
            brush = ink.style
            UserDefaults.standard.set(brush.width,forKey:"brushWidth")
            UserDefaults.standard.set(brush.color,forKey:"brushColor")
        }
        if arrowReady != ink.arrow { arrowReady = ink.arrow }
        if clearProgress != scrub.progress { clearProgress = scrub.progress }
        showInk?(ink,inkTools)
    }
    func inkAction(_ action:InkTool) {
        guard drawing else { return }
        switch action {
        case .mode(let mode):
            resetInput(keepPreview:true,keepDrawing:true)
            inkMode = mode; ink.mode = mode
            suspendedUntil = CACurrentMediaTime()+0.10
        case .color(let i): if InkStyle.palette.indices.contains(i) { ink.style.color = i }
        case .fade:
            autoFade.toggle(); ink.fade = autoFade; ink.expire(CACurrentMediaTime())
            UserDefaults.standard.set(autoFade,forKey:"inkFade")
        case .undo: scrub = InkPalm(); ink.undo(at:CACurrentMediaTime())
        case .clear: scrub = InkPalm(); ink.clear()
        case .done: endDrawing(); return
        case .size,.blank: break
        }
        updateBrush()
    }
    private func stopPen(_ t:Double) {
        pen = InkTracker()
        ink.accept(.lost,origin:Point(0,0),time:t)
        updateBrush()
    }
    // A pinch belongs to the canvas or the HUD for its entire lifetime.
    // All other poses continue through Interaction, including the peace sign.
    private func draw(_ frame:HandFrame, _ screen:CGRect) -> Bool {
        guard live, !inkTools.isEmpty else { return true }
        let size = Point(screen.width,screen.height)
        let wasHeld = ink.captured
        let event = pen.step(frame.hands,time:frame.time,aspect:frame.aspect,size:size,
                             side:tracking.side,profiles:profiles,gain:gain,precision:precision,stability:stability,
                             onControl:ink.tool != nil)
        let action = ink.accept(event,origin:Point(inkTools.minX,inkTools.minY),time:frame.time,
                                display:size,rotation:pen.rotation)
        if let p = ink.tip, !inkTools.contains(CGPoint(x:p.x,y:p.y)) {
            inkFocus = Point(p.x/(size.x-1),p.y/(size.y-1))
        }
        if let action { inkAction(action); return true }
        updateBrush()
        if ink.captured {
            if !wasHeld {
                input.cancel(); minimizer.cancel(); windowHint = nil; scrub = InkPalm()
                driver.park(); drawPointer?(nil)
            }
            return true
        }
        return false
    }
    func start() {
        camera.onFrame = { [weak self] in self?.accept($0) }
        camera.onError = { [weak self] id, message in
            guard let self, self.generation == id else { return }
            self.fail(message)
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(resetTargets),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        center.addObserver(self,selector:#selector(spaceChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        for (pause,resume) in Self.sleepEvents {
            center.addObserver(self,selector:#selector(statusChanged(_:)),name:pause,object:nil)
            center.addObserver(self,selector:#selector(statusChanged(_:)),name:resume,object:nil)
        }
        NotificationCenter.default.addObserver(self, selector:#selector(screenChanged),
            name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let monitor = Timer(timeInterval:0.08,repeats:true) { [weak self] _ in
            guard let self else { return }
            if self.drawing {
                let now = CACurrentMediaTime()
                if now-self.lastFrame > InkTracker.grace && self.ink.tip != nil { self.stopPen(now) }
                if now-self.lastFrame > 0.32 && self.clearProgress > 0 {
                    self.scrub = InkPalm(); self.updateBrush()
                }
            }
            guard self.driver.isDown || self.input.busy || self.hud.held || self.selection.busy || self.windowHint != nil else { return }
            if CACurrentMediaTime()-self.lastFrame > (self.selection.active ? 0.36 : 0.22) { self.resetInput(keepDrawing:true) }
        }
        watchdog = monitor
        RunLoop.main.add(monitor,forMode:.common)
        timer = Timer.scheduledTimer(withTimeInterval:0.85, repeats:true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 0.1
        refresh()
    }
    @objc private func resetTargets() {
        targets.clear(); minimizer.cancel()
        if input.scrollingPage || selection.busy || shotTask != nil { resetInput(keepPreview:true,keepDrawing:true) }
    }
    @objc private func spaceChanged() {
        guard !sleeping else { return }
        spaceChange.arrived(at:CACurrentMediaTime())
        // No drag, click, hover target, or previous cursor comparison may
        // carry into the next Space. Keep the capture session running.
        resetInput(keepPreview:true,keepDrawing:true)
        showOnCurrentSpace?()
    }
    @objc private func screenChanged() {
        resetInput()
        if calibrating, let display = calibrator?.display {
            let new = CGDisplayBounds(CGMainDisplayID())
            if display != Point(new.width,new.height) {
                if calibrator?.quick == true { learnAim() } else { calibrate() }
            }
        }
        resize?()
    }
    // A screen waking must not override an inactive login session.
    private static let sleepEvents: [Notification.Name:Notification.Name] = [
        NSWorkspace.willSleepNotification:NSWorkspace.didWakeNotification,
        NSWorkspace.screensDidSleepNotification:NSWorkspace.screensDidWakeNotification,
        NSWorkspace.sessionDidResignActiveNotification:NSWorkspace.sessionDidBecomeActiveNotification
    ]
    @objc private func statusChanged(_ event:Notification) {
        if Self.sleepEvents[event.name] != nil {
            inactive.insert(event.name)
            if running { stop() }
        } else if let entry = Self.sleepEvents.first(where:{ $0.value == event.name }) {
            inactive.remove(entry.key)
            if !sleeping { refresh() }
        }
    }
    func shutdown() {
        timer?.invalidate(); watchdog?.invalidate()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stop()
    }
    private func stop() {
        power = TrackingPower()
        generation += 1; running = false; ready = false
        calibrator = nil; hands = []; progress = 0; label = "Camera off"
        camera.stop(); resetInput(); resize?()
    }
    private func fail(_ message:String) {
        stop()
        problem = message
        settingsOpen = false
        refreshIcon()
    }
    func retry() { stop(); problem = nil; refresh() }
    func togglePause() {
        paused.toggle()
        if paused { settingsOpen = false; stop() } else { problem = nil }
        refresh()
    }
    func toggleLock() {
        resetInput()
        locked.toggle()
        input.lock(setupOpen ? false : locked)
        refreshIcon()
    }
    private func authorizeCamera() {
        if askingCamera { return }
        if AVCaptureDevice.authorizationStatus(for:.video) == .notDetermined {
            askingCamera = true
            AVCaptureDevice.requestAccess(for:.video) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.askingCamera = false; self.refresh()
                }
            }
        } else { Output.settings("Camera") }
    }
    private func authorizeInput() {
        if askedAX {
            // Use the running bundle, even if other builds have the same name.
            Output.settings("Accessibility")
            revealApp()
            return
        }
        askedAX = true
        Output.settings("Accessibility")
    }
    func revealApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
    func refresh() {
        power.sample()
        let auth = AVCaptureDevice.authorizationStatus(for:.video)
        let trust = Output.trusted
        if settingsOpen && options.screenshotsEnabled {
            let allowed = CGPreflightScreenCaptureAccess()
            if allowed != captureAllowed { captureAllowed = allowed }
        }
        let voiceReady = Output.skydiveRunning
        if voiceReady != skydive { skydive = voiceReady }
        if cameraStatus != auth { cameraStatus = auth; problem = nil }
        if accessible != trust {
            resetInput(); accessible = trust
            suspendedUntil = CACurrentMediaTime()+0.4
        }
        if trust && askedAX { askedAX = false }
        let originalRunning = ["local.rexmachina.HandScroll","local.rexmachina.HandScrollMouse"].contains {
            !NSRunningApplication.runningApplications(withBundleIdentifier:$0).isEmpty
        }
        if originalRunning && !paused {
            if problem != "Quit the earlier HandScroll app to continue." {
                fail("Quit the earlier HandScroll app to continue.")
            }
            return
        } else if !originalRunning && problem == "Quit the earlier HandScroll app to continue." { problem = nil }
        if sleeping || paused || auth != .authorized {
            if running { stop() }
        } else if !running && problem == nil {
            power = TrackingPower()
            generation += 1; running = true
            label = "Starting camera"; lastFrame = CACurrentMediaTime()
            frameWatchdog = FrameWatchdog()
            camera.start(generation)
        } else if running {
            let now = CACurrentMediaTime()
            switch frameWatchdog.poll(at:now,lastFrame:lastFrame,ready:ready,modal:NSApp.modalWindow != nil) {
            case .suspend, .resume:
                resetInput(keepDrawing:true)
                lastFrame = now
                suspendedUntil = max(suspendedUntil,now+0.20)
            case .timeout: fail("No camera frames. Check the camera and retry.")
            case .wait: break
            }
        }
        refreshIcon()
    }
    private func refreshIcon() {
        // Flush any pinch, drag or practice gesture at every mode boundary.
        // A held gesture must never carry from the guide into a real app.
        let mode = surface
        if mode != lastSurface {
            lastSurface = mode
            resetInput()
            input.lock(mode == .hud && locked)
            if mode == .hud { suspendedUntil = CACurrentMediaTime() + 0.45 }
            resize?()
        }
        let name = paused ? "pause.circle" : (locked ? "lock.fill" : (needsSetup || problem != nil ? "hand.raised.slash" : "circle.circle.fill"))
        let key = name + status
        if key != icon { icon = key; updateIcon?(name,status) }
    }

    private func resetInput(keepPreview:Bool = false,keepDrawing:Bool = false) {
        if checkpoint != .done { restartPractice() }
        scrub = InkPalm(); inkFocus = nil
        if drawing && keepDrawing {
            stopPen(CACurrentMediaTime())
        } else if drawing {
            drawing = false; pen = InkTracker(); ink.reset()
            arrowReady = false; clearProgress = 0; showInk?(nil,.zero); resize?()
        }
        if selection.active || shotTask != nil {
            shotTask?.cancel(); shotTask = nil
            showShot?(.hidden)
        }
        selection.cancel()
        voiceRequest += 1
        driver.reset(); input.cancel(); drawPointer?(nil)
        minimizer.cancel(); windowHint = nil; hintUntil = -100
        targets.clear(); practiceMotion = TargetMotion(); hud.cancel(); cue = nil
        board.pointer = nil; board.offset = nil; board.phase = .idle; board.onTarget = false
        progress = 0; until = -100; phase = .idle
        if !keepPreview { hands = [] }
        if ready { label = "Ready" }
    }
    func allowScreenshots() {
        if CGPreflightScreenCaptureAccess() { captureAllowed = true; return }
        if askedForCapture {
            Output.settings("ScreenCapture")
        } else {
            askedForCapture = true
            captureAllowed = CGRequestScreenCaptureAccess()
        }
    }
    func openShots() {
        let folder = RegionCapture.folder
        do {
            try RegionCapture.prepareFolder(folder)
            if NSWorkspace.shared.open(folder) { return }
        } catch {}
        showShot?(.message("Couldn’t open \(RegionCapture.label(folder))",success:false))
    }
    private func saveShot(_ rect:CGRect, size:CGSize) {
        let display = CGMainDisplayID()
        showShot?(.saving)
        guard CGPreflightScreenCaptureAccess() else {
            showShot?(.hidden)
            allowScreenshots()
            showShot?(.message(captureAllowed ? "Ready · Select the area again" :
                "Allow Screen Recording for Fingermouse (HandScroll), then try again",success:false))
            return
        }
        shotTask = Task { @MainActor [weak self] in
            let outcome:ShotDisplay
            do {
                let file = try await RegionCapture.take(rect,display:display,size:size)
                outcome = .saved(file)
            } catch RegionCapture.Failure.permission {
                outcome = .message("Allow Screen Recording for Fingermouse (HandScroll)",success:false)
            } catch RegionCapture.Failure.storage {
                outcome = .message("Couldn’t save to \(RegionCapture.label(RegionCapture.folder))",success:false)
            } catch {
                outcome = .message("Screenshot failed · Try again",success:false)
            }
            guard let self, !Task.isCancelled else { return }
            self.shotTask = nil
            self.suspendedUntil = CACurrentMediaTime()+0.24
            self.showShot?(outcome)
        }
    }
    private func handleShot(_ frame:HandFrame,bounds:CGRect,now:Double) -> Bool {
        if shotTask != nil { return true }
        let wasBusy = selection.busy
        let result = selection.step(frame.hands,at:frame.time,aspect:frame.aspect,size:bounds.size,
                                    profiles:profiles,available:input.canStartShot && !driver.isDown && !hud.held,
                                    allowZoom:tracking.mode == .both && options.zoom)
        if !wasBusy && selection.busy {
            voiceRequest += 1
            driver.reset(); input.cancel(); drawPointer?(nil)
            hud.cancel(); cue = nil; targets.clear(); minimizer.cancel(); windowHint = nil
            if let point = CGEvent(source:nil)?.location { driver.watchScrollTarget(point) }
        }
        switch result {
        case .idle:
            if wasBusy { driver.park() }
            return false
        case .joining: break
        case .preview(let preview):
            showShot?(.frame(preview))
        case .cancel:
            driver.park()
            suspendedUntil = now+0.32
            showShot?(.message("Screenshot cancelled",success:false))
        case .capture(let rect):
            driver.park()
            suspendedUntil = now+0.32
            saveShot(rect,size:bounds.size)
        }
        return true
    }

    private func toggleVoice(_ app:NSRunningApplication) {
        guard app.bundleIdentifier == Output.skydiveID, Output.canSend else { return }
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        voiceRequest += 1
        let token = voiceRequest, pid = app.processIdentifier, hidden = app.isHidden
        let start = CACurrentMediaTime()
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let command = SkydiveVoice.resolve(pid:pid,hidden:hidden)
            DispatchQueue.main.async {
                guard let self, self.voiceRequest == token, self.live, self.options.voice,
                      !self.driver.isDown, !self.selection.active, self.shotTask == nil,
                      !app.isTerminated, Output.canSend, CACurrentMediaTime()-start < 0.55,
                      let foreground, foreground == NSWorkspace.shared.frontmostApplication?.processIdentifier
                else { return }
                if command.action == .show {
                    Output.send(.voice)
                } else if !command.press(for:pid) {
                    // A stale Stop Voice item must never hide the composer or end a task.
                    self.showShot?(.message("Skydive voice unavailable",success:false))
                }
            }
        }
    }
    private func startSkydive() -> String {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier:Output.skydiveID).first {
            toggleVoice(app)
            return "Skydive"
        }
        guard let url = Output.skydiveURL else { return "Skydive not found" }
        let original = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let session = voiceRequest
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at:url,configuration:config) { [weak self] app,error in
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
                guard let self, self.voiceRequest == session, self.live, self.options.voice,
                      !self.selection.active, self.shotTask == nil else { return }
                guard error == nil, app?.bundleIdentifier == Output.skydiveID else {
                    self.label = "Couldn’t open Skydive"
                    return
                }
                // Never deliver a delayed shortcut to a different foreground app.
                guard let original, original == NSWorkspace.shared.frontmostApplication?.processIdentifier,
                      !self.driver.isDown, !self.input.busy, Output.skydiveRunning else { return }
                Output.send(.voice)
            }
        }
        return "Opening Skydive"
    }

    private func accept(_ frame:HandFrame) {
        guard running && generation == frame.generation && !paused && !sleeping else { return }
        let now = CACurrentMediaTime()
        lastFrame = now
        if NSApp.modalWindow != nil || now-frame.time > 0.2 { resetInput(keepDrawing:true); return }
        power.processed()
        if !ready { ready = true; refreshIcon() }
        if var session = calibrator {
            guard session.step != .complete else { return }
            session.sample(frame.hands,aspect:frame.aspect,at:frame.time)
            preview = session.step.cameraVisible ? frame.preview : nil
            hands = frame.hands
            if aspect != frame.aspect { aspect = frame.aspect }
            if session.step == .complete {
                if session.result.valid { finishFit(session) }
                else { session.edit(); calibrator = session }
            } else { calibrator = session }
            return
        }
        if surface == .lessons { practise(frame); return }
        // A monitor is a view of the camera, not a side effect of desktop input.
        // Keep it live during the Spaces animation and physical mouse takeover.
        if showMonitor && !drawing && surface == .hud && now - lastPreview >= 1.0/24.0 {
            lastPreview = now
            if !frame.hands.isEmpty || !hands.isEmpty { hands = frame.hands }
            if aspect != frame.aspect { aspect = frame.aspect }
        }
        guard now >= suspendedUntil, settingsOpen || (surface == .hud && accessible) else { return }
        if !setupOpen {
            guard spaceChange.canControl(frameTime:frame.time) else { return }
            if !Output.trusted || driver.userTookOver() {
                if driver.isDown { driver.release(at:CGEvent(source:nil)?.location) }
                resetInput(keepPreview:true,keepDrawing:true); suspendedUntil = now + 0.65; label = "Mouse parked"; return
            }
        }
        let bounds = CGDisplayBounds(CGMainDisplayID())
        // Touching two closed pinches works even with a single control
        // hand selected. Own both grips until release or cancellation.
        if live && options.screenshotsEnabled && handleShot(frame,bounds:bounds,now:now) {
            if drawing { scrub = InkPalm(); stopPen(frame.time) }
            return
        }
        if annotating {
            let pair = tracking.mode == .both && options.zoom && frame.hands.count == 2 &&
                frame.hands.allSatisfy { $0.pinched() && !$0.middlePinch(profiles.forHand($0.side)) }
            if pair || input.ownsZoom(at:frame.time) { stopPen(frame.time) }
            else if draw(frame,bounds) { return }
        }
        // Slider capture takes place ahead of the desktop gesture filter and
        // accepts either hand, even when the pointer is restricted to one side.
        if live && !drawing && (input.canUseHUD || hud.held) && !driver.isDown, let rails = railGeometry {
            let change = hud.step(frame.hands.filter { !$0.middleRaised && !$0.surfer && !$0.victory && !$0.raisedPinch(profiles.forHand($0.side)) },time:frame.time,aspect:frame.aspect,rails:rails,
                                  profiles:profiles,primary:input.controllingHand,cursor:input.aimed,
                                  gain:gain,scroll:options.speed,precision:precision)
            if change.cue != cue { cue = change.cue }
            if change.exclusive {
                input.cancel(); targets.clear(); driver.park(); drawPointer?(nil)
                minimizer.cancel(); windowHint = nil
                if let (rail,value) = change.committed {
                    setRail(rail,value)
                    suspendedUntil = now+0.22
                }
                return
            }
        } else if cue != nil { hud.cancel(); cue = nil }
        var current:Point?
        if setupOpen { current = board.pointer ?? Point(0.5,0.5) }
        else if frame.hands.contains(where: { $0.victory || $0.middleGap < 0.49 }), let p = CGEvent(source:nil)?.location, bounds.contains(p) {
            current = Point((p.x-bounds.minX)/max(1,bounds.width-1),(p.y-bounds.minY)/max(1,bounds.height-1))
        }
        if annotating, let inkFocus { current = inkFocus }
        let candidate = frame.hands.filter { $0.pointing || $0.fist || $0.victory || $0.middleGap < 0.5 }.max { $0.scale < $1.scale }
        let side = tracking.side ?? input.controllingHand?.side ?? candidate?.side
        let fit = profiles.forHand(side)
        let magnet:((Point)->AssistedAim)?
        if assist && live && !annotating && cue == nil {
            magnet = { [targets] p in targets.move(p,bounds:bounds,now:now) }
        } else if assist && setupOpen {
            let pad = CGRect(x:0,y:0,width:381,height:149)
            let center = MouseDriver.location(board.center,bounds:pad)
            let disc = CGRect(x:center.x-17,y:center.y-17,width:34,height:34)
            magnet = { [weak self] p in
                self?.practiceMotion.step(p,rect:disc,bounds:pad,at:now) ?? AssistedAim(point:p)
            }
        } else { magnet = nil }
        let wasScrolling = input.scrollingPage
        var state = input.step(frame.hands,time:frame.time,aspect:frame.aspect,tracking:tracking,options:options,
                               profile:fit,gain:gain,hold:hold,precision:precision,current:current,stability:stability,assist:magnet,annotating:annotating)
        if drawing {
            var swipe:Int?
            if case .space(let n) = state.gesture?.action { swipe = n; state.gesture = nil }
            // An acquired cursor or a transient pose label is not a
            // desktop action. Keep the motion history across either.
            if state.gesture?.action != nil || driver.isDown || input.ownsZoom(at:frame.time) {
                scrub = InkPalm()
            }
            let motion = scrub.step(frame.hands,side:tracking.side,time:frame.time,swipe:swipe)
            switch motion {
            case .none: break
            case .clear:
                ink.clear(); stopPen(frame.time)
                input.cancel(); driver.park(); drawPointer?(nil)
                minimizer.cancel(); windowHint = nil
                return
            case .space(let n):
                if !driver.isDown && !input.busy && state.gesture?.action == nil {
                    state.gesture = Feedback("Switch desktop",.space(n))
                }
            }
            if clearProgress != scrub.progress { updateBrush() }
        }
        var caption = state.caption
        if let outcome = minimizer.update(state,pending:input.minimizing,live:live && !driver.isDown) {
            caption = outcome
            if live { windowHint = .result(outcome); hintUntil = now + 0.95 }
        } else if live && input.minimizing {
            if state.beganMinimize || now-lastUI > 1/24.0 { windowHint = .hold(state.progress) }
            hintUntil = -100
        } else if windowHint != nil && now >= hintUntil { windowHint = nil }
        if setupOpen {
            // No mouse, keyboard or scroll output while adjusting settings.
            board.accept(state.cursor)
            if case .lock = state.gesture?.action { input.lock(false); caption = "Lock detected" }
            if case .voice = state.gesture?.action { caption = "Surfer sign detected" }
        } else {
            if case .lock(let value) = state.gesture?.action {
                locked = value; driver.reset(); drawPointer?(nil); refreshIcon()
            }
            if live {
                if annotating && !wasScrolling && state.cursor.phase == .scrolling, let p = state.cursor.position {
                    // Bind the wheel to the window under the last pen tip.
                    driver.park(); _ = driver.apply(.move(p),bounds:bounds,time:now)
                }
                for event in state.cursor.events {
                    if annotating {
                        guard case .rightClick = event else { continue }
                    }
                    if !driver.apply(event,bounds:bounds,time:now) { resetInput(); return }
                }
                if !input.busy && !driver.isDown { driver.park() }
                if state.cursor.phase == .scrolling, let point = state.cursor.position {
                    driver.watchScrollTarget(MouseDriver.location(point,bounds:bounds))
                }
                if let action = state.gesture?.action {
                    switch action {
                    case .voice:
                        caption = startSkydive()
                    case .scroll(let amount):
                        if let point = state.cursor.position {
                            Output.send(.scroll(amount),anchor:MouseDriver.location(point,bounds:bounds))
                        }
                    case .space:
                        spaceChange.sent(at:now)
                        resetInput(keepPreview:true,keepDrawing:true)
                        Output.send(action)
                    case .zoom: Output.send(action)
                    default: break
                    }
                }
                if annotating && state.cursor.phase != .scrolling { drawPointer?(nil) }
                else if !drawing, state.cursor.position == nil, state.gesture?.action == nil, !driver.isDown, let rails = railGeometry,
                   let preview = HUDInput.approach(frame.hands,selected:tracking.side,aspect:frame.aspect,rails:rails,
                                                   profiles:profiles,gain:gain,precision:precision) {
                    drawPointer?(CursorFrame(phase:.aiming,position:preview,aperture:0.02))
                } else { drawPointer?(state.cursor) }
            } else { driver.reset(); drawPointer?(nil) }
        }
        if state.cursor.phase == .scrolling {
            until = -100
        } else if state.cursor.phase == .clicked || state.cursor.phase == .dropped || state.gesture?.action != nil {
            let extended = state.gesture != nil && state.gesture?.title != "Scrolling"
            recent = caption; until = now + (extended ? 0.9 : 0.32)
        }
        if now-lastUI > 1/24.0 {
            lastUI = now
            if setupOpen, let required = tracking.side, !frame.hands.isEmpty,
               !frame.hands.contains(where: { $0.side == required }) {
                caption = "Show your " + required.rawValue + " hand or choose Either"
            }
            let message = now < until ? recent : caption
            if label != message { label = message }
            if phase != state.cursor.phase { phase = state.cursor.phase }
            if progress != state.progress { progress = state.progress }
            if setupOpen {
                hands = state.hand.map { [$0] } ?? frame.hands
                aspect = frame.aspect
            }
        }
    }
}
