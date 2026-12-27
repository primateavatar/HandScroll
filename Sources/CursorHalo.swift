import AppKit
import SwiftUI

let mint = Color(red:0.46,green:0.96,blue:0.80)
let amber = Color(red:1,green:0.76,blue:0.34)
let sky = Color(red:0.44,green:0.83,blue:1)
let dusk = Color(red:0.055,green:0.083,blue:0.11)

struct Marble: View {
    var phase: CursorPhase = .aiming
    var aperture: Double = 1
    var progress: Double = 0
    var diameter: CGFloat = 44
    var target = true
    var onTarget = false
    private var squeezed:Bool { phase == .pinching || phase == .dragging }
    private var pulse:Bool { phase == .clicked || phase == .dropped }
    var color: Color { squeezed ? amber : (phase == .scrolling || onTarget ? sky : mint) }
    var body: some View {
        let d = diameter * (squeezed ? 0.57 : (pulse ? 0.92 : 0.65 + 0.35*aperture))
        ZStack {
            if onTarget {
                ForEach(0..<4,id:\.self) { i in
                    Capsule().fill(.white).frame(width:2.2,height:6)
                        .shadow(color:.black.opacity(0.8),radius:1)
                        .offset(y:-(d/2+5)).rotationEffect(.degrees(Double(i)*90))
                }
            }
            if pulse { Circle().stroke(color.opacity(0.62),lineWidth:1.5).frame(width:d*1.26,height:d*1.26) }
            Circle()
                .fill(RadialGradient(colors:[color.opacity(0.07),color.opacity(0.20),color.opacity(0.64)],
                                     center:.center,startRadius:d*0.14,endRadius:d*0.51))
                .overlay(Circle().stroke(.black.opacity(0.32),lineWidth:3))
                .overlay(Circle().stroke(LinearGradient(colors:[.white,color.opacity(0.9),.white.opacity(0.78)],
                                                      startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1.5))
                .overlay {
                    Ellipse().fill(LinearGradient(colors:[.white.opacity(0.92),.white.opacity(0.04)],
                                                  startPoint:.top,endPoint:.bottom))
                        .frame(width:d*0.46,height:d*0.22).rotationEffect(.degrees(-23)).offset(x:-d*0.12,y:-d*0.26)
                }
                .overlay {
                    Ellipse().fill(color.opacity(0.6)).frame(width:d*0.37,height:d*0.07)
                        .rotationEffect(.degrees(-17)).offset(x:d*0.11,y:d*0.37).blur(radius:0.85)
                }
                .frame(width:d,height:d)
                .shadow(color:.black.opacity(0.36),radius:3,y:1)
            if phase == .pinching || phase == .dragging {
                Circle().trim(from:0,to:phase == .dragging ? 1 : progress)
                    .stroke(amber,style:StrokeStyle(lineWidth:2.7,lineCap:.round))
                    .frame(width:d+10,height:d+10).rotationEffect(.degrees(-90))
            }
            if phase == .scrolling {
                Image(systemName:"arrow.up.and.down").font(.system(size:diameter*0.38,weight:.bold)).foregroundStyle(.white)
                    .shadow(color:.black,radius:1.4)
            } else if target {
                Circle().fill(.white).frame(width:4,height:4).overlay(Circle().stroke(.black.opacity(0.72),lineWidth:1.3))
            }
        }
        .frame(width:diameter*1.5,height:diameter*1.5)
        .allowsHitTesting(false)
    }
}

// The marble is transparent to hit-testing. Its centre coincides with the
// macOS pointer's actual hot spot, including during an anchored scroll.
final class CursorHalo {
    private let panel:NSPanel
    private let host = NSHostingView(rootView:Marble())
    private var afterglow = 0.0
    private var previous: (CursorPhase,Int,Int,Bool)?
    init() {
        panel = NSPanel(contentRect:NSRect(x:0,y:0,width:72,height:72),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        panel.title = "Fingermouse marble"
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = false
        panel.ignoresMouseEvents = true; panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false; panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        host.sizingOptions = []
        panel.contentView = host
        panel.setAccessibilityElement(false)
    }
    func hide() { afterglow = 0; if panel.isVisible { panel.orderOut(nil) } }
    func update(_ frame:CursorFrame) {
        let now = CACurrentMediaTime()
        guard let pos = frame.position else { if now > afterglow { hide() }; return }
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let p = MouseDriver.location(pos,bounds:bounds)
        panel.setFrameOrigin(NSPoint(x:p.x-36,y:bounds.maxY-p.y-36))
        let key = (frame.phase,Int(frame.aperture*14),Int(frame.progress*20),frame.onTarget)
        if previous == nil || previous! != key {
            host.rootView = Marble(phase:frame.phase,aperture:frame.aperture,progress:frame.progress,onTarget:frame.onTarget)
            previous = key
        }
        if frame.phase == .clicked || frame.phase == .dropped { afterglow = now+0.14 }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}
