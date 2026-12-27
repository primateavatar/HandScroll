import SwiftUI

private extension Point {
    func onCamera(_ size:CGSize) -> CGPoint { CGPoint(x:x*size.width,y:(1-y)*size.height) }
    func onDisplay(_ size:CGSize) -> CGPoint { CGPoint(x:x*(size.width-1),y:y*(size.height-1)) }
}

// All geometry shares the preview's exact image rectangle. Never crop around
// a detected hand: doing that would move the coordinate system beneath it.
private struct MirrorStage:View {
    @ObservedObject var model:Controller
    let fit:Calibrator
    @State private var drag:(box:ReachBox,handle:Int)?
    var body:some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let image = model.preview {
                    Image(decorative:image,scale:1,orientation:.up).resizable().opacity(0.81)
                }
                Canvas { c,size in paint(&c,size) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { value in
                guard fit.step == .edit else { return }
                if drag == nil {
                    let p = value.startLocation
                    let distances = fit.box.handles.map { q -> Double in
                        let a = q.onCamera(geo.size)
                        return hypot(p.x-a.x,p.y-a.y)
                    }
                    let nearest = distances.indices.min { distances[$0] < distances[$1] }!
                    let q = Point(p.x/geo.size.width,1-p.y/geo.size.height)
                    if distances[nearest] < 30 { drag = (fit.box,nearest) }
                    else if fit.box.local(q).inside { drag = (fit.box,4) }
                }
                guard let drag else { return }
                let delta = Point(value.translation.width/geo.size.width,-value.translation.height/geo.size.height)
                model.adjustBox(drag.box.dragging(drag.handle,delta:delta),dragging:true)
            }.onEnded { value in
                if let drag {
                    let delta = Point(value.translation.width/geo.size.width,-value.translation.height/geo.size.height)
                    model.adjustBox(drag.box.dragging(drag.handle,delta:delta))
                }
                drag = nil
            })
        }
        .clipShape(RoundedRectangle(cornerRadius:22,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:22,style:.continuous).strokeBorder(.white.opacity(0.19)))
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Mirrored camera. " + fit.step.guide)
    }

    private func paint(_ c:inout GraphicsContext,_ size:CGSize) {
        let box = fit.box, editing = fit.step == .edit, tracing = fit.step == .trace
        func locate(_ p:Point) -> CGPoint { p.onCamera(size) }
        func circle(_ p:Point,_ radius:Double) -> Path {
            let at = locate(p)
            return Path(ellipseIn:CGRect(x:at.x-radius,y:at.y-radius,width:2*radius,height:2*radius))
        }
        func line(_ ps:[Point],closed:Bool = false) -> Path {
            var path = Path()
            if let first = ps.first {
                path.move(to:locate(first))
                for p in ps.dropFirst() { path.addLine(to:locate(p)) }
                if closed { path.closeSubpath() }
            }
            return path
        }
        func ring(_ p:Point,_ r:Double,_ amount:Double,_ color:Color) {
            let q = locate(p)
            c.fill(circle(p,r),with:.color(color.opacity(0.18)))
            c.stroke(circle(p,r),with:.color(.black.opacity(0.48)),lineWidth:5)
            c.stroke(circle(p,r),with:.color(color.opacity(0.75)),lineWidth:2)
            var path = Path()
            path.addArc(center:q,radius:r,startAngle:.degrees(-90),endAngle:.degrees(-90+360*amount),clockwise:false)
            c.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:5,lineCap:.round))
        }
        if editing || tracing {
            let outline = line(box.corners,closed:true)
            var outside = Path(CGRect(origin:.zero,size:size))
            outside.addPath(outline)
            c.fill(outside,with:.color(dusk.opacity(0.50)),style:FillStyle(eoFill:true))
            c.fill(outline,with:.color(mint.opacity(0.09)))
            for n in 1...3 {
                let u = Double(n)/4
                for pair in [[Point(0,u),Point(1,u)],[Point(u,0),Point(u,1)]] {
                    c.stroke(line(pair.map(box.camera)),with:.color(.white.opacity(n == 2 ? 0.63 : 0.32)),
                             style:StrokeStyle(lineWidth:1,dash:n == 2 ? [5,4] : []))
                }
            }
            c.stroke(outline,with:.color(.black.opacity(0.45)),lineWidth:4)
            c.stroke(outline,with:.color(mint.opacity(tracing ? 0.52 : 1)),lineWidth:2)
            if editing {
                for (i,p) in box.handles.enumerated() {
                    let focused = i == (drag?.handle ?? fit.held ?? fit.hover)
                    let color = focused ? amber : mint
                    let r:Double = i == 4 ? 16 : 12
                    c.fill(circle(p,r),with:.color(dusk.opacity(0.9)))
                    c.stroke(circle(p,r),with:.color(color),lineWidth:2.5)
                    if i != 4 { c.fill(circle(p,4),with:.color(color)) }
                    else {
                        let icon = Image(systemName:"arrow.up.and.down.and.arrow.left.and.right")
                        c.draw(Text(icon).font(.system(size:14,weight:.bold)).foregroundColor(.white),at:locate(p))
                    }
                    if focused { ring(p,r+6,i == 0 ? fit.progress : 0,amber) }
                }
            } else {
                let trace = fit.trace, color = trace.retry ? amber : mint
                for i in 0..<4 {
                    let corners = box.corners
                    if i < trace.side {
                        c.stroke(line([corners[i],corners[(i+1)%4]]),with:.color(mint),lineWidth:4.5)
                    }
                    c.fill(circle(corners[i],5),with:.color(mint))
                }
                let begin = box.camera(trace.start), end = box.camera(trace.end)
                c.stroke(line([begin,end]),with:.color(color),style:StrokeStyle(lineWidth:3,dash:[5,5]))
                c.stroke(line([begin,begin.toward(end,trace.coverage)]),with:.color(color),lineWidth:5)
                c.stroke(line(trace.trail.map(box.camera)),with:.color(.white.opacity(0.88)),lineWidth:1.8)
                let target = box.camera(trace.target)
                ring(target,20,0,color)
                c.fill(circle(target,4),with:.color(color))
            }
        } else if fit.step == .squeeze {
            ring(fit.result.center,34,fit.progress,mint)
        }
        if let p = fit.raw {
            if fit.step == .rest || fit.step == .center { ring(p,26,fit.progress,mint) }
            c.fill(circle(p,10),with:.color(.black.opacity(0.62)))
            c.fill(circle(p,6.5),with:.color(.white))
            c.stroke(circle(p,11),with:.color(.white.opacity(0.75)),lineWidth:1.1)
        }
    }
}

