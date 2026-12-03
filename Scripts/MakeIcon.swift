import AppKit

let project=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
let sourceURL=project.appendingPathComponent("Resources/BrandSource.png")
guard let source=NSImage(contentsOf:sourceURL),source.isValid else {
    fputs("Missing or invalid app artwork: \(sourceURL.path)\n",stderr)
    exit(1)
}
source.isTemplate=false
let output=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let iconset=output.appendingPathComponent("AppIcon.iconset",isDirectory:true)
try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)
func iconPNG(size:Int,whiteBackground:Bool)->Data {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
    defer { NSGraphicsContext.restoreGraphicsState() }
    let c=NSGraphicsContext.current!.cgContext;c.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
    c.clear(CGRect(x:0,y:0,width:1024,height:1024))
    // Finder and Dock use a white plate; the title ribbon keeps the same artwork transparent.
    if whiteBackground {
        NSColor.white.setFill()
        NSBezierPath(roundedRect:CGRect(x:64,y:64,width:896,height:896),xRadius:196,yRadius:196).fill()
    }
    let interpolation=NSGraphicsContext.current!.imageInterpolation
    NSGraphicsContext.current!.imageInterpolation = .none
    source.draw(in:CGRect(x:128,y:128,width:768,height:768),from:.zero,operation:.sourceOver,fraction:1)
    NSGraphicsContext.current!.imageInterpolation=interpolation
    return rep.representation(using:.png,properties:[:])!
}
try iconPNG(size:1024,whiteBackground:false).write(to:output.appendingPathComponent("BrandIcon.png"))
for size in [16,32,64,128,256,512,1024]{
    let png=iconPNG(size:size,whiteBackground:true)
    let name:String
    if size==1024{name="icon_512x512@2x.png"}else if size==64{name="icon_32x32@2x.png"}else{name="icon_\(size)x\(size).png"}
    try png.write(to:iconset.appendingPathComponent(name))
    if [32,256,512].contains(size){try png.write(to:iconset.appendingPathComponent("icon_\(size/2)x\(size/2)@2x.png"))}
    if size==1024{try png.write(to:output.appendingPathComponent("AppIcon.png"))}
}
let task=Process();task.executableURL=URL(fileURLWithPath:"/usr/bin/iconutil");task.arguments=["-c","icns",iconset.path,"-o",output.appendingPathComponent("AppIcon.icns").path];try task.run();task.waitUntilExit();guard task.terminationStatus==0 else{exit(1)}
try FileManager.default.removeItem(at:iconset)
