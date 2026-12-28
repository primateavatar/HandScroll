import AppKit
import SwiftUI
import ImageIO

enum ShotDisplay {
    case hidden
    case frame(ShotPreview)
    case saving
    case saved(URL)
    case message(String,success:Bool)
}

private struct ShotView: View {
    let state: ShotDisplay
    var thumbnail: NSImage?
    private func pill(_ text:String, _ icon:String, _ color:Color) -> some View {
        HStack(spacing:9) {
            Image(systemName:icon).foregroundStyle(color)
            Text(text).foregroundStyle(.white)
        }
        .font(.system(size:14,weight:.semibold))
        .padding(.vertical,11).padding(.horizontal,17)
        .background(dusk.opacity(0.96),in:Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.24),lineWidth:1))
        .shadow(color:.black.opacity(0.3),radius:8,y:2)
    }

    private func receipt(_ file:URL) -> some View {
        HStack(spacing:14) {
            if let thumbnail {
                Image(nsImage:thumbnail).resizable().scaledToFit()
                    .frame(width:74,height:52)
                    .background(.black.opacity(0.28))
                    .clipShape(RoundedRectangle(cornerRadius:6))
                    .overlay(RoundedRectangle(cornerRadius:6).stroke(.white.opacity(0.24)))
            }
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:6) {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(mint)
                    Text("Screenshot saved").foregroundStyle(.white)
                }.font(.system(size:15,weight:.semibold))
                Text(RegionCapture.label(file.deletingLastPathComponent()))
                    .foregroundStyle(.white.opacity(0.8)).font(.system(size:13))
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth:320,alignment:.leading)
            }
        }
        .padding(12).padding(.trailing,6)
        .background(dusk.opacity(0.97),in:RoundedRectangle(cornerRadius:16))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(.white.opacity(0.2)))
        .shadow(color:.black.opacity(0.32),radius:10,y:3)
    }

    private func selection(_ preview:ShotPreview) -> some View {
        let r = preview.rect
        let ready = preview.stage == .ready || preview.stage == .releaseOther
        let tint = preview.stage == .tracking ? amber : (ready ? mint : sky)
        return ZStack {
            Canvas { ctx,size in
                let centre = CGPoint(x:r.midX,y:r.midY)
                let joined = preview.stage == .joined
                var shade = Path(CGRect(origin:.zero,size:size))
                if !joined { shade.addRect(r) }
                ctx.fill(shade,with:.color(.black.opacity(joined ? 0.20 : 0.40)),style:FillStyle(eoFill:true))
                if joined {
                    let mark = Path(ellipseIn:CGRect(x:centre.x-17,y:centre.y-17,width:34,height:34))
                    ctx.fill(mark,with:.color(dusk.opacity(0.95)))
                    ctx.stroke(mark,with:.color(tint),lineWidth:2.5)
                    ctx.draw(Text("⤢").font(.system(size:21,weight:.bold)).foregroundColor(.white),at:centre)
                    return
                }
                // Keep a level or vertical pull visible until it has area.
                let outline = CGRect(x:r.minX,y:r.minY,width:max(1,r.width),height:max(1,r.height))
                ctx.stroke(Path(outline),with:.color(.black.opacity(0.62)),lineWidth:4)
                ctx.stroke(Path(outline),with:.color(tint),lineWidth:2)
                for sign in [-1.0,1.0] {
                    let x = r.midX+sign*r.width/2
                    let y = r.midY+sign*(preview.leftHigh ? 1 : -1)*r.height/2
                    let circle = Path(ellipseIn:CGRect(x:x-7,y:y-7,width:14,height:14))
                    ctx.fill(circle,with:.color(tint))
                    ctx.stroke(circle,with:.color(dusk),lineWidth:2)
                }
            }
            GeometryReader { geo in
                let joined = preview.stage == .joined
                let top = r.minY > 98 || (r.maxY > geo.size.height-88 && r.midY > geo.size.height/2)
                let icon = joined ? "viewfinder" : (ready ? "camera.fill" : "arrow.up.left.and.arrow.down.right")
                let hintX = min(geo.size.width-130,max(130,r.midX))
                let hintY = r.midY + (r.midY > geo.size.height-104 ? -58 : 58)
                pill(preview.instruction,icon,tint)
                    .position(x:joined ? hintX : geo.size.width/2,y:joined ? hintY : (top ? 64 : geo.size.height-58))
            }
        }
    }
    var body: some View {
        ZStack(alignment:.top) {
            Color.clear
            switch state {
            case .hidden, .saving: EmptyView()
            case .message(let text,let success):
                pill(text,success ? "checkmark.circle.fill" : "info.circle.fill",success ? mint : amber)
                    .padding(.top,52)
            case .saved(let file): receipt(file).padding(.top,52)
            case .frame(let preview): selection(preview)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

// This window never becomes key, intercepts clicks or appears in the saved PNG.
final class ShotOverlay {
    private let panel = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],
                                backing:.buffered,defer:false)
    private let host = NSHostingView(rootView:ShotView(state:.hidden))
    private var timer:Timer?
    init() {
        panel.title = "Fingermouse selection"
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = false
        panel.ignoresMouseEvents = true; panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false; panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        panel.animationBehavior = .none
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        panel.setAccessibilityElement(false)
    }
    func update(_ state:ShotDisplay) {
        timer?.invalidate(); timer = nil
        switch state {
        case .hidden, .saving: panel.orderOut(nil); return
        case .message, .saved:
            timer = .scheduledTimer(withTimeInterval:3.0,repeats:false) { [weak self] _ in self?.update(.hidden) }
        case .frame: break
        }
        guard let screen = NSScreen.screens.first else { return }
        if panel.frame != screen.frame { panel.setFrame(screen.frame,display:true) }
        var thumbnail:NSImage?
        if case .saved(let url) = state, let source = CGImageSourceCreateWithURL(url as CFURL,nil) {
            let settings = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                            kCGImageSourceThumbnailMaxPixelSize:180] as CFDictionary
            if let image = CGImageSourceCreateThumbnailAtIndex(source,0,settings) {
                thumbnail = NSImage(cgImage:image,size:.zero)
            }
        }
        host.rootView = ShotView(state:state,thumbnail:thumbnail)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}
