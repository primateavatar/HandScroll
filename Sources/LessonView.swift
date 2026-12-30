import SwiftUI

private let citrus = Color(red:0.85,green:1,blue:0.29)
private let lilac = Color(red:0.72,green:0.59,blue:1)
private let candy = Color(red:1,green:0.48,blue:0.71)

private extension Lesson {
    var copy:(title:String,detail:String,art:String) {
        switch self {
        case .welcome: return ("Meet your mouse.","Choose your control hand. Try each gesture here before it controls your Mac.","aim")
        case .aim: return ("Move the cursor","Make an L with your thumb and index finger. Hold still, then move your whole fist sideways.","aim")
        case .click: return ("Give it a click","Start with the L. Tap your thumb and index together, then release to light up the heart.","click")
        case .calibrate: return ("Find your reach","Keep your elbow comfortable. Fit the box to your reach, trace the edges and follow the dots.","aim")
        case .scroll: return ("Scroll the page","Make a peace sign. Move your hand up or down to scroll the sample page.","scroll")
        case .drag: return ("Drag and drop","Make the L. Pinch and hold to grab the star. Move it, then open your pinch to drop it.","click")
        case .minimise: return ("Bye, window.","Raise just your middle finger for \(MinimizeHold.durationLabel). Only the practice window will shrink.","minimise")
        case .doubleClick: return ("Double-click","Make the L and pinch twice quickly. Open your fingers a little between taps.","click")
        case .rightClick: return ("Open a menu","Aim with the L. Pinch and keep your fingertips together as you lift the other three fingers.","click")
        case .swipe: return ("Switch desktops","Open your palm. Swipe it briskly to the left or right to change the sample desktop.","swipe")
        case .voice: return ("Talk to Skydive","Extend your thumb and little finger. Hold for half a second to toggle voice. The mic stays off here.","voice")
        case .screenshot: return ("Frame a screenshot","Pinch with both hands. Touch the pinches together, pull diagonally apart and release. No file is saved here.","click")
        case .zoom: return ("Zoom","Start with hands apart. Pinch with both hands and move them apart or together.","click")
        case .lock: return ("Lock the mouse","Hold both open palms still for one second. In live mode, repeat to unlock.","lock")
        case .finish,.done: return ("You’re ready.","Make an L to start aiming. Use the menu bar icon for settings or to practise again.","scroll")
        }
    }
    var color:Color {
        switch self {
        case .minimise,.drag,.rightClick: return candy
        case .scroll,.screenshot,.zoom,.calibrate,.doubleClick: return lilac
        default: return citrus
        }
    }
}

private struct HandCard:View {
    let task:Lesson
    let left:Bool
    private static let images = Dictionary(uniqueKeysWithValues:["aim","click","scroll","minimise","voice"].compactMap { key -> (String,NSImage)? in
        guard let url = Bundle.main.url(forResource:key,withExtension:"webp"), let image = NSImage(contentsOf:url) else { return nil }
        return (key,image)
    })
    @ViewBuilder private var hand:some View {
        if let image = Self.images[task.copy.art] {
            Image(nsImage:image).resizable().interpolation(.high).scaledToFit()
        } else {
            Image(systemName:"hand.raised.fill").resizable().scaledToFit()
                .foregroundStyle(.linearGradient(colors:[.white,.gray,.white],startPoint:.topLeading,endPoint:.bottomTrailing))
                .padding(20)
        }
    }
    var body:some View {
        ZStack {
            Circle().fill(task.color).frame(width:178,height:178)
            Ellipse().stroke(.white.opacity(0.76),lineWidth:1.3).frame(width:265,height:86).rotationEffect(.degrees(-25))
            if [.screenshot,.zoom,.lock].contains(task) {
                HStack(spacing:-28) {
                    hand.frame(width:144,height:178)
                    hand.frame(width:144,height:178).scaleEffect(x:-1,y:1)
                }.offset(y:20)
            } else {
                hand.frame(width:246,height:244).scaleEffect(x:left ? 1 : -1,y:1).offset(y:12)
            }
            Image(systemName:task == .swipe ? "arrow.left.and.right" : (task == .scroll ? "arrow.up.and.down" : "sparkle"))
                .font(.system(size:24,weight:.bold)).offset(x:-96,y:-84)
        }.frame(width:260,height:248).clipped().accessibilityHidden(true)
    }
}

