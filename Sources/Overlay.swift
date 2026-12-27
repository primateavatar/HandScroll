import SwiftUI

// The two thin tracks are the HUD. No app name, status bar or settings
// panel remains on the desktop. Each accepts normal drags and hand input.
private struct SpeedTrack:View {
    @ObservedObject var model:Controller
    let rail:Rail
    @State private var hover = false
    private var cue:RailCue? { model.cue?.rail == rail ? model.cue : nil }
    private var value:Double { model.railValue(rail) }
    private var fraction:Double { cue?.grabbed == true ? cue!.fraction : rail.fraction(value) }
    private var accent:Color { cue?.grabbed == true ? amber : (rail == .pointer ? mint : sky) }
    private var title:String { rail == .pointer ? "Pointer speed" : "Scroll speed" }
    var body:some View {
        ZStack(alignment:.leading) {
            Capsule().fill(Color.black.opacity(hover || cue != nil ? 0.78 : 0.48))
                .overlay(Capsule().strokeBorder(.white.opacity(0.17),lineWidth:0.8))
                .frame(width:208,height:29)
            Image(systemName:rail == .pointer ? "cursorarrow" : "arrow.up.and.down")
                .font(.system(size:13,weight:.semibold)).foregroundStyle(accent)
                .frame(width:33)
            ZStack(alignment:.leading) {
                Capsule().fill(.white.opacity(0.33)).frame(width:Rails.travel,height:3)
                Capsule().fill(accent).frame(width:Rails.travel*fraction,height:3)
                Circle().fill(accent)
                    .overlay(Circle().stroke(.white.opacity(0.88),lineWidth:1))
                    .frame(width:cue?.grabbed == true ? 15 : 11,height:cue?.grabbed == true ? 15 : 11)
                    .shadow(color:.black.opacity(0.48),radius:2)
                    .offset(x:Rails.travel*fraction-(cue?.grabbed == true ? 7.5 : 5.5))
                if let cue {
                    Circle().stroke(accent,lineWidth:1.8).frame(width:23,height:23)
                        .offset(x:Rails.travel*cue.fraction-11.5)
                }
            }.offset(x:Rails.start)
            Text(String(format:"%.1f×",value)).font(.system(size:11.5,weight:.semibold)).monospacedDigit()
                .frame(width:41).foregroundStyle(.white).offset(x:166)
        }
        .frame(width:208,height:34)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0,coordinateSpace:.local).onChanged { event in
            model.setRail(rail,rail.value((event.location.x-Rails.start)/Rails.travel))
        })
        .onHover { hover = $0 }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(title).accessibilityValue(String(format:"%.1f×",value))
        .accessibilityAdjustableAction { d in
            model.setRail(rail,rail.value(rail.fraction(value + (d == .increment ? 0.1 : -0.1))))
        }
        .help(title + "  ·  Aim, pinch and slide with either hand")
    }
}

