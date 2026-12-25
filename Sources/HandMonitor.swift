import SwiftUI

/// Draw exactly the joints the recogniser sees. No video buffer reaches the HUD.
struct HandMonitor:View {
    @ObservedObject var model:Controller
    static let height:CGFloat = 143
    var body:some View {
        let selection = model.tracking.side
        let visible = model.hands
        let seen = visible.contains { selection == nil || $0.side == selection }
        let label = model.locked ? "Locked" : seen ? model.label :
            selection.map { "Show \($0.rawValue) hand" } ?? "Show a hand"
        return ZStack(alignment:.topTrailing) {
            RoundedRectangle(cornerRadius:19,style:.continuous).fill(Color(red:0.045,green:0.085,blue:0.105).opacity(0.91))
            Canvas { c, size in
                for x in stride(from:10.0,to:size.width,by:13) {
                    for y in stride(from:9.0,to:size.height,by:13) {
                        c.fill(Path(ellipseIn:CGRect(x:x,y:y,width:1.4,height:1.4)),with:.color(.white.opacity(0.13)))
                    }
                }
                let scale = min((size.width-14)/model.aspect, size.height-12)
                func xy(_ p:Point) -> CGPoint {
                    CGPoint(x:size.width/2+scale*(p.x-model.aspect/2),y:size.height/2+scale*(0.5-p.y))
                }
                for hand in visible {
                    let active = selection == nil || selection == hand.side
                    let tint = active ? (hand.middleRaised ? amber : mint) : Color.white.opacity(0.32)
                    for chain in Joint.paths {
                        var path = Path()
                        var joined = false
                        for id in chain {
                            guard let p = hand.joints[id] else { joined = false; continue }
                            if joined { path.addLine(to:xy(p)) } else { path.move(to:xy(p)) }
                            joined = true
                        }
                        c.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:1.7,lineCap:.round,lineJoin:.round))
                    }
                    func dot(_ p:Point, _ r:CGFloat) -> Path {
                        let q = xy(p)
                        return Path(ellipseIn:CGRect(x:q.x-r,y:q.y-r,width:r*2,height:r*2))
                    }
                    for (id,p) in hand.joints {
                        let tip = id == .thumb || id == .middle || id == .index
                        c.fill(dot(p,tip ? 2.6 : 1.6),with:.color(active && tip ? .white : tint))
                    }
                    if active {
                        c.stroke(dot(hand.palm,5),with:.color(tint),lineWidth:1.3)
                        c.fill(dot(hand.palm,1.9),with:.color(tint))
                    }
                }
            }.padding(.bottom,23)
            HStack(spacing:6) {
                Circle().fill(seen ? mint : .white.opacity(0.45)).frame(width:6,height:6)
                Text(label).font(.system(size:11,weight:.medium)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.82)
                Spacer()
                if let selection { Text(selection.rawValue.uppercased()).font(.system(size:9,weight:.bold)).tracking(1).foregroundStyle(mint) }
            }.padding(.horizontal,13).padding(.bottom,9).frame(maxHeight:.infinity,alignment:.bottom)
            Button { model.showMonitor = false } label: {
                Image(systemName:"minus").font(.system(size:12,weight:.bold)).foregroundStyle(.white)
                    .frame(width:26,height:26).background(.white.opacity(0.13),in:Circle())
            }.buttonStyle(.plain).padding(6).help("Hide hand preview").accessibilityLabel("Hide hand preview")
        }
        .frame(width:Rails.width,height:Self.height-7)
        .clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(.white.opacity(0.16),lineWidth:1).allowsHitTesting(false))
        .padding(.bottom,7)
    }
}
