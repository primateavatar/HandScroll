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
// Share the absolute cubic paths with the Windows assets and the website.
let mark = try String(contentsOfFile:"Windows/app/mark.svg",encoding:.utf8)
let hand = CGMutablePath()
let shapes = mark.components(separatedBy:"<path d=\"").dropFirst()
precondition(shapes.count == 3)
for shape in shapes {
    let tokens = shape.prefix(while:{$0 != "\""}).split(separator:" ")
    var i=0
    func point() -> CGPoint {
        defer { i+=2 }
        return CGPoint(x:Double(tokens[i])!,y:Double(tokens[i+1])!)
    }
    while i<tokens.count {
        let op=tokens[i]; i+=1
        switch op {
        case "M": hand.move(to:point())
        case "C":
            let c1=point(),c2=point(),to=point()
            hand.addCurve(to:to,control1:c1,control2:c2)
        case "Z": hand.closeSubpath()
        default: fatalError("Unexpected path command")
        }
    }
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
    c.drawLinearGradient(ramp([color(0xeaFF72),color(0xc5fc2a)]),start:CGPoint(x:210,y:112),end:CGPoint(x:710,y:895),options:[.drawsAfterEndLocation,.drawsBeforeStartLocation])
    c.saveGState()
    c.translateBy(x:100,y:100)
    c.scaleBy(x:824.0/1254.0,y:824.0/1254.0)
    c.setFillColor(color(0x10110f))
    c.addPath(hand)
    c.fillPath()
    c.restoreGState()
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
