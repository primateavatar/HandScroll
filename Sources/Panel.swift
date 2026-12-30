import AppKit
import SwiftUI

private struct PracticePad: View {
    let board: PracticeBoard
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:14).fill(dusk)
            Canvas { context, size in
                func location(_ p:Point) -> CGPoint { CGPoint(x:p.x*size.width,y:p.y*size.height) }
                func disc(_ p:Point,_ r:CGFloat) -> Path {
                    let q = location(p)
                    return Path(ellipseIn:CGRect(x:q.x-r,y:q.y-r,width:2*r,height:2*r))
                }
                var link = Path()
                link.move(to:location(Point(0.25,0.5)))
                link.addLine(to:location(Point(0.75,0.5)))
                context.stroke(link,with:.color(.white.opacity(0.24)),style:StrokeStyle(lineWidth:1.4,dash:[3,5]))
                context.fill(disc(board.goal,26),with:.color(dusk))
                context.stroke(disc(board.goal,26),with:.color(mint.opacity(0.82)),style:StrokeStyle(lineWidth:2.0,dash:[5,4]))
                context.fill(disc(board.center,25),with:.color(board.offset == nil ? mint : Color.orange))
                context.draw(Text("✦").font(.system(size:20,weight:.medium)).foregroundColor(dusk),at:location(board.center))
            }
            GeometryReader { geo in
                if let p = board.pointer {
                    Marble(phase:board.phase,aperture:board.aperture,diameter:30,onTarget:board.onTarget)
                        .position(x:p.x*geo.size.width,y:p.y*geo.size.height)
                }
            }
            VStack {
                HStack {
                    Text("PRACTICE").foregroundStyle(mint)
                    Spacer()
                    Text("\(board.clicks) clicks    \(board.drops) drops").foregroundStyle(.white.opacity(0.82))
                }.font(.system(size:10,weight:.semibold,design:.monospaced))
                Spacer()
                Text(board.message).font(.system(size:12,weight:.medium)).foregroundStyle(.white)
            }.padding(12)
        }.frame(height:148).clipShape(RoundedRectangle(cornerRadius:14))
    }
}

private struct Frost: NSViewRepresentable {
    func makeNSView(context:Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named:.vibrantDark)
        return view
    }
    func updateNSView(_ nsView:NSVisualEffectView, context:Context) {}
}

private extension View {
    func glass(_ radius:CGFloat) -> some View {
        self.background {
            ZStack {
                Frost()
                LinearGradient(colors:[Color(red:0.11,green:0.165,blue:0.193).opacity(0.8),dusk.opacity(0.86)],
                               startPoint:.topLeading,endPoint:.bottomTrailing)
            }
        }.clipShape(RoundedRectangle(cornerRadius:radius,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).strokeBorder(.white.opacity(0.18),lineWidth:1).allowsHitTesting(false))
        .environment(\.colorScheme,.dark).tint(mint)
    }
}