// Temporarily reuse the pointer track so the HUD never grows or steals focus.
private struct MinimizeIndicator:View {
    let hint:Controller.WindowHint
    var body:some View {
        HStack(spacing:8) {
            switch hint {
            case .hold(let fraction):
                ZStack {
                    Circle().stroke(.white.opacity(0.2),lineWidth:2)
                    Circle().trim(from:0,to:fraction).stroke(mint,style:StrokeStyle(lineWidth:2,lineCap:.round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName:"minus").font(.system(size:10,weight:.bold))
                }.frame(width:17,height:17).foregroundStyle(mint)
                Text("Hold to minimise")
                Spacer(minLength:0)
                Text(String(format:"%.1fs",ceil((1-fraction)*MinimizeHold.duration*10)/10))
                    .monospacedDigit().foregroundStyle(mint)
            case .result(let text):
                Image(systemName:text == "Minimised" ? "checkmark.circle.fill" : "info.circle.fill")
                    .foregroundStyle(text == "Minimised" ? mint : amber)
                Text(text)
            }
        }.font(.system(size:12,weight:.semibold)).foregroundStyle(.white)
         .padding(.horizontal,12).frame(width:208,height:29)
         .background(.black.opacity(0.84),in:Capsule())
         .overlay(Capsule().strokeBorder(.white.opacity(0.2),lineWidth:0.8))
         .accessibilityElement(children:.combine)
    }
}

struct CompactHUD:View {
    @ObservedObject var model:Controller
    @State private var hover = false
    @State private var confirmStart = true
    private var symbol:String {
        if model.locked { return "lock.open.fill" }
        if model.needsSetup || model.problem != nil { return "exclamationmark" }
        return model.paused ? "play.fill" : "pause.fill"
    }
    var body:some View {
        if model.drawing {
            BrushHUD(model:model)
        } else {
            VStack(alignment:.trailing,spacing:0) {
                if model.showMonitor { HandMonitor(model:model) }
                HStack(spacing:4) {
                    Button { model.startDrawing() } label: {
                        VStack(spacing:4) {
                            Image(systemName:"pencil.tip").font(.system(size:18,weight:.semibold))
                            Text("Draw").font(.system(size:11,weight:.semibold))
                        }.foregroundStyle(mint).frame(width:48,height:64)
                         .background(dusk.opacity(0.92),in:RoundedRectangle(cornerRadius:17))
                    }.buttonStyle(.plain).disabled(!model.live)
                     .help("Pinch to draw · hold a line for an arrow · open your palm to clear")
                    controls
                }
            }.accessibilityElement(children:.contain).accessibilityLabel("Fingermouse " + model.status)
        }
    }
    private var controls:some View {
        ZStack {
            ForEach(Rail.allCases,id:\.rawValue) { rail in
                if rail == .pointer, let hint = model.windowHint, model.live, model.cue == nil {
                    MinimizeIndicator(hint:hint).position(x:104,y:rail.y)
                } else if rail == .pointer && confirmStart && model.live && model.cue == nil && !hover {
                    Label("Mouse on",systemImage:"checkmark.circle.fill")
                        .font(.system(size:12.5,weight:.semibold)).foregroundStyle(mint)
                        .frame(width:208,height:29).background(.black.opacity(0.83),in:Capsule())
                        .position(x:104,y:rail.y)
                } else {
                    SpeedTrack(model:model,rail:rail).position(x:104,y:rail.y)
                }
            }
            Button {
                if model.locked { model.toggleLock() }
                else if model.needsSetup || model.problem != nil { model.toggleSettings() }
                else { model.togglePause() }
            } label: {
                Image(systemName:symbol).font(.system(size:12,weight:.bold))
                    .foregroundStyle(model.live ? Color.white : amber).frame(width:30,height:30)
                    .background(.black.opacity(0.62),in:Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.2),lineWidth:0.8))
            }.buttonStyle(.plain).position(x:231,y:17)
            .accessibilityLabel(model.locked ? "Unlock" : model.needsSetup ? "Enable access" : model.paused ? "Resume camera" : "Pause camera")
            .help(model.status)
            Button { model.toggleSettings() } label: {
                Image(systemName:"gearshape.fill").font(.system(size:13,weight:.semibold))
                    .foregroundStyle(.white).frame(width:30,height:30)
                    .background(.black.opacity(0.62),in:Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.2),lineWidth:0.8))
                    .overlay {
                        if model.progress > 0 && model.phase != .dragging && model.windowHint == nil {
                            Circle().trim(from:0,to:model.progress).stroke(mint,lineWidth:2).rotationEffect(.degrees(-90))
                        }
                    }
            }.buttonStyle(.plain).position(x:231,y:53).accessibilityLabel("Settings").help("Settings and calibration")
            if !model.showMonitor && model.windowHint == nil && (!confirmStart || hover || !model.live) {
                Button { model.showMonitor = true } label: {
                    Image(systemName:"hand.raised.fill").font(.system(size:13,weight:.medium))
                        .foregroundStyle(mint).frame(width:27,height:27)
                        .background(dusk,in:Circle())
                }.buttonStyle(.plain).position(x:16,y:17)
                    .help("Show hand preview").accessibilityLabel("Show hand preview")
            }
        }.frame(width:Rails.width,height:Rails.height)
         .opacity(hover || model.cue != nil || model.windowHint != nil || !model.live || confirmStart ? 1 : 0.78)
         .task(id:model.live) {
             confirmStart = model.live
             guard model.live else { return }
             do { try await Task.sleep(for:.seconds(2)) } catch { return }
             withAnimation(.easeOut(duration:0.18)) { confirmStart = false }
         }
         .onHover { hover = $0 }
         .animation(.easeInOut(duration:0.16),value:hover)
    }
}
