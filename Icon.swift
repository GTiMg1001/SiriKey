import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

func render(_ pixels: Int, to file: URL) {
    let rgb = CGColorSpace(name:CGColorSpace.sRGB)!
    let context = CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
    func color(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace:rgb,components:[CGFloat(hex>>16 & 255)/255,CGFloat(hex>>8 & 255)/255,CGFloat(hex & 255)/255,a])!
    }
    let frame = CGRect(x:99,y:99,width:826,height:826)
    let shape = CGPath(roundedRect:frame,cornerWidth:196,cornerHeight:196,transform:nil)
    context.saveGState()
    context.setFillColor(color(0x342367))
    context.setShadow(offset:CGSize(width:0,height:-14),blur:29,color:color(0x14183f,0.3))
    context.addPath(shape)
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(shape)
    context.clip()
    let gradient = CGGradient(colorsSpace:rgb, colors:[color(0x101d4d),color(0x5242ca),color(0xce4998)] as CFArray, locations:[0,0.54,1])!
    context.drawLinearGradient(gradient,start:CGPoint(x:270,y:133),end:CGPoint(x:804,y:937),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    let glow = CGGradient(colorsSpace:rgb,colors:[color(0x2bbff2,0.95),color(0x427af6,0)] as CFArray,locations:nil)!
    context.drawRadialGradient(glow,startCenter:CGPoint(x:95,y:800),startRadius:0,endCenter:CGPoint(x:95,y:800),endRadius:610,options:[])
    context.setStrokeColor(color(0xffffff,0.32))
    context.setLineWidth(12)
    context.addPath(shape); context.strokePath()
    context.restoreGState()
    // Draw the Command key with one continuous rounded stroke.
    let key = CGMutablePath()
    key.move(to:CGPoint(x:640,y:576))
    key.addLine(to:CGPoint(x:284,y:576))
    key.addArc(center:CGPoint(x:284,y:666),radius:90,startAngle:-.pi/2,endAngle:0,clockwise:true)
    key.addLine(to:CGPoint(x:374,y:282))
    key.addArc(center:CGPoint(x:284,y:282),radius:90,startAngle:0,endAngle:.pi/2,clockwise:true)
    key.addLine(to:CGPoint(x:668,y:372))
    key.addArc(center:CGPoint(x:668,y:282),radius:90,startAngle:.pi/2,endAngle:.pi,clockwise:true)
    key.addLine(to:CGPoint(x:578,y:666))
    key.addArc(center:CGPoint(x:668,y:666),radius:90,startAngle:.pi,endAngle:1.5 * .pi,clockwise:true)
    key.closeSubpath()
    context.setShadow(offset:CGSize(width:0,height:-6),blur:18,color:color(0x132151,0.36))
    context.setStrokeColor(color(0xffffff))
    context.setLineJoin(.round); context.setLineWidth(61)
    context.addPath(key); context.strokePath()
    context.setShadow(offset:.zero,blur:0,color:nil)
    context.setFillColor(color(0xffdc92))
    let star = CGMutablePath()
    star.move(to:CGPoint(x:804,y:904))
    star.addQuadCurve(to:CGPoint(x:890,y:813),control:CGPoint(x:810,y:825))
    star.addQuadCurve(to:CGPoint(x:804,y:722),control:CGPoint(x:810,y:801))
    star.addQuadCurve(to:CGPoint(x:718,y:813),control:CGPoint(x:796,y:801))
    star.addQuadCurve(to:CGPoint(x:804,y:904),control:CGPoint(x:796,y:825))
    star.closeSubpath()
    context.addPath(star); context.fillPath()
    let dest = CGImageDestinationCreateWithURL(file as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(dest,context.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
}
let folder = URL(fileURLWithPath:CommandLine.arguments[1])
for base in [16,32,128,256,512] {
    for factor in 1...2 {
        let suffix = factor == 1 ? "" : "@2x"
        render(base*factor,to:folder.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
    }
}
