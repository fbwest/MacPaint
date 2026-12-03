import AppKit

let output=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let iconset=output.appendingPathComponent("AppIcon.iconset",isDirectory:true)
try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
for size in [16,32,64,128,256,512,1024]{
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
    let c=NSGraphicsContext.current!.cgContext;c.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
    let bg=NSBezierPath(roundedRect:CGRect(x:64,y:64,width:896,height:896),xRadius:205,yRadius:205)
    NSColor(srgbRed:0.12,green:0.46,blue:0.91,alpha:1).setFill();bg.fill()
    let paper=NSBezierPath(roundedRect:CGRect(x:244,y:225,width:540,height:590),xRadius:44,yRadius:44)
    NSColor.white.setFill();paper.fill()
    for (i,color) in [NSColor.systemPink,NSColor.systemOrange,NSColor.systemYellow,NSColor.systemGreen,NSColor.systemBlue].enumerated(){
        color.setFill();NSBezierPath(ovalIn:CGRect(x:CGFloat(310+i*81),y:652,width:52,height:52)).fill()
    }
    c.saveGState();c.translateBy(x:505,y:473);c.rotate(by:-0.67)
    NSColor(srgbRed:0.05,green:0.27,blue:0.5,alpha:1).setFill();NSBezierPath(roundedRect:CGRect(x:-30,y:-60,width:60,height:330),xRadius:30,yRadius:30).fill()
    NSColor(calibratedWhite:0.72,alpha:1).setFill();NSBezierPath(roundedRect:CGRect(x:-43,y:-116,width:86,height:105),xRadius:10,yRadius:10).fill()
    NSColor(srgbRed:0.98,green:0.51,blue:0.15,alpha:1).setFill();let tip=NSBezierPath();tip.move(to:CGPoint(x:-44,y:-108));tip.line(to:CGPoint(x:44,y:-108));tip.curve(to:CGPoint(x:-6,y:-230),controlPoint1:CGPoint(x:70,y:-195),controlPoint2:CGPoint(x:-6,y:-165));tip.curve(to:CGPoint(x:-44,y:-108),controlPoint1:CGPoint(x:-50,y:-230),controlPoint2:CGPoint(x:-55,y:-161));tip.fill();c.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    let name:String
    if size==1024{name="icon_512x512@2x.png"}else if size==64{name="icon_32x32@2x.png"}else{name="icon_\(size)x\(size).png"}
    try rep.representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent(name))
    if [32,256,512].contains(size){try rep.representation(using:.png,properties:[:])!.write(to:iconset.appendingPathComponent("icon_\(size/2)x\(size/2)@2x.png"))}
}
let task=Process();task.executableURL=URL(fileURLWithPath:"/usr/bin/iconutil");task.arguments=["-c","icns",iconset.path,"-o",output.appendingPathComponent("AppIcon.icns").path];try task.run();task.waitUntilExit();guard task.terminationStatus==0 else{exit(1)}
try FileManager.default.removeItem(at:iconset)
