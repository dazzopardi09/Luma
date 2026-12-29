import Foundation
import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

// Render the two planes of the Luma wordmark directly at each tvOS resolution.
// The half-disc is drawn geometrically. Keep it and the lettering coplanar
// so focus movement never changes their spacing.
enum LumaArt {
    static let cs=CGColorSpace(name:CGColorSpace.sRGB)!
    static func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,_ a:CGFloat=1)->CGColor {
        CGColor(colorSpace:cs,components:[r,g,b,a])!
    }
    static func background(_ c:CGContext) {
        let bounds=CGRect(x:0,y:0,width:400,height:240)
        c.setFillColor(color(0.045,0.055,0.08))
        c.fill(bounds)
        func wash(_ x:CGFloat,_ y:CGFloat,_ radius:CGFloat,_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,_ a:CGFloat) {
            let colors=[color(r,g,b,a),color(r,g,b,0)] as CFArray
            let gradient=CGGradient(colorsSpace:cs,colors:colors,locations:nil)!
            let center=CGPoint(x:x,y:y)
            c.drawRadialGradient(gradient,startCenter:center,startRadius:0,endCenter:center,endRadius:radius,options:[])
        }
        wash(342,259,334,0.10,0.20,0.28,0.78)
        wash(54,151,176,0.52,0.28,0.08,0.22)
    }
    static func foreground(_ c:CGContext) {
        // Proportions taken from Brand in App/Account.swift in the tvOS interface.
        let d:CGFloat=68, stroke:CGFloat=6.3, gap:CGFloat=35
        let font=NSFont.systemFont(ofSize:56,weight:.bold)
        let attrs:[NSAttributedString.Key:Any]=[
            .font:font,.kern:CGFloat(12.6),.foregroundColor:NSColor.white
        ]
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:"LUMA",attributes:attrs))
        let glyphs=CTLineGetBoundsWithOptions(line,[.useGlyphPathBounds])
        let left=(400-d-gap-glyphs.width)/2
        let disk=CGRect(x:left,y:120-d/2,width:d,height:d)
        let aperture=disk.insetBy(dx:stroke,dy:stroke)
        c.setFillColor(color(1,0.73,0.27))
        c.addEllipse(in:disk)
        c.move(to:CGPoint(x:disk.midX,y:aperture.maxY))
        c.addArc(center:CGPoint(x:disk.midX,y:120),radius:aperture.width/2,
                 startAngle: .pi/2,endAngle: 3 * .pi/2,clockwise:false)
        c.closePath()
        c.drawPath(using:.eoFill)
        c.textMatrix = .identity
        c.textPosition=CGPoint(x:left+d+gap-glyphs.minX,y:120-glyphs.midY)
        CTLineDraw(line,c)
    }
    static func render(_ file:URL,width:Int,back:Bool,front:Bool)throws {
        let alpha:CGImageAlphaInfo=back ? .noneSkipLast:.premultipliedLast
        let height=width*3/5
        let c=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:cs,bitmapInfo:alpha.rawValue)!
        c.setShouldSmoothFonts(false)
        c.setShouldSubpixelPositionFonts(true)
        c.scaleBy(x:CGFloat(width)/400,y:CGFloat(width)/400)
        if back {background(c)} else {c.clear(CGRect(x:0,y:0,width:400,height:240))}
        if front {foreground(c)}
        guard let img=c.makeImage(),let output=CGImageDestinationCreateWithURL(file as CFURL,UTType.png.identifier as CFString,1,nil) else{throw CocoaError(.fileWriteUnknown)}
        CGImageDestinationAddImage(output,img,nil)
        guard CGImageDestinationFinalize(output) else{throw CocoaError(.fileWriteUnknown)}
    }
    static func contents(_ dir:URL,_ value:[String:Any]=[:])throws {
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var root=value
        root["info"]=["author":"xcode","version":1]
        try JSONSerialization.data(withJSONObject:root,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]).write(to:dir.appendingPathComponent("Contents.json"))
    }
    static func build(_ root:URL)throws {
        let catalog=root.appendingPathComponent("Luma.xcassets")
        let brand=catalog.appendingPathComponent("Luma.brandassets")
        try contents(catalog)
        let sizes=[400,1280]
        func name(_ n:Int)->String {n==400 ? "App Icon.imagestack":"App Icon - App Store.imagestack"}
        try contents(brand,["assets":sizes.map{w in
            ["filename":name(w),"idiom":"tv","role":"primary-app-icon","size":"\(w)x\(w*3/5)"]
        }])
        for n in sizes {
            let stack=brand.appendingPathComponent(name(n))
            let layers=["Wordmark","Ink"]
            try contents(stack,["layers":layers.map{["filename":$0+".imagestacklayer"]}])
            for layer in layers {
                let dir=stack.appendingPathComponent(layer+".imagestacklayer")
                let set=dir.appendingPathComponent("Content.imageset")
                try contents(dir)
                let scales=n==400 ? [1,2]:[1]
                try contents(set,["images":scales.map{["idiom":"tv","filename":layer+"@\($0)x.png","scale":"\($0)x"]}])
                for s in scales {
                    try render(set.appendingPathComponent(layer+"@\(s)x.png"),width:n*s,back:layer=="Ink",front:layer=="Wordmark")
                }
            }
        }
        for w in [200,400,800,1280] {
            try render(root.appendingPathComponent("Luma-\(w).png"),width:w,back:true,front:true)
        }
    }
}
try LumaArt.build(URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true))
