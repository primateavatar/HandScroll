// Compose the Finder installation view with the website's Anton face and chrome hand.
import AppKit
import CoreText

let base = URL(fileURLWithPath:CommandLine.arguments[1])
let out = URL(fileURLWithPath:CommandLine.arguments[2])
let hand = NSImage(contentsOf:base.appendingPathComponent("surfer-f9d327cb8c.webp"))!
CTFontManagerRegisterFontsForURL(base.appendingPathComponent("anton.ttf") as CFURL,.process,nil)
func rgb(_ n:Int,_ alpha:CGFloat = 1)->NSColor{
    NSColor(srgbRed:CGFloat(n>>16)/255,green:CGFloat(n>>8&255)/255,blue:CGFloat(n&255)/255,alpha:alpha)
}
let black=rgb(0x0d0e0d),lime=rgb(0xd6ff48),violet=rgb(0xb89bfe),pink=rgb(0xff7abb)
let width=640,height=392
for zoom in [1,2] {
    let bmp=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width*zoom,pixelsHigh:height*zoom,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bmp.size=NSSize(width:width,height:height)
    NSGraphicsContext.saveGraphicsState()
    let context=NSGraphicsContext(bitmapImageRep:bmp)!
    NSGraphicsContext.current=context
    context.imageInterpolation = .high
    let cg=context.cgContext
    cg.translateBy(x:0,y:CGFloat(height));cg.scaleBy(x:1,y:-1)
    NSGraphicsContext.current=NSGraphicsContext(cgContext:cg,flipped:true)
    func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:NSColor){
        color.setFill();NSRect(x:x,y:y,width:w,height:h).fill()
    }
    @discardableResult func label(_ s:String,_ x:CGFloat,_ y:CGFloat,_ font:NSFont,_ color:NSColor,_ spacing:CGFloat=0,center:Bool=false)->CGFloat{
        let attr=NSAttributedString(string:s,attributes:[.font:font,.foregroundColor:color,.kern:spacing])
        let w=attr.size().width
        attr.draw(at:NSPoint(x:center ? x-w/2:x,y:y));return w
    }
    func sparkle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:NSColor) {
        cg.saveGState();cg.translateBy(x:x,y:y);cg.rotate(by:0.14)
        cg.move(to:CGPoint(x:0,y:-r))
        for _ in 0..<4 {
            cg.addQuadCurve(to:CGPoint(x:r,y:0),control:CGPoint(x:r*0.07,y:-r*0.07))
            cg.rotate(by:.pi/2)
        }
        cg.setFillColor(color.cgColor);cg.fillPath();cg.restoreGState()
    }
    rect(0,0,640,392,black)
    cg.saveGState()
    cg.clip(to:CGRect(x:350,y:0,width:290,height:168))
    for i in 0..<30 {
        let x=CGFloat(i)*7+366
        cg.setStrokeColor(rgb(0xb797ff,0.65).cgColor);cg.setLineWidth(1.3)
        cg.move(to:CGPoint(x:x+140,y:-5))
        cg.addCurve(to:CGPoint(x:x,y:177),control1:CGPoint(x:x-70,y:63),control2:CGPoint(x:x+220,y:150))
        cg.strokePath()
    }
    hand.draw(in:NSRect(x:421,y:10,width:212,height:212),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    cg.restoreGState()
    sparkle(418,49,15,pink);sparkle(607,131,18,lime);sparkle(399,37,6,.white)
    let brand=NSFont.systemFont(ofSize:20,weight:.bold)
    let w=label("Fingermouse",31,19,brand,.white,-0.7)
    label(".app",31+w,19,brand,lime,-0.7)
    let title=NSFont(name:"Anton-Regular",size:43) ?? NSFont(name:"Anton",size:43)!
    label("GIVE YOUR MOUSE",30,48,title,.white,0.2)
    label("THE FINGER.",30,98,title,lime,0.2)
    rect(0,168,640,174,violet)
    let arrow=NSBezierPath()
    for (i,p) in [(0,0),(85,0),(71,-14),(84,-27),(124,10),(84,47),(71,34),(85,20),(0,20)].enumerated() {
        let pt=NSPoint(x:p.0+258,y:p.1+232)
        if i==0{arrow.move(to:pt)}else{arrow.line(to:pt)}
    }
    arrow.close();arrow.lineWidth=2.5;arrow.lineJoinStyle = .round
    cg.saveGState();cg.translateBy(x:0,y:4);black.set();arrow.fill();arrow.stroke();cg.restoreGState()
    lime.setFill();arrow.fill();black.setStroke();arrow.stroke()
    label("Drag the app into Applications to install.",320,356,.systemFont(ofSize:16,weight:.semibold),.white,-0.25,center:true)
    NSGraphicsContext.restoreGraphicsState()
    try bmp.representation(using:.tiff,properties:[.compressionMethod:NSBitmapImageRep.TIFFCompression.lzw.rawValue])!.write(to:out.appendingPathComponent("layout\(zoom).tiff"))
    if zoom==1 {try bmp.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent("preview.png"))}
}