private struct SampleWindow:View {
    let task:Lesson
    let state:LessonFeedback
    private var completed:Bool { state.checked }
    private var pointing:Bool { [.aim,.click,.drag,.rightClick,.doubleClick].contains(task) }
    private var p:Point { state.point ?? Calibration.mid }
    private var icon:String {
        switch task {
        case .click: return completed ? "heart.fill" : "heart"
        case .doubleClick: return completed ? "folder.fill" : "folder"
        case .voice: return completed ? "waveform" : "mic.slash"
        case .lock: return completed ? "lock.fill" : "lock.open"
        case .rightClick: return completed ? "list.bullet.rectangle.fill" : "cursorarrow.click"
        case .swipe: return "rectangle.on.rectangle"
        case .zoom: return "plus.magnifyingglass"
        case .screenshot: return "viewfinder"
        default: return "star.fill"
        }
    }
    private var page:some View {
        VStack(spacing:10) {
            ForEach(0..<6,id:\.self) { i in
                HStack(spacing:12) {
                    RoundedRectangle(cornerRadius:8).fill([candy,lilac,citrus][i%3]).frame(width:39,height:35)
                    VStack(alignment:.leading,spacing:6) {
                        Capsule().fill(.white.opacity(0.77)).frame(width:132,height:6)
                        Capsule().fill(.white.opacity(0.3)).frame(width:84,height:6)
                    }
                }
            }
        }.offset(y:state.scroll*80).frame(height:134).clipped()
    }
    @ViewBuilder private var content:some View {
        if task == .scroll { page }
        else if task == .minimise {
            VStack(spacing:8) {
                Image(systemName:"arrow.down.right.and.arrow.up.left").font(.system(size:28,weight:.semibold))
                Text("Minimise me").font(.system(size:17,weight:.bold))
            }.foregroundStyle(task.color)
        } else if task == .screenshot, let r = state.selection {
            Rectangle().fill(lilac.opacity(0.22)).overlay(Rectangle().stroke(lilac,lineWidth:2))
                .frame(width:max(6,r.width/1200*216),height:max(6,r.height/760*134))
                .offset(x:(r.midX/1200-0.5)*216,y:(r.midY/760-0.5)*134)
        } else if task != .aim {
            Image(systemName:icon).font(.system(size:task == .drag ? 24 : 38,weight:.semibold))
                .foregroundStyle(completed ? citrus : task.color)
                .scaleEffect(task == .zoom && completed ? 1.65 : 1)
                .offset(x:task == .drag ? (p.x-0.5)*184 : 0,y:task == .drag ? (p.y-0.5)*100 : 0)
        }
    }
    var body:some View {
        ZStack(alignment:.bottom) {
            if task == .minimise { Capsule().fill(.white.opacity(0.27)).frame(width:110,height:6) }
            VStack(spacing:0) {
                HStack(spacing:5) {
                    ForEach([candy,lilac,citrus].indices,id:\.self) { i in
                        Circle().fill([candy,lilac,citrus][i]).frame(width:7,height:7)
                    }
                    Spacer()
                    Capsule().fill(.black.opacity(0.32)).frame(width:106,height:8)
                    Spacer().frame(width:39)
                }.padding(.horizontal,12).frame(height:25).background(.white.opacity(0.11))
                ZStack {
                    if task == .aim {
                        Canvas { ctx,size in
                            for x in stride(from:12,to:Int(size.width),by:15) {
                                for y in stride(from:8,to:Int(size.height),by:15) {
                                    ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:2,height:2)),with:.color(.white.opacity(0.23)))
                                }
                            }
                        }
                    }
                    content
                    if pointing {
                        ZStack {
                            Circle().fill(citrus.opacity(0.22)).overlay(Circle().stroke(citrus,lineWidth:1.5))
                            Image(systemName:"cursorarrow").font(.system(size:17,weight:.medium)).offset(x:4,y:6)
                        }.frame(width:30,height:30).opacity(state.point == nil ? 0.46 : 1)
                            .offset(x:(p.x-0.5)*184,y:(p.y-0.5)*100)
                    }
                }.frame(width:216,height:134).clipped()
            }.frame(width:216,height:159).background(Color(white:0.15))
                .clipShape(RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).stroke(.white.opacity(0.24)))
                .shadow(color:.black.opacity(0.32),radius:8,y:6)
                .scaleEffect(completed && task == .minimise ? 0.12 : 1,anchor:.bottom)
                .offset(x:completed && task == .swipe ? 290 : 0,y:-13)
                .animation(.easeInOut(duration:0.38),value:completed)
        }.frame(width:260,height:190).clipped().accessibilityHidden(true)
    }
}