private struct Tool: View {
    let symbol:String
    let name:String
    var color:Color = .white
    var size:CGFloat = 30
    let run:()->Void
    @State private var hover = false
    var body: some View {
        Button(action:run) {
            Image(systemName:symbol).font(.system(size:14,weight:.semibold))
                .frame(width:size,height:size).foregroundStyle(color)
                .background(.white.opacity(hover ? 0.17 : 0.045),in:Circle())
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(name).accessibilityLabel(name)
         .onHover { hover = $0 }
    }
}

private struct Guide: View {
    var dual:Bool
    var voice:Bool
    var shots:Bool
    var minimize:Bool
    var middleTap:Bool
    var body: some View {
        VStack(spacing:8) {
            row("circle.dotted","Aim","Make an L and steer with your fist")
            row("hand.raised","Park","Curl your index with thumb out, then re-aim")
            row("hand.tap","Click","Squeeze and release")
            row("cursorarrow.click.2","Double-click","Pinch and release twice quickly")
            row("hand.draw","Drag","Wait for the full ring, move, then release")
            row("cursorarrow.click","Right-click","Pinch thumb to index with the other 3 up")
            row("doc.on.doc","Copy","End a drag that way, then choose Copy")
            if middleTap { row("hand.tap","Menu","Or aim and tap thumb to middle finger") }
            row("arrow.up.and.down","Scroll","Move a peace sign up or down. Flick to glide.")
            row("stop.circle","Stop glide","Return to the L or show an open palm")
            row("rectangle.on.rectangle","Desktops","Swipe an open palm sideways")
            if minimize { row("minus.circle","Minimise","Raise just your middle finger for \(MinimizeHold.durationLabel)") }
            if dual { row("plus.magnifyingglass","Zoom","Start apart, pinch and spread or close") }
            if shots { row("viewfinder","Screenshot","Touch pinches, frame opposite corners, release both") }
            if voice { row("waveform","Skydive","Surfer sign for 0.5s to start or stop voice") }
        }
    }
    private func row(_ icon:String, _ name:String, _ action:String) -> some View {
        HStack(spacing:7) {
            Image(systemName:icon).foregroundStyle(mint).frame(width:18)
            Text(name).fontWeight(.medium).frame(width:76,alignment:.leading)
            Text(action).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.86)
            Spacer(minLength:0)
        }.font(.system(size:12))
    }
}

private enum Selection:String,CaseIterable { case either = "Either", left = "Left", right = "Right", both = "Both" }