private struct AimGrid:View {
    let session:Calibrator
    let size:CGSize
    var body:some View {
        let radius = session.radius
        let points = session.result.targets ?? []
        ZStack {
            ForEach(points.indices,id:\.self) { i in
                let selected = i == session.check
                let complete = i < session.check
                ZStack {
                    if selected {
                        Circle().fill(mint.opacity(0.13))
                        Circle().stroke(mint.opacity(0.5),lineWidth:2)
                        Circle().trim(from:0,to:session.progress)
                            .stroke(mint,style:StrokeStyle(lineWidth:5,lineCap:.round)).rotationEffect(.degrees(-90))
                        Circle().stroke(mint.opacity(0.82),lineWidth:1.5).frame(width:19,height:19)
                        Circle().fill(mint).frame(width:4,height:4)
                    } else if complete {
                        Image(systemName:"checkmark.circle.fill").font(.system(size:18)).foregroundStyle(mint.opacity(0.68))
                    } else {
                        Circle().stroke(.white.opacity(0.22),lineWidth:1.5).frame(width:12,height:12)
                    }
                }
                .frame(width:radius*2,height:radius*2)
                .position(points[i].onDisplay(size))
            }
            if let dot = session.indicator {
                Circle().fill(.white)
                    .frame(width:14,height:14).overlay(Circle().stroke(dusk,lineWidth:2))
                    .shadow(color:mint.opacity(0.85),radius:6)
                    .position(dot.onDisplay(size))
            }
        }
    }
}

