import SwiftUI

struct BrushHUD:View {
    @ObservedObject var model:Controller
    private let names = ["Lime","Pink","Cyan","White"]
    private let symbols = ["pencil","arrow.up.right","circle","square","cursorarrow"]
    private let tools = ["Freehand","Arrow","Circle","Square","Mouse"]
    private let hints = ["Pinch to draw. Scrub with an open palm to clear.",
                         "Pinch the target, then pull the tail in any direction.",
                         "Pinch the centre, then pull to resize.",
                         "Pinch the centre, then pull to resize.",
                         "Click and drag while keeping your marks visible."]
    private var tint:Color { Color(nsColor:model.brush.tint) }
    private var size:Double { Double(model.brush.width) }
    private var preview:some View {
        ZStack {
            Circle().fill(.white.opacity(0.08)).frame(width:36,height:36)
            Circle().fill(tint).frame(width:size,height:size).shadow(color:tint.opacity(0.6),radius:3)
        }.position(x:22,y:23)
    }
    private var slider:some View {
        let length = 186*(size-2)/30
        return ZStack(alignment:.leading) {
            Capsule().fill(.white.opacity(0.24)).frame(width:186,height:4)
            Capsule().fill(tint).frame(width:length,height:4)
            Circle().fill(tint).overlay(Circle().stroke(.white,lineWidth:1.4))
                .frame(width:17,height:17).offset(x:length-8.5)
        }.frame(width:186,height:40,alignment:.leading)
        .padding(.horizontal,12).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onChanged { value in
            model.setThickness(InkStyle.thickness((value.location.x-12)/186))
        })
        .accessibilityElement(children:.ignore).accessibilityLabel("Line thickness")
        .accessibilityValue("\(model.brush.width) points")
        .accessibilityAdjustableAction { action in model.setThickness(model.brush.width+(action == .increment ? 1 : -1)) }
        .help("Line thickness · pinch and slide").position(x:149,y:23)
    }
    private func action(_ title:String,_ symbol:String,_ tool:InkTool,_ x:Double) -> some View {
        let done = tool == .done
        let sweep = tool == .clear && model.clearProgress > 0
        let cleared = sweep && model.clearProgress >= 1
        return Button { model.inkAction(tool) } label: {
            Label(cleared ? "Cleared" : title,systemImage:cleared ? "checkmark" : (sweep ? "hand.raised.fill" : symbol))
                .font(.system(size:12,weight:.semibold))
                .foregroundStyle(done || cleared ? Color.black : Color.white)
                .frame(width:done ? 102 : 86,height:34)
                .background(done || cleared ? tint : (sweep ? tint.opacity(0.26) : Color.white.opacity(0.1)),in:Capsule())
                .overlay(Capsule().stroke(tint.opacity(sweep ? 0.9 : 0),lineWidth:1))
        }.buttonStyle(.plain).position(x:x,y:103)
    }
    var body:some View {
        ZStack {
            ForEach(InkMode.allCases,id:\.rawValue) { mode in
                let i = mode.rawValue
                let selected = model.inkMode == mode
                Button { model.inkAction(.mode(mode)) } label: {
                    Image(systemName:symbols[i]).font(.system(size:17,weight:.semibold))
                        .foregroundStyle(selected ? Color.black : Color.white)
                        .frame(width:51,height:36)
                        .background(selected ? tint : Color.white.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).position(x:30+60*Double(i),y:145)
                    .accessibilityLabel(tools[i]).accessibilityValue(selected ? "Selected" : "")
                    .help(hints[i])
            }
            preview
            slider
            Text("\(model.brush.width) pt").monospacedDigit().position(x:275,y:23)
            ForEach(0..<4,id:\.self) { i in
                Button { model.inkAction(.color(i)) } label: {
                    Circle().fill(Color(nsColor:InkStyle(color:i).tint)).frame(width:21,height:21)
                        .overlay(Circle().stroke(.white,lineWidth:model.brush.color == i ? 2 : 0).padding(-4))
                        .frame(width:43,height:39).contentShape(Rectangle())
                }.buttonStyle(.plain).position(x:22+44*Double(i),y:63)
                 .accessibilityLabel(names[i]).accessibilityValue(model.brush.color == i ? "Selected" : "")
            }
            Button { model.inkAction(.fade) } label: {
                Label("Fade 5s",systemImage:"timer").frame(width:106,height:32)
                    .foregroundStyle(model.autoFade ? Color.black : Color.white)
                    .background(model.autoFade ? tint : Color.white.opacity(0.1),in:Capsule())
            }.buttonStyle(.plain).position(x:242,y:63)
             .accessibilityValue(model.autoFade ? "On" : "Off").help("Fade marks after five seconds")
            action("Undo","arrow.uturn.backward",.undo,48)
            action("Clear","trash",.clear,140)
            action("Done","checkmark",.done,243)
            if model.clearProgress > 0 {
                Circle().trim(from:0,to:model.clearProgress).stroke(tint,lineWidth:3)
                    .rotationEffect(.degrees(-90)).frame(width:35,height:35).position(x:22,y:23)
            }
            if model.arrowReady {
                Image(systemName:"arrow.up.right").foregroundStyle(tint)
                    .frame(width:42,height:22).background(dusk).position(x:275,y:23)
            }
        }.frame(width:InkTool.width,height:InkTool.height)
        .font(.system(size:12,weight:.semibold)).foregroundStyle(.white)
        .background(dusk.opacity(0.97),in:RoundedRectangle(cornerRadius:20))
        .overlay(RoundedRectangle(cornerRadius:20).strokeBorder(.white.opacity(0.22),lineWidth:1).allowsHitTesting(false))
        .accessibilityElement(children:.contain).accessibilityLabel("Draw mode")
    }
}