struct HandPicker: View {
    @ObservedObject var model:Controller
    private var choice:Binding<Selection> {
        Binding {
            if model.tracking.mode == .both { return .both }
            switch model.tracking.side { case .left: return .left; case .right: return .right; case nil: return .either }
        } set: { value in
            model.selectHand(Tracking(mode:value == .both ? .both : .one,
                                      side:value == .left ? .left : (value == .right ? .right : nil)))
        }
    }
    var body:some View {
        Picker("Control hand",selection:choice) {
            ForEach(Selection.allCases,id:\.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().pickerStyle(.segmented)
    }
}

// Only displayed for the single outstanding requirement. A normal launch
// with calibration goes straight from a camera warm-up to the small HUD.
struct LaunchCard:View {
    static let width:CGFloat = 304
    @ObservedObject var model:Controller
    var body:some View {
        let step = model.nextStep
        let locating = step == .accessibility && model.askedAX
        let waiting = step == .warmingUp || step == .waitingForCamera
        return VStack(alignment:.leading,spacing:12) {
            HStack(spacing:9) {
                Marble(diameter:23,target:false).frame(width:26,height:26)
                Text("Fingermouse").font(.system(size:17,weight:.semibold))
                Spacer()
                if waiting { ProgressView().controlSize(.small).accessibilityLabel(step.detail) }
                else { Tool(symbol:"gearshape",name:"Settings",size:27) { model.toggleSettings() } }
            }
            if step != .warmingUp {
                Text(locating ? "Already on? Add this copy of Fingermouse to Accessibility." : step.detail)
                    .font(.system(size:13)).foregroundStyle(.white.opacity(0.86))
                    .lineSpacing(1.5).fixedSize(horizontal:false,vertical:true)
            }
            if step == .calibrate { HandPicker(model:model).controlSize(.large) }
            if let button = step.button {
                let title = locating ? "Show app in Finder" : button
                Button { model.performStep(step) } label: {
                    Text(title).font(.system(size:14,weight:.semibold))
                        .foregroundStyle(dusk).frame(maxWidth:.infinity,minHeight:36)
                        .background(mint,in:RoundedRectangle(cornerRadius:11))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(title)
            }
        }
        .padding(16).frame(width:Self.width,alignment:.leading)
        .fixedSize(horizontal:false,vertical:true).glass(20)
        .background(GeometryReader { g in
            Color.clear.onChange(of:g.size.height,initial:true) { _,_ in model.resize?() }
        })
    }
}

enum SupportPage:String {
    case feedback, updates
    func open() {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        if let address = URL(string:"https://fingermouse.app/support.html#\(rawValue)/mac/\(version)") {
            NSWorkspace.shared.open(address)
        }
    }
}

struct Panel: View {
    @AppStorage("manualUpdatesOnly") private var manualUpdates = false
    @ObservedObject var model: Controller
    @State private var tab = 0
    @State private var contentHeight:CGFloat = 300
    private var previewLabel:String {
        guard model.label == "Ready" else { return model.label }
        return model.tracking.side.map { "Show your " + $0.rawValue + " hand" } ?? "Show a hand"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:9) {
                Marble(diameter:23,target:false).frame(width:26,height:26)
                Text("Fingermouse").font(.system(size:17,weight:.semibold))
                Spacer()
                Menu {
                    Button("Open Screenshots Folder") { model.openShots() }
                    Button("Gesture walkthrough…") { model.replayLessons() }
                    Button("Energy use…") {
                        let alert = NSAlert()
                        alert.messageText = "Fingermouse energy use"
                        alert.informativeText = model.power.summary
                        alert.addButton(withTitle:"Done")
                        alert.runModal()
                    }
                    Button("Send feedback…") { SupportPage.feedback.open() }
                    Button("Check for updates…") { AppUpdates.shared.check() }
                    Toggle("Automatic updates",isOn:Binding(get:{ !manualUpdates }, set:{ value in
                        if value != AppUpdates.shared.automatic { AppUpdates.shared.toggle() }
                    }))
                } label: {
                    Image(systemName:"questionmark.circle").font(.system(size:17))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                 .accessibilityLabel("Feedback and updates").help("Feedback and updates")
                Button { model.toggleSettings() } label: {
                    Text("Done").fontWeight(.semibold).foregroundStyle(dusk)
                        .padding(.horizontal,18).padding(.vertical,7).background(mint,in:Capsule())
                }.buttonStyle(.plain).keyboardShortcut(.defaultAction)
            }
            Picker("Settings",selection:$tab) {
                Text("Controls").tag(0)
                Text("Gestures").tag(1)
                Text("Practice").tag(2)
            }.pickerStyle(.segmented).controlSize(.large).labelsHidden()
            ScrollView(.vertical) {
                Group {
                    if tab == 0 { controls }
                    else if tab == 1 { gestures }
                    else {
                        VStack(spacing:12) {
                            PracticePad(board:model.board)
                            Text(model.paused ? "Camera paused" : previewLabel)
                                .fontWeight(.semibold).foregroundStyle(mint)
                            Guide(dual:model.tracking.mode == .both,voice:model.options.voice,shots:model.options.screenshotsEnabled,
                                  minimize:model.options.minimizeEnabled,middleTap:model.options.rightClickEnabled)
                        }
                    }
                }
                .frame(width:380,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                .background(GeometryReader { g in
                    Color.clear.onChange(of:g.size.height,initial:true) { _,h in contentHeight = ceil(h)+2 }
                })
            }.frame(width:380,height:min(contentHeight,max(90,model.setupHeight-192)))
             .scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack(spacing:14) {
                if model.ready {
                    Button(model.locked ? "Unlock" : "Lock") { model.toggleLock() }
                    Button("Pause") { model.togglePause() }
                }
                Spacer()
                Button("Quit Fingermouse") { NSApp.terminate(nil) }
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(19).frame(width:418).fixedSize(horizontal:false,vertical:true).glass(23)
        .background(GeometryReader { g in
            Color.clear.onChange(of:g.size.height,initial:true) { _,_ in model.resize?() }
        })
    }

    private var aimControls:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Stabilisation").fontWeight(.medium)
                Spacer()
                Picker("Stabilisation",selection:$model.stability) {
                    ForEach(Stability.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width:210)
            }
            if model.profile != nil {
                HStack(spacing:8) {
                    Image(systemName:"waveform.path").foregroundStyle(mint)
                    Text(model.profile?.steadiness == nil ? "Using reach estimate" : "Personal motion saved")
                        .font(.system(size:12)).foregroundStyle(.secondary)
                    Spacer()
                    Button(model.profile?.steadiness == nil ? "Learn steady aim" : "Relearn steady aim") {
                        model.learnAim()
                    }.buttonStyle(.bordered).tint(mint).disabled(!model.ready)
                        .help("Hold your usual aim for 2.5 seconds. Your reach and speed stay the same.")
                }
            }
            HStack(spacing:9) {
                Toggle("Target assist",isOn:$model.assist).toggleStyle(.switch).controlSize(.small)
                    .help("Slow near a small button. When the ring turns blue, pinch to hold your aim and click.")
                Spacer()
            }
        }
    }

    private var controls:some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Text("Control hand").fontWeight(.medium)
                Spacer()
                HandPicker(model:model).frame(width:254)
            }
            HStack {
                Text("Calibration").fontWeight(.medium)
                Spacer()
                Button { model.calibrate() } label: {
                    Text(model.profile == nil ? "Calibrate" : "Recalibrate").fontWeight(.semibold)
                        .padding(.horizontal,12).padding(.vertical,8)
                        .foregroundStyle(mint).background(mint.opacity(0.11),in:Capsule())
                }.buttonStyle(.plain).disabled(!model.ready)
            }
            Divider()
            HStack {
                Text("Sensitivity").frame(width:84,alignment:.leading)
                Slider(value:$model.gain,in:0.7...1.8,step:0.1).accessibilityLabel("Pointer sensitivity")
                Text(String(format:"%.1f×",model.gain)).monospacedDigit().frame(width:43)
            }
            aimControls
            Toggle("Show hand preview",isOn:$model.showMonitor).toggleStyle(.switch).controlSize(.small)
        }
    }
    private var gestures:some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Text("Drag delay").frame(width:88,alignment:.leading)
                Slider(value:$model.hold,in:0.20...0.55,step:0.05).accessibilityLabel("Drag delay")
                Text(String(format:"%.2fs",model.hold)).monospacedDigit().frame(width:48)
            }
            HStack {
                Text("Scroll speed").frame(width:88,alignment:.leading)
                Slider(value:$model.options.speed,in:0.4...2.2,step:0.1).accessibilityLabel("Scroll speed")
                Text(String(format:"%.1f×",model.options.speed)).monospacedDigit().frame(width:48)
            }
            Toggle("Precision near the centre",isOn:$model.precision)
            Toggle("Middle tap to right-click",isOn:$model.options.rightClickEnabled)
            Toggle("Reverse scrolling",isOn:$model.options.invertScroll)
                .help("Move a peace sign to scroll. Flick for momentum. Return to an L to stop.")
            Toggle("Open palm swipe to switch desktops",isOn:$model.options.spaces)
            Toggle("Reverse desktop swipe",isOn:$model.options.invertSpaces).disabled(!model.options.spaces)
            Toggle("Pinch zoom",isOn:$model.options.zoom)
            Toggle("Slide middle pinch sideways to zoom",isOn:$model.options.horizontalZoom).disabled(!model.options.zoom)
            HStack {
                Toggle("Two-hand screenshot",isOn:$model.options.screenshotsEnabled)
                    .help("Touch both pinches, pull to opposite corners, then open both to save.")
                Spacer()
                if model.options.screenshotsEnabled {
                    if model.captureAllowed {
                        Button("Open folder") { model.openShots() }
                    } else {
                        Button("Allow screenshots") { model.allowScreenshots() }
                    }
                }
            }
            Toggle("Surfer sign to start or stop Skydive voice",isOn:$model.options.voice)
                .help("Hold your thumb and little finger out for half a second. Either side of your hand can face the camera.")
            Toggle("Middle finger to minimise window   ·   \(MinimizeHold.durationLabel)",isOn:$model.options.minimizeEnabled)
                .help("Raise only your middle finger. Lower it before the countdown ends to cancel.")
            Text(model.options.screenshotsEnabled ? "Touch pinches, then pull to opposite corners. Release both to save in \(RegionCapture.label(RegionCapture.folder))." : "Choose Both to zoom with two pinches or hold both palms open to lock and unlock.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if model.options.voice {
                Label(model.skydive ? "Skydive open" : "Skydive closed",systemImage:"waveform")
                    .font(.caption).foregroundStyle(model.skydive ? mint : amber)
            }
        }.toggleStyle(.switch).controlSize(.small)
    }
}