struct ReachGuide:View {
    @ObservedObject var model:Controller
    var body:some View {
        GeometryReader { geo in
            if let session = model.calibrator {
                let size = geo.size
                ZStack {
                    LinearGradient(colors:[Color(red:0.052,green:0.100,blue:0.132),Color(red:0.018,green:0.036,blue:0.056)],
                                   startPoint:.topLeading,endPoint:.bottomTrailing)
                    RadialGradient(colors:[mint.opacity(0.075),.clear],center:.center,startRadius:4,endRadius:size.width*0.52)
                    if session.step == .steady { steady(session) }
                    else if session.step == .verify { verification(session,size) }
                    else { setup(session,size) }
                }
                .frame(width:size.width,height:size.height)
                .foregroundStyle(.white).environment(\.colorScheme,.dark).tint(mint)
            }
        }.ignoresSafeArea()
    }
    private func steady(_ session:Calibrator) -> some View {
        VStack(spacing:22) {
            HStack(spacing:8) {
                Image(systemName:"lock.fill")
                Text("Desktop control paused")
            }.font(.system(size:12)).foregroundStyle(.secondary)
            Spacer()
            Text(model.calibrationSide.uppercased() + "    /    2.5 SECONDS")
                .tracking(1.5).font(.system(size:11,weight:.semibold)).foregroundStyle(mint)
            Text(session.step.title).font(.system(size:32,weight:.semibold,design:.rounded))
            Text(session.step.guide).font(.system(size:16)).multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.82)).frame(maxWidth:430)
            ZStack {
                Circle().fill(mint.opacity(0.06))
                Circle().stroke(mint.opacity(0.25),lineWidth:3)
                Circle().trim(from:0,to:session.progress).stroke(mint,style:StrokeStyle(lineWidth:5,lineCap:.round))
                    .rotationEffect(.degrees(-90))
                Image(systemName:"scope").font(.system(size:44,weight:.light)).foregroundStyle(mint)
            }.frame(width:144,height:144).padding(.vertical,6)
            Text(session.hint).font(.system(size:15,weight:.medium)).foregroundStyle(mint)
            Text("Hold anywhere comfortable. The ring stays still while Fingermouse measures movement.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:410)
            Spacer()
            HStack(spacing:16) {
                Button("Cancel") { model.cancelCalibration() }
                if !session.quick { Button("Save reach only") { model.keepReach() } }
            }.buttonStyle(.bordered).controlSize(.large)
        }.padding(.vertical,46)
    }
    private func verification(_ session:Calibrator,_ size:CGSize) -> some View {
        ZStack {
            VStack(spacing:8) {
                Text("ACCURACY    /    \(session.check+1) OF 9")
                    .tracking(1.8).font(.system(size:11,weight:.bold)).foregroundStyle(mint)
                Text("Hold the dot in the ring").font(.system(size:25,weight:.semibold,design:.rounded))
                Text("Keep your thumb and index apart. No click needed.")
                    .font(.system(size:14)).foregroundStyle(.white.opacity(0.78))
            }.position(x:size.width/2,y:size.height*0.27)
            VStack(spacing:14) {
                Text(session.hint).font(.system(size:14,weight:.medium)).foregroundStyle(mint)
                HStack(spacing:22) {
                    Button("Edit box") { model.editBox() }
                    Button("Cancel") { model.cancelCalibration() }
                }.buttonStyle(.bordered).controlSize(.large)
            }.position(x:size.width/2,y:size.height*0.74)
            AimGrid(session:session,size:size).allowsHitTesting(false)
        }
    }
    private func setup(_ session:Calibrator,_ size:CGSize) -> some View {
        let compact = size.height < 780
        let height = max(170,min((size.width-88)/model.aspect,size.height-(compact ? 246 : 288)))
        let stage = height*model.aspect
        return VStack(spacing:compact ? 9 : 14) {
            HStack(spacing:9) {
                Image(systemName:"scope").foregroundStyle(mint)
                Text("Fingermouse").fontWeight(.semibold)
                Text(" / ").foregroundStyle(.tertiary)
                Text(model.calibrationSide).foregroundStyle(.secondary)
                Image(systemName:"video.fill").font(.caption).foregroundStyle(mint).padding(.leading,9)
                Text("Mirrored").font(.system(size:12)).foregroundStyle(.secondary)
                Spacer()
                Image(systemName:"lock.fill").font(.caption)
                Text("Desktop control paused").font(.system(size:12)).foregroundStyle(.secondary)
            }.font(.system(size:15))
            Spacer(minLength:0)
            VStack(spacing:6) {
                HStack(spacing:6) {
                    ForEach(0..<6,id:\.self) { i in
                        Capsule().fill(i <= session.step.rawValue ? mint : .white.opacity(0.18)).frame(width:26,height:3)
                    }
                }.padding(.bottom,3)
                Text(session.step.title).font(.system(size:compact ? 25 : 30,weight:.semibold,design:.rounded))
                Text(session.step.guide).font(.system(size:14)).foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            }
            MirrorStage(model:model,fit:session).frame(width:stage,height:height)
            HStack(spacing:12) {
                if session.step == .trace {
                    Text("LAP \(session.trace.lap) / 2     \(session.trace.name.uppercased())")
                        .tracking(1.1).font(.system(size:11,weight:.semibold))
                    HStack(spacing:3) {
                        ForEach(0..<8,id:\.self) { i in
                            Capsule().fill(.white.opacity(0.2)).frame(width:14,height:4)
                                .overlay(alignment:.leading) {
                                    Capsule().fill(mint).frame(width:14*min(1,max(0,session.trace.progress*8-Double(i))))
                                }
                        }
                    }
                }
                Text(session.hint).font(.system(size:14,weight:.medium))
                    .foregroundStyle(session.trace.retry ? amber : mint)
            }.frame(height:22)
            Spacer(minLength:0)
            footer(session).frame(height:40)
        }.padding(.horizontal,34).padding(.top,compact ? 32 : 44).padding(.bottom,compact ? 16 : 24)
    }
    private func footer(_ session:Calibrator) -> some View {
        HStack(spacing:16) {
            Button("Cancel") { model.cancelCalibration() }.buttonStyle(.plain)
            if session.step == .edit {
                Button("Reset box") { model.recenterBox() }
                Spacer()
                Image(systemName:"rotate.left").foregroundStyle(.secondary)
                Text("Tilt").fontWeight(.medium)
                TiltControl(angle:session.box.angle) { degrees in
                    var new = session.box; new.angle = degrees; model.adjustBox(new)
                }
                Text(String(format:"%.0f°",session.box.angle)).monospacedDigit().frame(width:38)
                Spacer()
                Button { model.startTrace() } label: {
                    HStack(spacing:8) { Text("Start trace"); Image(systemName:"arrow.right") }
                        .font(.system(size:14,weight:.semibold)).foregroundStyle(dusk)
                        .padding(.horizontal,19).padding(.vertical,10).background(mint,in:Capsule())
                }.buttonStyle(.plain)
            } else {
                if session.step == .trace || session.step == .squeeze {
                    Button("Edit box") { model.editBox() }
                }
                Spacer()
                if session.step == .trace { Button("Retry edge") { model.retryEdge() } }
                Button("Restart") { model.calibrate() }
            }
        }.buttonStyle(.bordered).controlSize(.large)
    }
}

private struct TiltControl:View {
    let angle:Double
    let change:(Double) -> Void
    var body:some View {
        let offset = angle*2.5
        ZStack {
            Capsule().fill(.white.opacity(0.22)).frame(width:160,height:4)
            Capsule().fill(mint).frame(width:abs(offset),height:4).offset(x:offset/2)
            Capsule().fill(.white.opacity(0.80)).frame(width:1.5,height:12)
            Circle().fill(mint).frame(width:16,height:16)
                .overlay(Circle().stroke(.white.opacity(0.8))).offset(x:offset)
        }
        .frame(width:180,height:32).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0,coordinateSpace:.local).onChanged { value in
            let degrees = ((value.location.x-90)/2.5).rounded()
            change(min(32,max(-32,degrees)))
        })
        .accessibilityElement(children:.ignore).accessibilityLabel("Box tilt")
        .accessibilityValue(String(format:"%.0f degrees",angle))
        .accessibilityAdjustableAction { d in change(angle+(d == .increment ? 1 : -1)) }
    }
}
