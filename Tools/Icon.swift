import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Vector artwork rendered directly into each Finder and Dock size.
let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let space = CGColorSpace(name:CGColorSpace.sRGB)!
func color(_ rgb:UInt32,_ alpha:Double = 1.0) -> CGColor {
    CGColor(colorSpace:space,components:[Double(rgb>>16)/255, Double((rgb>>8)&255)/255,Double(rgb&255)/255,alpha])!
}
func ramp(_ colors:[CGColor]) -> CGGradient {
    CGGradient(colorsSpace:space,colors:colors as CFArray,locations:nil)!
}
func paint(_ scale:Int, _ retina:Bool) {
    let n = scale*(retina ? 2 : 1)
    let c = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x:Double(n)/1024,y:Double(n)/1024)
    c.translateBy(x:0,y:1024)
    c.scaleBy(x:1,y:-1)
    c.setLineCap(.round);c.setLineJoin(.round)
    let plate = CGPath(roundedRect:CGRect(x:100,y:100,width:824,height:824),cornerWidth:188,cornerHeight:188,transform:nil)
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-10),blur:23,color:color(0x000f1d,0.35))
    c.setFillColor(color(0x10243a));c.addPath(plate);c.fillPath()
    c.restoreGState()
    c.addPath(plate);c.clip()
    c.drawLinearGradient(ramp([color(0x17435a),color(0x071a32),color(0x071328)]),start:CGPoint(x:210,y:112),end:CGPoint(x:710,y:895),options:[.drawsAfterEndLocation,.drawsBeforeStartLocation])
    let p = CGPoint(x:437,y:431)
    c.drawRadialGradient(ramp([color(0x19ffd0,0.61),color(0x01c9c4,0.12),color(0x00ccb2,0)]),startCenter:p,startRadius:0,endCenter:p,endRadius:420,options:[])
    c.setStrokeColor(color(0xcdfafa,0.28));c.setLineWidth(10);c.addPath(plate);c.strokePath()
    c.saveGState()
    c.setShadow(offset:.zero,blur:21,color:color(0x2cf4c9,0.52))
    c.setLineWidth(n > 32 ? 42 : 52)
    c.setStrokeColor(color(0x52f1c8))
    c.strokeEllipse(in:CGRect(x:p.x-193,y:p.y-193,width:386,height:386))
    if n>32 {
        c.setStrokeColor(color(0x6efde3,0.92));c.setLineWidth(22)
        for (x,y) in [(1.0,0.0),(-1.0,0.0),(0.0,-1.0),(0.0,1.0)] {
            c.move(to:CGPoint(x:p.x+228*x,y:p.y+228*y))
            c.addLine(to:CGPoint(x:p.x+255*x,y:p.y+255*y));c.strokePath()
        }
    }
    c.restoreGState()
    let arrow = CGMutablePath()
    arrow.move(to:CGPoint(x:425,y:399))
    arrow.addQuadCurve(to:CGPoint(x:448,y:390),control:CGPoint(x:419,y:377))
    arrow.addLine(to:CGPoint(x:826,y:582))
    arrow.addQuadCurve(to:CGPoint(x:821,y:612),control:CGPoint(x:850,y:601))
    arrow.addLine(to:CGPoint(x:675,y:635))
    arrow.addLine(to:CGPoint(x:767,y:767))
    arrow.addQuadCurve(to:CGPoint(x:760,y:794),control:CGPoint(x:778,y:783))
    arrow.addLine(to:CGPoint(x:710,y:826))
    arrow.addQuadCurve(to:CGPoint(x:682,y:820),control:CGPoint(x:693,y:840))
    arrow.addLine(to:CGPoint(x:594,y:685))
    arrow.addLine(to:CGPoint(x:516,y:805))
    arrow.addQuadCurve(to:CGPoint(x:485,y:795),control:CGPoint(x:492,y:830))
    arrow.closeSubpath()
    c.setStrokeColor(color(0x08182b));c.setLineWidth(41);c.addPath(arrow);c.strokePath()
    c.addPath(arrow);c.clip()
    c.drawLinearGradient(ramp([color(0xffffff),color(0xefffff),color(0xa4d7f7)]),start:CGPoint(x:480,y:392),end:CGPoint(x:733,y:838),options:[.drawsAfterEndLocation,.drawsBeforeStartLocation])
    let path = folder.appendingPathComponent("icon_\(scale)x\(scale)\(retina ? "@2x" : "").png")
    let dest = CGImageDestinationCreateWithURL(path as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(dest,c.makeImage()!,nil)
    if !CGImageDestinationFinalize(dest) { exit(2) }
}
// Store the PNG representations directly in a big-endian .icns container.
func block(_ tag:String,_ payload:Data) -> Data {
    var result = Data(tag.utf8)
    var length = UInt32(8 + payload.count).bigEndian
    withUnsafeBytes(of:&length) { result.append(contentsOf:$0) }
    result.append(payload)
    return result
}
var images = Data()
for (size,normal,retina) in [(16,"icp4","ic11"),(32,"icp5","ic12"),(128,"ic07","ic13"),(256,"ic08","ic14"),(512,"ic09","ic10")] {
    for (tag,suffix) in [(normal,""),(retina,"@2x")] {
        paint(size,!suffix.isEmpty)
        let url = folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        images.append(block(tag,try Data(contentsOf:url)))
    }
}
try block("icns",images).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
