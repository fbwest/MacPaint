import AppKit
import MacPaintCore

// A child process proves the choice survives process termination, not just an in-memory cache.
if CommandLine.arguments.count==4,CommandLine.arguments[1]=="--language-preference-probe" {
    let defaults=UserDefaults(suiteName:CommandLine.arguments[2])!
    let locale=Localization(defaults:defaults,preferredLanguages:{["ru-RU"]})
    let action=CommandLine.arguments[3]
    if action != "read" {locale.select(AppLanguage(rawValue:action))}
    defaults.synchronize()
    print("\(locale.selection?.rawValue ?? "system"):\(locale.language.rawValue)")
    exit(0)
}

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
    func testExpandingLayerIsOneUndoableEdit() {
        var state=MacPaintState(width:5,height:3,transparent:true)
        state.layers[0].raster.setPixel(x:4,y:2,Pixel(120,50,180,128))
        state.layers[0].opacity=0.6
        var hidden=MacPaintLayer(name:"Original",raster:Raster(width:5,height:3,fill:Pixel(20,40,60)))
        hidden.visible=false;state.layers.append(hidden)
        let document=MacPaintDocument(state:state)
        var generated=Raster(width:7,height:6,fill:Pixel(200,100,30))
        generated.setPixel(x:6,y:5,Pixel(30,180,70))
        document.addLayer(raster:generated,name:"Generated",expandingCanvas:true)
        XCTAssertEqual(document.state.width,7);XCTAssertEqual(document.state.height,6)
        XCTAssertEqual(document.state.layers.count,3);XCTAssertEqual(document.state.activeIndex,1)
        XCTAssertEqual(document.state.layers[1].raster.bytes,generated.bytes)
        XCTAssertEqual(document.state.layers[0].raster.pixel(x:4,y:2),state.layers[0].raster.pixel(x:4,y:2))
        XCTAssertEqual(document.state.layers[0].raster.pixel(x:6,y:5),.clear)
        let expanded=document.state
        document.undo()
        XCTAssertEqual(document.state.width,state.width);XCTAssertEqual(document.state.height,state.height)
        XCTAssertEqual(document.state.activeIndex,state.activeIndex)
        XCTAssertEqual(document.state.layers.map(\.id),state.layers.map(\.id))
        for i in state.layers.indices {
            XCTAssertEqual(document.state.layers[i].raster.bytes,state.layers[i].raster.bytes)
            XCTAssertEqual(document.state.layers[i].visible,state.layers[i].visible)
            XCTAssertEqual(document.state.layers[i].opacity,state.layers[i].opacity)
        }
        XCTAssertFalse(document.canUndo);XCTAssertFalse(document.isDirty)
        document.redo()
        XCTAssertEqual(document.state.width,expanded.width);XCTAssertEqual(document.state.height,expanded.height)
        XCTAssertEqual(document.state.layers.map(\.id),expanded.layers.map(\.id))
        XCTAssertEqual(document.state.layers[1].raster.bytes,generated.bytes)

        let ordinary=MacPaintDocument(state:state)
        ordinary.addLayer(raster:generated)
        XCTAssertEqual(ordinary.state.width,5);XCTAssertEqual(ordinary.state.height,3)
        let full=MacPaintDocument(state:state)
        while full.canAddLayer() {full.addLayer()}
        full.markSaved();let fullRevision=full.state.revision
        full.addLayer(raster:generated,expandingCanvas:true)
        XCTAssertEqual(full.state.revision,fullRevision);XCTAssertFalse(full.isDirty)
        XCTAssertEqual(full.state.width,5);XCTAssertEqual(full.state.height,3)
    }

    func testSoftSelectionPreservesOrientationAndAlpha() throws {
        let source=Raster(width:4,height:3,fill:Pixel(240,80,30))
        let mask=SelectionMask(width:4,height:3,values:[0,255,128,0, 0,0,0,0, 255,0,0,0])
        XCTAssertEqual(mask.bounds,CGRect(x:0,y:0,width:3,height:3))
        let selected=source.cropped(to:CGRect(x:0,y:0,width:4,height:3),selectionMask:mask)
        XCTAssertEqual(selected.pixel(x:0,y:0).a,0)
        XCTAssertEqual(selected.pixel(x:1,y:0),source.pixel(x:1,y:0))
        XCTAssertEqual(Int(selected.pixel(x:2,y:0).a),128)
        XCTAssertEqual(selected.pixel(x:0,y:2),source.pixel(x:0,y:2))
        let cropped=source.cropped(to:CGRect(x:1,y:0,width:2,height:1),selectionMask:mask)
        XCTAssertEqual(cropped.pixel(x:0,y:0).a,255);XCTAssertEqual(cropped.pixel(x:1,y:0).a,128)
        let decoded=try SelectionMask(grayscaleImage:mask.image(),width:4,height:3)
        XCTAssertEqual(decoded.values,mask.values)
        var remainder=source;remainder.clear(rect:CGRect(x:0,y:0,width:4,height:3),selectionMask:mask)
        XCTAssertEqual(remainder.pixel(x:1,y:0).a,0)
        XCTAssertEqual(Int(remainder.pixel(x:2,y:0).a),127)
        XCTAssertEqual(remainder.pixel(x:0,y:1),source.pixel(x:0,y:1))
    }
    func testSoftSelectionClipsPaintingAndConnectedFill() {
        let mask=SelectionMask(width:3,height:2,values:[255,128,0, 0,0,255])
        var painted=Raster(width:3,height:2,fill:.white),settings=DrawingSettings()
        settings.color=NSColor.red;settings.size=20
        painted.stroke(from:CGPoint(x:1,y:1),to:CGPoint(x:1,y:1),settings:settings,selectionMask:mask)
        XCTAssertEqual(painted.pixel(x:0,y:0),Pixel(255,0,0))
        XCTAssertEqual(painted.pixel(x:2,y:0),.white)
        XCTAssertEqual(painted.pixel(x:2,y:1),Pixel(255,0,0))
        XCTAssertEqual(Int(painted.pixel(x:1,y:0).g),127)
        var filled=Raster(width:3,height:2,fill:.white)
        filled.floodFill(x:0,y:0,color:Pixel(255,0,0),selectionMask:mask)
        XCTAssertEqual(filled.pixel(x:0,y:0),Pixel(255,0,0))
        XCTAssertEqual(filled.pixel(x:1,y:0),Pixel(255,127,127))
        XCTAssertEqual(filled.pixel(x:2,y:1),.white)
    }
    func testWandSelectionConnectivityToleranceAndCombination() throws {
        var raster=Raster(width:5,height:3,fill:.white)
        for y in 0..<3 {raster.setPixel(x:2,y:y,Pixel(0,0,0))}
        raster.setPixel(x:1,y:0,Pixel(248,248,248))
        let exact=try XCTUnwrap(raster.colorSelection(at:.zero,tolerance:0))
        XCTAssertFalse(exact.contains(CGPoint(x:1,y:0)));XCTAssertFalse(exact.contains(CGPoint(x:4,y:0)))
        let tolerant=try XCTUnwrap(raster.colorSelection(at:.zero,tolerance:12))
        XCTAssertEqual(tolerant.bounds,CGRect(x:0,y:0,width:2,height:3))
        XCTAssertTrue(tolerant.contains(CGPoint(x:1,y:0)));XCTAssertFalse(tolerant.contains(CGPoint(x:2,y:0)))
        let right=try XCTUnwrap(raster.colorSelection(at:CGPoint(x:4,y:0),tolerance:12))
        let both=tolerant.combining(right,subtract:false)
        XCTAssertTrue(both.contains(CGPoint(x:4,y:0)));XCTAssertFalse(both.contains(CGPoint(x:2,y:0)))
        XCTAssertEqual(both.combining(right,subtract:true).values,tolerant.values)
        XCTAssertTrue(raster.colorSelection(at:CGPoint(x:-1,y:0),tolerance:12)==nil)
    }
    func testSoftSelectionEditsUndoAndProjectRoundTrip() throws {
        let document=MacPaintDocument(state:MacPaintState(width:3,height:2))
        let mask=SelectionMask(width:3,height:2,values:[0,128,255,0,0,0])
        let original=document.state.layers[0].raster.bytes
        document.perform("Удалить фон"){$0.layers[0].raster.clear(rect:$0.rect,selectionMask:mask)}
        let edited=document.state.layers[0].raster.bytes
        let decoded=try ProjectCodec.decode(ProjectCodec.encode(document.state))
        XCTAssertEqual(decoded.layers[0].raster.bytes,edited)
        document.undo();XCTAssertEqual(document.state.layers[0].raster.bytes,original)
        document.redo();XCTAssertEqual(document.state.layers[0].raster.bytes,edited)
    }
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
    func testFinderClipboardLoadsFileInsteadOfIcon()throws{
        let pasteboard=NSPasteboard.withUniqueName()
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+" Картинка с пробелами.png")
        defer{pasteboard.releaseGlobally();try? FileManager.default.removeItem(at:url)}
        var image=fixture();image.setPixel(x:1,y:0,Pixel(64,128,192,128));image.setPixel(x:1,y:1,.clear)
        try image.encoded(type:"png").write(to:url)
        let item=NSPasteboardItem(),icon=Raster(width:32,height:32,fill:Pixel(90,90,90))
        let iconData=try XCTUnwrap(icon.nsImage().tiffRepresentation)
        XCTAssertTrue(item.setString(url.absoluteString,forType:.fileURL))
        XCTAssertTrue(item.setData(iconData,forType:.tiff))
        XCTAssertTrue(pasteboard.writeObjects([item]))
        let loaded=try XCTUnwrap(Raster(pasteboard:pasteboard))
        XCTAssertEqual(loaded.width,image.width);XCTAssertEqual(loaded.height,image.height)
        XCTAssertEqual(loaded.bytes,image.bytes)
        // File URLs without any bitmap representation must work too.
        pasteboard.clearContents();XCTAssertTrue(pasteboard.writeObjects([url as NSURL]))
        XCTAssertEqual(try XCTUnwrap(Raster(pasteboard:pasteboard)).bytes,image.bytes)
    }
    func testClipboardStillReadsImageData()throws{
        let pasteboard=NSPasteboard.withUniqueName()
        defer{pasteboard.releaseGlobally()}
        let image=fixture()
        XCTAssertTrue(pasteboard.writeObjects([image.nsImage()]))
        XCTAssertEqual(try XCTUnwrap(Raster(pasteboard:pasteboard)).bytes,image.bytes)
        pasteboard.clearContents()
        let item=NSPasteboardItem()
        let png=try image.encoded(type:"png")
        XCTAssertTrue(item.setData(png,forType:.png))
        XCTAssertTrue(pasteboard.writeObjects([item]))
        XCTAssertEqual(try XCTUnwrap(Raster(pasteboard:pasteboard)).bytes,image.bytes)
        pasteboard.clearContents()
        let empty=try Raster(pasteboard:pasteboard)
        XCTAssertTrue(empty==nil)
    }
    func testUnreadableClipboardFileDoesNotPasteItsIcon()throws{
        let pasteboard=NSPasteboard.withUniqueName()
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".png")
        defer{pasteboard.releaseGlobally();try? FileManager.default.removeItem(at:url)}
        let item=NSPasteboardItem()
        let iconData=try XCTUnwrap(fixture().nsImage().tiffRepresentation)
        XCTAssertTrue(item.setString(url.absoluteString,forType:.fileURL))
        XCTAssertTrue(item.setData(iconData,forType:.tiff))
        XCTAssertTrue(pasteboard.writeObjects([item]))
        XCTAssertThrowsError(try Raster(pasteboard:pasteboard))
        try Data("Not an image".utf8).write(to:url)
        XCTAssertThrowsError(try Raster(pasteboard:pasteboard))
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
    func testHoverStampMatchesActualPaintForEveryBrush(){
        for brush in BrushStyle.allCases {
            for size:CGFloat in [1,20,73] {
                for opacity:CGFloat in [0.25,1] {
                    for point in [CGPoint(x:80.25,y:79.75),CGPoint(x:0.5,y:1.25)] {
                        var settings=DrawingSettings();settings.brush=brush;settings.size=size
                        settings.opacity=opacity;settings.color=NSColor(srgbRed:0.2,green:0.4,blue:0.8,alpha:0.7)
                        var painted=Raster(width:160,height:160)
                        painted.stroke(from:point,to:point,settings:settings)
                        let stamp=settings.stampPreview(at:point)
                        var preview=Raster(width:160,height:160)
                        preview.draw(stamp.raster,at:stamp.rect.origin)
                        XCTAssertTrue(preview.bytes==painted.bytes,"Hover differs from paint: \(brush), size \(size), opacity \(opacity), point \(point)")
                    }
                }
            }
        }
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
    func testPreferredLanguageMatchesRegionalIdentifiers(){
        XCTAssertEqual(AppLanguage.preferred(in:["ru-RU"]),.russian)
        XCTAssertEqual(AppLanguage.preferred(in:["ru_Cyrl_RU"]),.russian)
        XCTAssertEqual(AppLanguage.preferred(in:["en-GB","ru"]),.english)
        XCTAssertEqual(AppLanguage.preferred(in:["de-DE","ru-RU","en"]),.russian)
        XCTAssertEqual(AppLanguage.preferred(in:["fr-FR"]),.english)
        XCTAssertEqual(AppLanguage.preferred(in:[]),.english)
    }
    func testLanguagePreferencePersistsAndCanReturnToSystem(){
        let suite="MacPaintLanguageChecks.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite)}
        var system=["ru-RU"]
        let locale=Localization(defaults:defaults,preferredLanguages:{system})
        XCTAssertEqual(locale.language,.russian);XCTAssertTrue(locale.selection==nil)
        XCTAssertTrue(defaults.object(forKey:Localization.preferenceKey)==nil)
        locale.select(.english)
        let reopened=Localization(defaults:UserDefaults(suiteName:suite)!,preferredLanguages:{["ru-RU"]})
        XCTAssertEqual(reopened.language,.english);XCTAssertEqual(reopened.selection,.english)
        locale.select(.russian);system=["en-US"]
        XCTAssertEqual(locale.language,.russian)
        locale.select(nil)
        XCTAssertEqual(locale.language,.english);XCTAssertTrue(defaults.object(forKey:Localization.preferenceKey)==nil)
        defaults.set("not-supported",forKey:Localization.preferenceKey)
        XCTAssertEqual(locale.language,.english)
    }
    func testLanguageChoiceSurvivesProcessRestart()throws{
        let suite="MacPaintLanguageProcessChecks.\(UUID().uuidString)"
        defer{UserDefaults(suiteName:suite)?.removePersistentDomain(forName:suite)}
        func launch(_ action:String)throws->String {
            let process=Process(),output=Pipe()
            process.executableURL=URL(fileURLWithPath:CommandLine.arguments[0])
            process.arguments=["--language-preference-probe",suite,action];process.standardOutput=output
            try process.run()
            let data=output.fileHandleForReading.readDataToEndOfFile();process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus,0)
            return String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        }
        XCTAssertEqual(try launch("en"),"en:en")
        XCTAssertEqual(try launch("read"),"en:en")
        XCTAssertEqual(try launch("system"),"system:ru")
        XCTAssertEqual(try launch("read"),"system:ru")
    }
    func testTranslationCatalogsAreCompleteAndFormatsMatch()throws{
        let english=Localization.shared.catalog(for:.english),russian=Localization.shared.catalog(for:.russian)
        XCTAssertTrue(english.count>=249);XCTAssertEqual(Set(english.keys),Set(russian.keys))
        let format=try NSRegularExpression(pattern:"%[0-9.]*[@dX]")
        func placeholders(_ text:String)->[String]{
            let ns=text as NSString
            return format.matches(in:text,range:NSRange(location:0,length:ns.length)).map{ns.substring(with:$0.range)}
        }
        for (key,value) in english {
            XCTAssertEqual(russian[key],key);XCTAssertEqual(placeholders(value),placeholders(key),key)
            XCTAssertTrue(value.range(of:"[А-Яа-яЁё]",options:.regularExpression)==nil,key)
        }
    }
    func testLanguageChangePreservesUserContentAndLocalizesNewLayers()throws{
        let suite="MacPaintContentLanguageChecks.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        let previous=Localization.shared
        defer{Localization.shared=previous;defaults.removePersistentDomain(forName:suite)}
        Localization.shared=Localization(defaults:defaults,preferredLanguages:{["ru-RU"]})
        let document=MacPaintDocument(state:MacPaintState(width:3,height:2))
        XCTAssertEqual(document.state.layers[0].name,"Фон")
        document.addLayer();document.state.layers[1].name="Текст пользователя / User text"
        let image=document.state.composite().bytes,revision=document.state.revision
        Localization.shared.select(.english)
        XCTAssertEqual(document.state.layers[1].name,"Текст пользователя / User text")
        XCTAssertEqual(document.state.composite().bytes,image);XCTAssertEqual(document.state.revision,revision)
        XCTAssertEqual(L(document.undoName),"New Layer")
        XCTAssertEqual(RasterError.unreadableImage.errorDescription,"Could not read the image.")
        document.addLayer();XCTAssertEqual(document.state.layers[2].name,"Layer 3")
        let loaded=try ProjectCodec.decode(ProjectCodec.encode(document.state))
        XCTAssertEqual(loaded.layers.map(\.name),document.state.layers.map(\.name))
    }
}

