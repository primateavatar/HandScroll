import AppKit
import QuartzCore

extension InkStyle {
    var tint:NSColor {
        let c = Self.palette[color]
        return NSColor(srgbRed:CGFloat(c>>16)/255,green:CGFloat((c>>8)&255)/255,blue:CGFloat(c&255)/255,alpha:1)
    }
}
private extension Point { var cg:CGPoint { CGPoint(x:x,y:y) } }

extension InkStroke {
    func path() -> CGPath {
        let path = CGMutablePath()
        let a = points[0], b = points.last!
        path.move(to:a.cg)
        switch shape {
        case .arrow:
            let length = a.distance(b)
            let axis = (b-a)*(min(length*0.39,max(21,Double(style.width)*3.1))/length)
            let wing = Point(-axis.y,axis.x)*0.62
            path.addLine(to:b.cg)
            path.move(to:(b-axis+wing).cg)
            path.addLine(to:b.cg)
            path.addLine(to:(b-axis-wing).cg)
        case .circle(let p,let r):
            path.addEllipse(in:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
        case .square(let p,let r):
            path.addRect(CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
        case .free:
            for i in 1..<points.count {
                let u = points[i-1], v = points[i]
                path.addQuadCurve(to:u.toward(v,0.5).cg,control:u.cg)
            }
            path.addLine(to:b.cg)
        }
        return path
    }
    func paint(_ ctx:CGContext, opacity:Double) {
        let color = style.tint, w = Double(style.width)
        let line = path()
        ctx.saveGState()
        ctx.setLineJoin(.round); ctx.setLineCap(.round)
        ctx.setAlpha(opacity)
        if opacity < 1 { ctx.beginTransparencyLayer(auxiliaryInfo:nil) }
        // A dark outer keyline preserves contrast on light documents. Build the
        // haze around an opaque centre so the slider controls the actual mark.
        func pass(_ tint:NSColor,_ width:Double,_ alpha:Double) {
            let c = tint.withAlphaComponent(alpha).cgColor
            if points.count == 1 && shape == .free {
                let p = points[0]
                ctx.setFillColor(c)
                ctx.fillEllipse(in:CGRect(x:p.x-width/2,y:p.y-width/2,width:width,height:width))
            } else {
                ctx.setStrokeColor(c); ctx.setLineWidth(width); ctx.addPath(line); ctx.strokePath()
            }
        }
        pass(color,w*2.15+3,0.10); pass(color,w*1.55+2,0.17)
        pass(.black,w+2,0.34); pass(color,w,1)
        if w >= 5 && shape == .free {
            // Stable speckles, independent of the frame rate and repaint count.
            ctx.setFillColor(color.withAlphaComponent(0.34).cgColor)
            for (i,p) in points.enumerated() {
                for k in 0..<3 {
                    let n = Double(i*3+k), angle = n*2.39996
                    let r = (0.65+0.55*abs(sin(n*53.7)))*w, d = 0.7+0.055*w
                    ctx.fillEllipse(in:CGRect(x:p.x+cos(angle)*r,y:p.y+sin(angle)*r,width:d,height:d))
                }
            }
        }
        if opacity < 1 { ctx.endTransparencyLayer() }
        ctx.restoreGState()
    }
}

private final class InkView:NSView {
    override var isFlipped:Bool { true }
    var board:InkBoard?
    var tools = CGRect.zero
    private var cached:[InkStroke] = []
    private var paper:NSImage?
    func invalidatePaper() { paper = nil; cached.removeAll() }
    private func paintFinished(_ board:InkBoard,_ ctx:CGContext) {
        let now = CACurrentMediaTime()
        if board.fade {
            for s in board.strokes { s.paint(ctx,opacity:s.opacity(at:now,fade:true)) }
            return
        }
        // Reuse the finished layer when only a pen tip or a new stroke moves.
        guard !board.strokes.isEmpty else { invalidatePaper(); return }
        if paper == nil || paper?.size != bounds.size || cached.count != board.strokes.count ||
            cached.last?.finished != board.strokes.last?.finished {
            cached = board.strokes
            let completed = cached
            paper = NSImage(size:bounds.size,flipped:true) { _ in
                guard let c = NSGraphicsContext.current?.cgContext else { return false }
                for s in completed { s.paint(c,opacity:1) }
                return true
            }
        }
        paper?.draw(in:bounds,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let board,let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirtyRect)
        ctx.saveGState()
        ctx.addRect(bounds); ctx.addRect(tools); ctx.clip(using:.evenOdd)
        paintFinished(board,ctx)
        board.active?.paint(ctx,opacity:1)
        ctx.restoreGState()
        if let p = board.tip {
            let over = tools.contains(p.cg)
            let d = over ? 10.0 : Double(board.style.width)
            let tip = CGRect(x:p.x-d/2,y:p.y-d/2,width:d,height:d)
            ctx.setFillColor(board.style.tint.withAlphaComponent(over ? 0.65 : 0.83).cgColor)
            ctx.fillEllipse(in:tip)
            let ring = tip.insetBy(dx:-3,dy:-3)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.88).cgColor)
            ctx.setLineWidth(3.7); ctx.strokeEllipse(in:ring)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.4); ctx.strokeEllipse(in:ring)
        }
    }
}

final class InkOverlay {
    private let panel = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private let view = InkView()
    private var timer:Timer?
    init() {
        panel.title = "Fingermouse ink"
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.level = .popUpMenu; panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        panel.contentView = view
        panel.setAccessibilityElement(false)
    }
    func update(_ board:InkBoard?,_ tools:CGRect) {
        guard let board, let display = NSScreen.screens.first else {
            timer?.invalidate(); timer = nil; panel.orderOut(nil)
            view.board = nil; view.invalidatePaper(); return
        }
        if panel.frame != display.frame { panel.setFrame(display.frame,display:true) }
        view.board = board; view.tools = tools; view.needsDisplay = true
        if !panel.isVisible { panel.orderFrontRegardless() }
        if board.fade && timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval:1/20.0,repeats:true) { [weak self] _ in
                guard let view = self?.view,let board = view.board, !board.strokes.isEmpty else { return }
                let t = CACurrentMediaTime()
                guard board.strokes[0].opacity(at:t,fade:true) < 1 else { return }
                board.expire(t); view.needsDisplay = true
            }
        } else if !board.fade { timer?.invalidate(); timer = nil }
    }
}
