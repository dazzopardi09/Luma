import Foundation
import AppKit

// A device capture of Luma's 1920x1080 sidebar has the mark centred at (100,88).
// Compare two interior points with the corresponding positions on every tile.
func sample(_ file:String, _ reference:Bool) throws -> [Bool] {
    guard let p=NSBitmapImageRep(data:try Data(contentsOf:URL(fileURLWithPath:file))) else{throw CocoaError(.fileReadCorruptFile)}
    let w=p.pixelsWide, h=p.pixelsHigh
    precondition(reference ? (w==1920 && h==1080):(w*3==h*5))
    let y=reference ? 88:h/2
    let xs=reference ? [91,109]:[w*70/400,w*104/400]
    return xs.map {x in
        let c=p.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!
        let gold=c.redComponent>0.84 && c.greenComponent>0.53 && c.greenComponent<0.86 && c.blueComponent<0.43
        let ink=c.redComponent<0.25 && c.greenComponent<0.25 && c.blueComponent<0.25
        precondition(ink || gold,"Unknown colour inside the Luma mark")
        return gold
    }
}
let args=Array(CommandLine.arguments.dropFirst())
precondition(args.count>=2)
let reference=try sample(args[0],true)
guard reference==[false,true] else { print("Unrecognised Luma header");exit(1) }
for file in args.dropFirst() {
    guard try sample(file,false)==reference else {print("FAIL orientation",file);exit(1)}
    print("PASS dark left and amber right match Luma header",file)
}