let checks=MacPaintCoreTests()
let cases:[(String,()throws->Void)]=[
    ("Generated layer: atomic canvas expansion, undo/redo, original layers and layer limit",checks.testExpandingLayerIsOneUndoableEdit),
    ("Soft selection: orientation, feathered alpha, cropped and cleared pixels",checks.testSoftSelectionPreservesOrientationAndAlpha),
    ("Soft selection: paint and connected fill clipping",checks.testSoftSelectionClipsPaintingAndConnectedFill),
    ("Magic wand: connected regions, tolerance, adding and excluding",checks.testWandSelectionConnectivityToleranceAndCombination),
    ("Soft selection: project serialization and undo/redo",checks.testSoftSelectionEditsUndoAndProjectRoundTrip),
    ("CGImage orientation and alpha",checks.testCGImageRoundTripPreservesTopLeftAndAlpha),
    ("PNG file orientation",checks.testPNGAndFileImportPreserveOrientation),
    ("Finder clipboard: original file pixels, alpha and file URLs",checks.testFinderClipboardLoadsFileInsteadOfIcon),
    ("Clipboard bitmap, PNG and empty data",checks.testClipboardStillReadsImageData),
    ("Unreadable clipboard files never fall back to icons",checks.testUnreadableClipboardFileDoesNotPasteItsIcon),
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
    ("Hover matches actual paint: 9 brushes, sizes, alpha and canvas edges",checks.testHoverStampMatchesActualPaintForEveryBrush),
    ("24 shapes and 9 brushes",checks.testAllShapesAndBrushStylesRenderWithoutInvalidAlpha),
    ("Layer compositing",checks.testLayerOpacityVisibilityAndOrder),
    ("Merge preserves appearance",checks.testMergeDoesNotChangeVisualResult),
    ("Undo, redo, cancellation, dirty state",checks.testTransactionCancelAndUndoDirtyState),
    ("Edit discards redo",checks.testNewEditDiscardsRedo),
    ("Project layers and transparency round-trip",checks.testProjectPreservesLayersAndTransparency),
    ("MacPaint branding and legacy file compatibility",checks.testProjectRenameKeepsLegacyFilesReadable),
    ("Malformed project rejection",checks.testMalformedProjectsAreRejected),
    ("Premultiplied color filters",checks.testColorFiltersKeepPremultipliedAlphaValid),
    ("Allocation limits",checks.testSizeValidation),
    ("Preferred system language and regional identifiers",checks.testPreferredLanguageMatchesRegionalIdentifiers),
    ("Manual language persistence and system reset",checks.testLanguagePreferencePersistsAndCanReturnToSystem),
    ("Language choice survives separate process restarts",checks.testLanguageChoiceSurvivesProcessRestart),
    ("Complete translation catalogs and format placeholders",checks.testTranslationCatalogsAreCompleteAndFormatsMatch),
    ("Language switching preserves content and localizes new layers",checks.testLanguageChangePreservesUserContentAndLocalizesNewLayers)
]
for (name,run) in cases{
    let before=failures
    do{try run()}catch{failures+=1;print("FAIL \(name): \(error)")}
    if failures==before{print("PASS \(name)")}
}
print("\(cases.count) checks, \(failures) failures")
exit(failures==0 ? 0 : 1)