struct LessonView:View {
    @ObservedObject var model:Controller
    private var task:Lesson { model.lesson }
    private var steps:[Lesson] { model.course.filter { ![.welcome,.finish,.done].contains($0) } }
    private var completed:Bool { model.feedback.checked }
    private var intro:Bool { task == .welcome }
    private var final:Bool { task == .finish || task == .done }
    private var actionTitle:String {
        if intro { return "Start practice" }
        if task == .calibrate { return "Calibrate my hand" }
        return "Start using Fingermouse"
    }
    private var header:some View {
        HStack(spacing:10) {
            Image(systemName:"cursorarrow.rays").font(.system(size:18,weight:.bold)).foregroundStyle(citrus)
            Text("Fingermouse").font(.system(size:18,weight:.bold))
            Spacer()
            if let i = steps.firstIndex(of:task) {
                Text("\(i+1) / \(steps.count)").font(.system(size:13,weight:.semibold)).monospacedDigit()
            }
            Button { model.toggleSettings() } label: {
                Image(systemName:"gearshape").frame(width:30,height:30).background(.white.opacity(0.08),in:Circle())
            }.buttonStyle(.plain).help("Settings").accessibilityLabel("Settings")
        }
    }
    private var stage:some View {
        HStack(spacing:12) {
            if !task.interactive { Spacer() }
            HandCard(task:task,left:model.tracking.side != .right)
            if task.interactive {
                VStack(spacing:0) {
                    SampleWindow(task:task,state:model.feedback)
                    if task == .screenshot {
                        Button("One hand? Open Settings") { model.toggleSettings() }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                            .help("Turn off Two-hand screenshot to omit this lesson")
                    }
                }
            }
            if !task.interactive {
                VStack(alignment:.leading,spacing:18) {
                    if intro {
                        Text("Control hand").font(.system(size:16,weight:.semibold))
                        HandPicker(model:model).controlSize(.large).frame(width:266)
                        Text("Gestures check off as you go.").font(.system(size:13)).foregroundStyle(.secondary)
                    } else if final {
                        ForEach(["Aim and click","Personal calibration","Gesture practice"],id:\.self) { line in
                            Label(line,systemImage:"checkmark.circle.fill").foregroundStyle(citrus)
                        }
                    } else {
                        ForEach(["Fit the box","Trace two laps","Aim at nine dots"],id:\.self) { line in
                            Label(line,systemImage:"scope").foregroundStyle(lilac)
                        }
                    }
                }.font(.system(size:17,weight:.medium)).frame(width:270,alignment:.leading)
                Spacer()
            }
        }.frame(width:656,height:248)
            .background(LinearGradient(colors:[task.color.opacity(0.14),.white.opacity(0.025)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius:20))
            .overlay(RoundedRectangle(cornerRadius:20).stroke(.white.opacity(0.09)))
    }
    private var footer:some View {
        let displayed = task
        return HStack(spacing:14) {
            if !intro {
                Button { model.previousLesson() } label: {
                    Label("Back",systemImage:"chevron.left").frame(height:36)
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            } else if model.profile != nil {
                Button("Use saved setup") { model.useDesktop() }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Spacer()
            if task.interactive {
                HStack(spacing:8) {
                    if completed { Image(systemName:"checkmark.circle.fill") }
                    else if model.feedback.progress > 0 {
                        Circle().trim(from:0,to:model.feedback.progress).stroke(citrus,lineWidth:3).rotationEffect(.degrees(-90)).frame(width:15,height:15)
                    }
                    Text(completed ? "Got it!" : (model.feedback.hint.isEmpty ? "Try the gesture" : model.feedback.hint))
                }.font(.system(size:16,weight:.semibold)).foregroundStyle(citrus).accessibilityAddTraits(.updatesFrequently)
                Spacer()
                Text("Practice only").font(.system(size:12)).foregroundStyle(.secondary)
            } else {
                Button { model.startLesson(displayed) } label: {
                    HStack(spacing:9) { Text(actionTitle); Image(systemName:"arrow.right") }
                        .font(.system(size:16,weight:.bold)).padding(.horizontal,22).frame(height:44)
                        .background(citrus,in:Capsule()).foregroundStyle(.black)
                }.buttonStyle(.plain)
            }
        }.frame(height:46)
    }
    private var card:some View {
        VStack(spacing:0) {
            header.frame(height:30)
            HStack(spacing:5) {
                ForEach(steps,id:\.self) { step in
                    let done = final || (steps.firstIndex(of:step) ?? 0) < (steps.firstIndex(of:task) ?? 0) || (step == task && completed)
                    Capsule().fill(done ? citrus : (step == task ? .white : .white.opacity(0.13))).frame(height:4)
                }
            }.padding(.vertical,14).accessibilityHidden(true)
            Text(task.copy.title).font(.system(size:32,weight:.bold)).tracking(-0.8)
            Text(task.copy.detail).font(.system(size:17)).lineSpacing(2).foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center).frame(width:606,height:52)
            Spacer()
            stage.id(task)
            Spacer()
            footer
        }.padding(.horizontal,32).padding(.vertical,21).frame(width:720,height:510)
            .background(Color(white:0.073),in:RoundedRectangle(cornerRadius:26))
            .overlay(RoundedRectangle(cornerRadius:26).strokeBorder(.white.opacity(0.2)))
            .foregroundStyle(.white).environment(\.colorScheme,.dark)
    }
    var body:some View {
        GeometryReader { geo in
            card.scaleEffect(min(geo.size.width/720,geo.size.height/510))
                .position(x:geo.size.width/2,y:geo.size.height/2)
        }
    }
}
