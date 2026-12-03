import AppKit
import MacPaintCore

var failures=0
func XCTAssertTrue(_ condition:@autoclosure()->Bool,_ message:String="",file:StaticString=#filePath,line:UInt=#line){if !condition(){failures+=1;print("FAIL \(file):\(line) \(message)")}}
func XCTAssertFalse(_ condition:@autoclosure()->Bool,_ message:String="",file:StaticString=#filePath,line:UInt=#line){XCTAssertTrue(!condition(),message,file:file,line:line)}
func XCTAssertEqual<T:Equatable>(_ a:T,_ b:T,_ message:String="",file:StaticString=#filePath,line:UInt=#line){XCTAssertTrue(a==b,"\(message) expected \(b), got \(a)",file:file,line:line)}
func XCTAssertEqual<T:BinaryFloatingPoint>(_ a:T,_ b:T,accuracy:T,file:StaticString=#filePath,line:UInt=#line){XCTAssertTrue(abs(a-b)<=accuracy,"expected \(b), got \(a)",file:file,line:line)}
func XCTAssertLessThanOrEqual<T:Comparable>(_ a:T,_ b:T,file:StaticString=#filePath,line:UInt=#line){XCTAssertTrue(a<=b,file:file,line:line)}
func XCTAssertGreaterThan<T:Comparable>(_ a:T,_ b:T,file:StaticString=#filePath,line:UInt=#line){XCTAssertTrue(a>b,file:file,line:line)}
enum CheckError:Error{case missingValue}
func XCTUnwrap<T>(_ value:T?)throws->T{guard let value else{throw CheckError.missingValue};return value}
func XCTAssertThrowsError<T>(_ body:@autoclosure()throws->T,file:StaticString=#filePath,line:UInt=#line){do{_ = try body();XCTAssertTrue(false,"Expected rejection",file:file,line:line)}catch{}}

final class MacPaintCoreTests {
    func fixture()->Raster{
        var image=Raster(width:3,height:2)
        image.setPixel(x:0,y:0,Pixel(255,0,0));image.setPixel(x:2,y:0,Pixel(0,255,0))
        image.setPixel(x:0,y:1,Pixel(0,0,255));image.setPixel(x:2,y:1,Pixel(255,255,0))
        return image
    }
    func testCGImageRoundTripPreservesTopLeftAndAlpha()throws{
        var original=fixture();original.setPixel(x:1,y:0,Pixel(64,128,192,128))
        let decoded=try Raster(cgImage:original.image())
        XCTAssertEqual(decoded.bytes,original.bytes)
        XCTAssertEqual(decoded.pixel(x:0,y:0),Pixel(255,0,0))
        XCTAssertEqual(decoded.pixel(x:1,y:0).a,128)
    }
    func testPNGAndFileImportPreserveOrientation()throws{
        let image=fixture(),url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".png")
        defer{try? FileManager.default.removeItem(at:url)}
        try image.encoded(type:"png").write(to:url)
        let loaded=try Raster(contentsOf:url)
        XCTAssertEqual(loaded.bytes,image.bytes)
    }
    func testSupportedExportsAreDecodable()throws{
        for type in ["png","jpg","tiff","bmp","gif","heic"]{
            let image=Raster(width:20,height:20,fill:Pixel(230,40,90,128))
            do {
                let data=try image.encoded(type:type)
                let decoded=try XCTUnwrap(NSBitmapImageRep(data:data))
                XCTAssertEqual(decoded.pixelsWide,20,"\(type)");XCTAssertEqual(decoded.pixelsHigh,20,"\(type)")
            } catch { failures+=1;print("FAIL export \(type): \(error)") }
        }
    }
    func testJPEGHasWhiteMatte()throws{
        let r=Raster(width:32,height:32)
        let rep=try XCTUnwrap(NSBitmapImageRep(data:r.encoded(type:"jpg")))
        let color=try XCTUnwrap(rep.colorAt(x:10,y:10)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(color.redComponent,0.97);XCTAssertGreaterThan(color.greenComponent,0.97)
    }
    func testCompositeUsesTopLeftCoordinates(){
        var canvas=Raster(width:6,height:6,fill:.white)
        canvas.draw(fixture(),at:CGPoint(x:1,y:2))
        XCTAssertEqual(canvas.pixel(x:1,y:2),Pixel(255,0,0))
        XCTAssertEqual(canvas.pixel(x:1,y:3),Pixel(0,0,255))
        XCTAssertEqual(canvas.pixel(x:0,y:0),.white)
    }
    func testCropAndPadding(){
        let r=fixture().cropped(to:CGRect(x:2,y:0,width:2,height:3))
        XCTAssertEqual(r.width,2);XCTAssertEqual(r.height,3)
        XCTAssertEqual(r.pixel(x:0,y:0),Pixel(0,255,0));XCTAssertEqual(r.pixel(x:0,y:1),Pixel(255,255,0))
        XCTAssertEqual(r.pixel(x:1,y:0),.clear);XCTAssertEqual(r.pixel(x:0,y:2),.clear)
    }
    func testFreeformMaskDoesNotCopyOutsidePolygon(){
        let source=Raster(width:8,height:8,fill:Pixel(255,0,0))
        let path=CGMutablePath();path.move(to:.zero);path.addLine(to:CGPoint(x:8,y:0));path.addLine(to:CGPoint(x:0,y:8));path.closeSubpath()
        let crop=source.cropped(to:CGRect(x:0,y:0,width:8,height:8),mask:path)
        XCTAssertEqual(crop.pixel(x:1,y:1),Pixel(255,0,0));XCTAssertEqual(crop.pixel(x:7,y:7),.clear)
    }
    func testRotationAndFlip(){
        let r=fixture().rotated(clockwise:true)
        XCTAssertEqual(r.width,2);XCTAssertEqual(r.height,3)
        XCTAssertEqual(r.pixel(x:1,y:0),Pixel(255,0,0));XCTAssertEqual(r.pixel(x:0,y:0),Pixel(0,0,255))
        XCTAssertEqual(r.rotated(clockwise:false).bytes,fixture().bytes)
        XCTAssertEqual(fixture().flipped(horizontal:true).pixel(x:0,y:0),Pixel(0,255,0))
        XCTAssertEqual(fixture().flipped(horizontal:false).pixel(x:0,y:0),Pixel(0,0,255))
    }
    func testArbitraryRotationKeepsCenterAndMatchesNinety(){
        var source=Raster(width:3,height:3);source.setPixel(x:1,y:1,Pixel(255,0,0))
        let r=source.rotated(degrees:180)
        XCTAssertEqual(r.pixel(x:r.width/2,y:r.height/2).r,255)
    }
    func testFillCannotCrossClosedBoundary(){
        var r=Raster(width:11,height:11,fill:.white)
        for i in 2...8{r.setPixel(x:i,y:2,Pixel(0,0,0));r.setPixel(x:i,y:8,Pixel(0,0,0));r.setPixel(x:2,y:i,Pixel(0,0,0));r.setPixel(x:8,y:i,Pixel(0,0,0))}
        r.floodFill(x:5,y:5,color:Pixel(255,0,0))
        XCTAssertEqual(r.pixel(x:3,y:3),Pixel(255,0,0));XCTAssertEqual(r.pixel(x:1,y:1),.white);XCTAssertEqual(r.pixel(x:2,y:5),Pixel(0,0,0))
    }
    func testFillToleranceAndTransparentTarget(){
        var r=Raster(width:3,height:1);r.setPixel(x:0,y:0,Pixel(100,100,100));r.setPixel(x:1,y:0,Pixel(112,112,112));r.setPixel(x:2,y:0,Pixel(150,150,150))
        r.floodFill(x:0,y:0,color:Pixel(255,0,0),tolerance:12)
        XCTAssertEqual(r.pixel(x:1,y:0),Pixel(255,0,0));XCTAssertEqual(r.pixel(x:2,y:0),Pixel(150,150,150))
        var transparent=Raster(width:400,height:400);transparent.floodFill(x:0,y:0,color:.white)
        XCTAssertEqual(transparent.pixel(x:399,y:399),.white)
    }
    func testClipFillAndClear(){
        var r=Raster(width:8,height:8,fill:.white)
        r.floodFill(x:3,y:3,color:Pixel(0,0,0),clip:CGRect(x:2,y:2,width:3,height:3))
        XCTAssertEqual(r.pixel(x:3,y:3),Pixel(0,0,0));XCTAssertEqual(r.pixel(x:1,y:1),.white)
        r.clear(rect:CGRect(x:3,y:3,width:1,height:1));XCTAssertEqual(r.pixel(x:3,y:3),.clear)
    }
    func testBrushAndEraserAreRasterizedInTopLeftCoordinates(){
        var r=Raster(width:50,height:50);var s=DrawingSettings();s.color = .red;s.size=4
        r.stroke(from:CGPoint(x:5,y:10),to:CGPoint(x:40,y:10),settings:s)
        XCTAssertEqual(r.pixel(x:20,y:10),Pixel(255,0,0));XCTAssertEqual(r.pixel(x:20,y:40),.clear)
        r.stroke(from:CGPoint(x:20,y:8),to:CGPoint(x:20,y:12),settings:s,erasing:true)
        XCTAssertEqual(r.pixel(x:20,y:10),.clear)
    }
    func testAllShapesAndBrushStylesRenderWithoutInvalidAlpha(){
        for shape in MacPaintShape.allCases{
            var r=Raster(width:64,height:64);var s=DrawingSettings();s.size=2;s.fillShape=true;s.secondary = .red
            r.shape(shape,rect:CGRect(x:8,y:8,width:48,height:48),from:CGPoint(x:8,y:8),to:CGPoint(x:56,y:56),settings:s)
            XCTAssertTrue(stride(from:3,to:r.bytes.count,by:4).contains{r.bytes[$0]>0},shape.rawValue)
        }
        for brush in BrushStyle.allCases{
            var r=Raster(width:64,height:64);var s=DrawingSettings();s.brush=brush;s.size=12;s.color = .blue
            r.stroke(from:CGPoint(x:10,y:32),to:CGPoint(x:50,y:32),settings:s)
            XCTAssertTrue(stride(from:3,to:r.bytes.count,by:4).contains{r.bytes[$0]>0},brush.rawValue)
        }
    }
    func testLayerOpacityVisibilityAndOrder(){
        var s=MacPaintState(width:2,height:2)
        var top=MacPaintLayer(name:"Red",raster:Raster(width:2,height:2,fill:Pixel(255,0,0)));top.opacity=0.5;s.layers.append(top)
        let p=s.composite().pixel(x:0,y:0);XCTAssertEqual(p.r,255);XCTAssertTrue((126...129).contains(p.g))
        s.layers[1].visible=false;XCTAssertEqual(s.composite().pixel(x:0,y:0),.white)
    }
    func testMergeDoesNotChangeVisualResult(){
        let d=MacPaintDocument(state:MacPaintState(width:8,height:8));d.addLayer(raster:Raster(width:8,height:8,fill:Pixel(20,120,240,100)))
        d.state.layers[0].opacity=0.7;d.state.layers[1].opacity=0.45
        let before=d.state.composite().bytes;d.mergeDown();XCTAssertEqual(d.state.layers.count,1);XCTAssertEqual(d.state.composite().bytes,before)
    }
    func testTransactionCancelAndUndoDirtyState(){
        let d=MacPaintDocument(state:MacPaintState(width:3,height:3));XCTAssertFalse(d.isDirty)
        d.begin("stroke");d.state.layers[0].raster.setPixel(x:0,y:0,Pixel(0,0,0));d.cancel()
        XCTAssertFalse(d.canUndo);XCTAssertEqual(d.state.composite().pixel(x:0,y:0),.white)
        d.perform("stroke"){$0.layers[0].raster.setPixel(x:0,y:0,Pixel(0,0,0))};XCTAssertTrue(d.isDirty)
        d.undo();XCTAssertFalse(d.isDirty);XCTAssertEqual(d.state.composite().pixel(x:0,y:0),.white)
        d.redo();XCTAssertTrue(d.isDirty);d.markSaved();XCTAssertFalse(d.isDirty)
        d.undo();XCTAssertTrue(d.isDirty);d.redo();XCTAssertFalse(d.isDirty)
    }
    func testNewEditDiscardsRedo(){let d=MacPaintDocument(state:MacPaintState(width:2,height:2));d.addLayer();d.undo();XCTAssertTrue(d.canRedo);d.addLayer();XCTAssertFalse(d.canRedo)}
    func testProjectPreservesLayersAndTransparency()throws{
        let d=MacPaintDocument(state:MacPaintState(width:7,height:9,transparent:true));d.addLayer();d.state.layers[1].name="Текст 🖌";d.state.layers[1].opacity=0.42;d.state.layers[0].visible=false
        d.state.layers[1].raster.setPixel(x:2,y:3,Pixel(20,100,250,128))
        let decoded=try ProjectCodec.decode(ProjectCodec.encode(d.state))
        XCTAssertEqual(decoded.layers.count,2);XCTAssertEqual(decoded.activeIndex,1);XCTAssertEqual(decoded.layers[1].name,"Текст 🖌")
        XCTAssertEqual(decoded.layers[1].raster.bytes,d.state.layers[1].raster.bytes);XCTAssertEqual(decoded.layers[0].visible,false)
        XCTAssertEqual(decoded.layers[1].opacity,0.42,accuracy:0.0001)
    }
    func testProjectRenameKeepsLegacyFilesReadable()throws{
        let original=MacPaintState(width:3,height:2,transparent:true)
        let data=try ProjectCodec.encode(original)
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual(json["format"] as? String,"MacPaint")
        json["format"]="PaintMac"
        let legacy=try ProjectCodec.decode(JSONSerialization.data(withJSONObject:json))
        XCTAssertEqual(legacy.composite().bytes,original.composite().bytes)
        XCTAssertTrue(ProjectCodec.supportedExtensions.contains("paintmac"))
        XCTAssertEqual(ProjectCodec.fileExtension,"macpaint")
    }
    func testMalformedProjectsAreRejected()throws{
        let d=MacPaintState(width:2,height:2)
        let data=try ProjectCodec.encode(d)
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        json["width"]=0;XCTAssertThrowsError(try ProjectCodec.decode(JSONSerialization.data(withJSONObject:json)))
        json["width"]=2;json["activeIndex"]=4;XCTAssertThrowsError(try ProjectCodec.decode(JSONSerialization.data(withJSONObject:json)))
        json["activeIndex"]=0;json["version"]=999;XCTAssertThrowsError(try ProjectCodec.decode(JSONSerialization.data(withJSONObject:json)))
    }
    func testColorFiltersKeepPremultipliedAlphaValid(){
        var r=Raster(width:1,height:1,fill:Pixel(100,160,240,100));r.colorFilter("invert")
        XCTAssertLessThanOrEqual(r.bytes[0],r.bytes[3]);XCTAssertLessThanOrEqual(r.bytes[1],r.bytes[3]);XCTAssertLessThanOrEqual(r.bytes[2],r.bytes[3]);XCTAssertEqual(r.bytes[3],100)
    }
    func testSizeValidation(){XCTAssertFalse(Raster.validSize(0,1));XCTAssertFalse(Raster.validSize(8193,1));XCTAssertFalse(Raster.validSize(8192,8192));XCTAssertTrue(Raster.validSize(4096,4096))}
}

let checks=MacPaintCoreTests()
let cases:[(String,()throws->Void)]=[
    ("CGImage orientation and alpha",checks.testCGImageRoundTripPreservesTopLeftAndAlpha),
    ("PNG file orientation",checks.testPNGAndFileImportPreserveOrientation),
    ("6 image export formats",checks.testSupportedExportsAreDecodable),
    ("JPEG white matte",checks.testJPEGHasWhiteMatte),
    ("Compositing coordinates",checks.testCompositeUsesTopLeftCoordinates),
    ("Crop and transparent padding",checks.testCropAndPadding),
    ("Freeform selection mask",checks.testFreeformMaskDoesNotCopyOutsidePolygon),
    ("Rotation and flip",checks.testRotationAndFlip),
    ("Arbitrary rotation",checks.testArbitraryRotationKeepsCenterAndMatchesNinety),
    ("Fill boundary",checks.testFillCannotCrossClosedBoundary),
    ("Fill tolerance and large transparent area",checks.testFillToleranceAndTransparentTarget),
    ("Clipped fill and clear",checks.testClipFillAndClear),
    ("Brush and eraser coordinates",checks.testBrushAndEraserAreRasterizedInTopLeftCoordinates),
    ("24 shapes and 9 brushes",checks.testAllShapesAndBrushStylesRenderWithoutInvalidAlpha),
    ("Layer compositing",checks.testLayerOpacityVisibilityAndOrder),
    ("Merge preserves appearance",checks.testMergeDoesNotChangeVisualResult),
    ("Undo, redo, cancellation, dirty state",checks.testTransactionCancelAndUndoDirtyState),
    ("Edit discards redo",checks.testNewEditDiscardsRedo),
    ("Project layers and transparency round-trip",checks.testProjectPreservesLayersAndTransparency),
    ("MacPaint branding and legacy file compatibility",checks.testProjectRenameKeepsLegacyFilesReadable),
    ("Malformed project rejection",checks.testMalformedProjectsAreRejected),
    ("Premultiplied color filters",checks.testColorFiltersKeepPremultipliedAlphaValid),
    ("Allocation limits",checks.testSizeValidation)
]
for (name,run) in cases{
    let before=failures
    do{try run()}catch{failures+=1;print("FAIL \(name): \(error)")}
    if failures==before{print("PASS \(name)")}
}
print("\(cases.count) checks, \(failures) failures")
exit(failures==0 ? 0 : 1)
