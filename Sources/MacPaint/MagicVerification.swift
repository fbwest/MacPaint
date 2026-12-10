import AppKit
import Vision
import MacPaintCore
#if canImport(ImagePlayground)
import ImagePlayground
#endif

/// Deterministic editing checks plus actual native OCR. Never requests a model download.
enum MagicVerification {
    struct Failure: Error, CustomStringConvertible { let description: String }
    @MainActor static func run(editor:EditorController,folder:URL) async throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var report=[String]()
        func expect(_ value:Bool,_ message:String) throws { if !value { throw Failure(description:message) } }
        func capture(_ view:NSView,_ name:String) throws {
            let root=view.window?.contentView ?? view
            root.layoutSubtreeIfNeeded();root.displayIfNeeded()
            guard let bitmap=root.bitmapImageRepForCachingDisplay(in:root.bounds) else {throw Failure(description:"Capture failed")}
            root.cacheDisplay(in:root.bounds,to:bitmap)
            guard let cg=bitmap.cgImage else {throw Failure(description:"PNG failed")}
            var background=Pixel.white
            (NSApp.appearance ?? root.effectiveAppearance).performAsCurrentDrawingAppearance {background=Pixel(color:NSColor.windowBackgroundColor.withAlphaComponent(1))}
            var image=Raster(width:cg.width,height:cg.height,fill:background);image.draw(try Raster(cgImage:cg))
            let rect=view.convert(view.bounds,to:root),scale=CGFloat(cg.width)/root.bounds.width
            let crop=CGRect(x:rect.minX*scale,y:(root.isFlipped ? rect.minY : root.bounds.height-rect.maxY)*scale,width:rect.width*scale,height:rect.height*scale)
            try image.cropped(to:crop).encoded(type:"png").write(to:folder.appendingPathComponent(name+".png"))
        }
        func fixture() -> MacPaintState {
            var state=MacPaintState(width:120,height:90)
            for y in 0..<90 {state.layers[0].raster.setPixel(x:60,y:y,Pixel(0,0,0))}
            return state
        }
        func click(_ point:CGPoint,modifiers:NSEvent.ModifierFlags=[]) throws {
            editor.window?.contentView?.layoutSubtreeIfNeeded()
            guard let window=editor.window else {throw Failure(description:"Window missing")}
            let viewPoint=CGPoint(x:editor.canvas.canvasOrigin.x+point.x*editor.canvas.zoom,y:editor.canvas.canvasOrigin.y+point.y*editor.canvas.zoom)
            let location=editor.canvas.convert(viewPoint,to:nil)
            guard let event=NSEvent.mouseEvent(with:.leftMouseDown,location:location,modifierFlags:modifiers,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) else {throw Failure(description:"Event missing")}
            editor.canvas.mouseDown(with:event)
        }
        func mouse(_ type:NSEvent.EventType,_ point:CGPoint) throws {
            guard let window=editor.window else {throw Failure(description:"Window missing")}
            let canvas=editor.canvas
            let location=canvas.convert(CGPoint(x:canvas.canvasOrigin.x+point.x*canvas.zoom,y:canvas.canvasOrigin.y+point.y*canvas.zoom),to:nil)
            guard let event=NSEvent.mouseEvent(with:type,location:location,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) else {throw Failure(description:"Mouse event missing")}
            switch type {
            case .leftMouseDown:canvas.mouseDown(with:event)
            case .leftMouseDragged:canvas.mouseDragged(with:event)
            default:canvas.mouseUp(with:event)
            }
        }
        func key(_ characters:String,_ code:UInt16) throws {
            guard let window=editor.window,let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:characters,charactersIgnoringModifiers:characters,isARepeat:false,keyCode:code) else {throw Failure(description:"Key event missing")}
            editor.canvas.keyDown(with:event)
        }
        func waitForMagic() async throws {
            for _ in 0..<1200 {
                if !editor.isBusy {return}
                try await Task.sleep(nanoseconds:25_000_000)
            }
            throw Failure(description:"Magic operation timed out")
        }
        var cancelledModals=0
        func cancelNextModal() -> Timer {
            let timer=Timer(timeInterval:0.05,repeats:true) { timer in
                MainActor.assumeIsolated {
                    guard let window=NSApp.modalWindow else {return}
                    NSApp.stopModal(withCode:.alertSecondButtonReturn);window.orderOut(nil)
                    cancelledModals += 1;timer.invalidate()
                }
            }
            RunLoop.main.add(timer,forMode:.modalPanel);RunLoop.main.add(timer,forMode:.common)
            return timer
        }
        for language in AppLanguage.allCases {
            Localization.shared.select(language)
            for dark in [false,true] {
                editor.window?.setContentSize(CGSize(width:1024,height:640))
                editor.setTheme(NSAppearance(named:dark ? .darkAqua : .aqua))
                editor.window?.contentView?.layoutSubtreeIfNeeded()
                try expect(editor.magicButtons.count==4,"Magic ribbon actions")
                guard let group=editor.magicButtons[0].superview?.superview?.superview,let root=editor.window?.contentView else {throw Failure(description:"Magic group missing")}
                let rect=group.convert(group.bounds,to:root)
                try expect(rect.minX>=0 && rect.maxX<=root.bounds.width,"Magic group visible at minimum width")
                for button in editor.magicButtons {
                    let frame=button.convert(button.bounds,to:group)
                    try expect(group.bounds.insetBy(dx:-1,dy:-1).contains(frame),"Magic button escaped group: \(button.title)")
                    try expect(button.image != nil || !button.title.isEmpty,"Missing button content")
                }
                let menu=editor.magicMenu()
                try expect(editor.toolButtons[.smartRemove]?.image != nil,"Smart Remove icon missing")
                try expect(menu.items.filter{!$0.isSeparatorItem}.count==14,"All Magic menu actions")
                try expect(menu.title==L("Магия"),"Magic localization")
                try capture(root,"magic-\(language.rawValue)-\(dark ? "dark" : "light")")
                try capture(group,"magic-group-\(language.rawValue)-\(dark ? "dark" : "light")")
            }
        }
        report.append("PASS Magic ribbon: position, visible Smart Remove control, 14 menu actions, English/Russian, minimum window, light/dark")

        var removalState=MacPaintState(width:120,height:90)
        for y in 0..<90 {for x in 0..<120 {
            removalState.layers[0].raster.setPixel(x:x,y:y,Pixel(UInt8(40+x),UInt8(60+y),140))
        }}
        for y in 27..<55 {for x in 47..<58 {removalState.layers[0].raster.setPixel(x:x,y:y,Pixel(250,0,240))}}
        editor.replaceDocument(removalState);editor.setZoom(3);try key("r",15)
        try expect(editor.tool == .smartRemove,"R did not select Smart Remove")
        editor.setBrushSize(24)
        let removalDocument=editor.paintDocument,removalOriginal=removalDocument.state.layers[0].raster.bytes
        try removalDocument.state.layers[0].raster.encoded(type:"png").write(to:folder.appendingPathComponent("removal-before.png"))
        try mouse(.leftMouseDown,CGPoint(x:52,y:30));try mouse(.leftMouseDragged,CGPoint(x:52,y:38))
        try expect(removalDocument.state.layers[0].raster.bytes==removalOriginal && !removalDocument.canUndo,"Removal overlay painted document before release")
        try capture(editor.canvas,"removal-stroke")
        // The last segment exists only in mouseUp; it must still be removed.
        try mouse(.leftMouseUp,CGPoint(x:52,y:52));try await waitForMagic()
        let removed=removalDocument.state.layers[0].raster
        for y in [30,40,52] {
            let p=removed.pixel(x:52,y:y)
            try expect(p.a==255 && abs(Int(p.r)-92)<8 && abs(Int(p.g)-(60+y))<8 && abs(Int(p.b)-140)<8,"Stroke did not reconstruct gradient at \(y): \(p)")
        }
        try expect(removed.pixel(x:90,y:70)==removalState.layers[0].raster.pixel(x:90,y:70),"Removal changed unpainted pixels")
        try removed.encoded(type:"png").write(to:folder.appendingPathComponent("removal-after.png"))
        try capture(editor.canvas,"removal-result")
        editor.undoAction(nil);try expect(removalDocument.state.layers[0].raster.bytes==removalOriginal && !removalDocument.canUndo,"Removal not undone in one step")
        editor.redoAction(nil);try expect(removalDocument.state.layers[0].raster.bytes==removed.bytes,"Removal redo differs")
        editor.undoAction(nil)
        try mouse(.leftMouseDown,CGPoint(x:52,y:30));try key("\u{1B}",53);try mouse(.leftMouseUp,CGPoint(x:52,y:52))
        try expect(!editor.isBusy && removalDocument.state.layers[0].raster.bytes==removalOriginal && !removalDocument.canUndo,"Esc during stroke modified document")
        try mouse(.leftMouseDown,CGPoint(x:52,y:30));try mouse(.leftMouseUp,CGPoint(x:52,y:52));try key("\u{1B}",53)
        try await waitForMagic()
        try expect(removalDocument.state.layers[0].raster.bytes==removalOriginal && !removalDocument.canUndo,"Esc during removal modified document")
        // Empty clipped strokes must not create an undo step or discard the selection.
        let selection=SelectionMask(width:120,height:90,values:(0..<10800).map{$0%120>80 ? 255:0})
        editor.canvas.applySelectionMask(selection)
        editor.smartRemove(points:[CGPoint(x:52,y:40)],size:24);try await waitForMagic()
        try expect(!removalDocument.canUndo && editor.canvas.selectionMask?.values==selection.values,"Clipped no-op changed history or selection")
        editor.canvas.cancelSelection()
        editor.smartRemove(points:[CGPoint(x:52,y:30),CGPoint(x:52,y:52)],size:24)
        removalDocument.perform("test") {$0.layers[0].raster.setPixel(x:0,y:0,Pixel(1,2,3))}
        try await waitForMagic()
        try expect(removalDocument.state.layers[0].raster.pixel(x:52,y:40)==Pixel(250,0,240),"Stale removal overwrote a newer edit")
        removalDocument.undo();try expect(!removalDocument.canUndo,"Stale removal created history")
        report.append("PASS Smart Remove: R shortcut, real canvas stroke and final segment, temporary overlay, opaque restored gradient, unchanged outside pixels, one undo/redo, Esc during stroke/processing, clipped no-op, preserved selection and stale-result rejection")

        let originalMask=SelectionMask(width:16,height:1,values:[UInt8](repeating:200,count:8)+[UInt8](repeating:0,count:8))
        let expandedMask=SelectionMask(width:16,height:1,values:[UInt8](repeating:200,count:8)+[UInt8](repeating:255,count:8))
        var refinements=MagicSelectionRefinements(originalMask)
        let expanded=try refinements.apply(expandedMask,at:CGPoint(x:12,y:0),including:true)
        for _ in 0..<32 {
            try expect(refinements.cachedResult(at:CGPoint(x:12,y:0),including:true)?.values==expanded.values,"Duplicate include changed soft alpha")
            try expect(refinements.cachedResult(at:CGPoint(x:14,y:0),including:false)?.values==originalMask.values,"Exclude did not exactly restore the original soft mask")
            try expect(refinements.cachedResult(at:CGPoint(x:12,y:0),including:true)?.values==expanded.values,"Re-include did not restore the same mask")
        }
        _=refinements.cachedResult(at:CGPoint(x:12,y:0),including:false)
        let trimmedMask=SelectionMask(width:16,height:1,values:[UInt8](repeating:120,count:8)+[UInt8](repeating:0,count:8))
        _=try refinements.apply(trimmedMask,at:CGPoint(x:1,y:0),including:false)
        try expect(refinements.cachedResult(at:CGPoint(x:6,y:0),including:true)?.values==originalMask.values,"Soft exclusion was not reversible from another pixel in the region")
        report.append("PASS reversible refinement history: 32 include/exclude cycles, identical soft alpha, nearby clicks and restoring trimmed edges")

        let sparse=MagicImageProcessor.scribblePoints([CGPoint(x:10,y:20),CGPoint(x:90,y:20)],size:20,width:100,height:100)
        let dense=MagicImageProcessor.scribblePoints([10,30,50,70,90].map{CGPoint(x:$0,y:20)},size:20,width:100,height:100)
        try expect(sparse==dense && sparse.count<=13,"Brush samples depend on event density or exceed their bound")
        try expect(sparse.contains(CGPoint(x:50,y:10)) && sparse.contains(CGPoint(x:50,y:30)) && sparse.contains(CGPoint(x:0,y:20)) && sparse.contains(CGPoint(x:99,y:20)),"Brush width/end caps or canvas clipping lost")
        let dot=MagicImageProcessor.scribblePoints([CGPoint(x:50,y:50)],size:20,width:100,height:100)
        try expect([CGPoint(x:40,y:50),CGPoint(x:60,y:50),CGPoint(x:50,y:40),CGPoint(x:50,y:60)].allSatisfy{dot.contains($0)},"Single-click smart brush lost its circular footprint")
        report.append("PASS smart brush samples: event-density independence, width/end caps, single-click footprint, clipped coordinates and bounded work")

        var bounded=MagicSelectionRefinements(SelectionMask(width:64,height:1,values:[UInt8](repeating:0,count:64)))
        for i in 0..<13 {
            var coverage=[UInt8](repeating:0,count:64);coverage[i*4]=255
            _=try bounded.apply(SelectionMask(width:64,height:1,values:coverage),at:CGPoint(x:i*4,y:0),including:true)
        }
        let fullMask=bounded.result.values
        var extra=[UInt8](repeating:0,count:64);extra[56]=255
        var rejected=false
        do {_=try bounded.apply(SelectionMask(width:64,height:1,values:extra),at:CGPoint(x:56,y:0),including:true)}
        catch MagicError.refinementLimit {rejected=true}
        try expect(rejected && bounded.result.values==fullMask,"Refinement limit partially changed the mask")
        _=bounded.cachedResult(at:CGPoint(x:0,y:0),including:false)
        _=try bounded.apply(SelectionMask(width:64,height:1,values:extra),at:CGPoint(x:56,y:0),including:true)
        try expect(bounded.result.values[56]==255 && bounded.result.values[0]==0,"Inactive cached edits were not reclaimed")
        report.append("PASS bounded refinement cache: rejected edits preserve mask, inactive edits free capacity")

        for language in AppLanguage.allCases {
            Localization.shared.select(language)
            editor.replaceDocument(fixture());editor.setTool(.magicWand)
            let revision=editor.paintDocument.state.revision
            var completed=false
            editor.runMagic(message:L("Выделение объекта… При первом запуске может загружаться модель."),operation: { _ -> Bool in
                // A cancelled framework request need not throw Swift's CancellationError.
                throw Failure(description:"GenerateIterativeSegmentationRequest was cancelled.")
            }) { _,_,_ in completed=true }
            guard let window=editor.window,
                  let escape=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"\u{1B}",charactersIgnoringModifiers:"\u{1B}",isARepeat:false,keyCode:53) else {throw Failure(description:"Escape event missing")}
            editor.canvas.keyDown(with:escape)
            try await waitForMagic()
            try expect(!completed && editor.magicTask == nil,"Cancelled request completed or retained its task")
            try expect(editor.window?.attachedSheet == nil && NSApp.modalWindow == nil,"Cancellation displayed an error alert")
            try expect(editor.statusLabel.stringValue==L("Операция отменена"),"Cancellation status is not localized")
            try expect(editor.paintDocument.state.revision==revision && !editor.paintDocument.canUndo,"Cancellation changed document/history")
        }
        report.append("PASS Esc cancellation with a framework-specific error: no alert, localized status, unchanged document/history, English/Russian")

        editor.replaceDocument(fixture());editor.setZoom(4);editor.setTool(.magicWand)
        let document=editor.paintDocument,original=document.state.layers[0].raster.bytes
        try click(CGPoint(x:20,y:20));try await waitForMagic()
        try expect(editor.canvas.selectionMask?.contains(CGPoint(x:20,y:20)) == true,"Wand selected clicked region")
        try expect(editor.canvas.selectionMask?.contains(CGPoint(x:90,y:20)) == false,"Wand crossed barrier")
        try click(CGPoint(x:90,y:20),modifiers:.shift);try await waitForMagic()
        try expect(editor.canvas.selectionMask?.contains(CGPoint(x:20,y:20)) == true && editor.canvas.selectionMask?.contains(CGPoint(x:90,y:20)) == true,"Shift adds selection: \(String(describing:editor.canvas.selectionMask?.bounds)), left=\(String(describing:editor.canvas.selectionMask?.contains(CGPoint(x:20,y:20)))), right=\(String(describing:editor.canvas.selectionMask?.contains(CGPoint(x:90,y:20)))), status=\(editor.statusLabel.stringValue)")
        try click(CGPoint(x:20,y:20),modifiers:.option);try await waitForMagic()
        try expect(editor.canvas.selectionMask?.contains(CGPoint(x:20,y:20)) == false && editor.canvas.selectionMask?.contains(CGPoint(x:90,y:20)) == true,"Option excludes selection")
        try expect(document.state.layers[0].raster.bytes==original && !document.canUndo,"Selection must not modify pixels/history")
        report.append("PASS real canvas wand clicks: connectivity, Shift/Option refinement, unchanged document/history")

        var values=[UInt8](repeating:0,count:120*90)
        for y in 8..<40 {for x in 12..<36 {values[y*120+x] = x==12 ? 128 : 255}}
        let mask=SelectionMask(width:120,height:90,values:values)
        editor.canvas.applySelectionMask(mask)
        editor.canvas.liftSelection();editor.canvas.commitFloating()
        try expect(document.state.layers[0].raster.bytes==original && !document.canUndo,"Unmoved soft selection loses edge alpha")
        try expect(editor.canvas.selectionMask?.values==mask.values,"Unmoved object selection became a rectangle")
        editor.canvas.applySelectionMask(mask);editor.canvas.liftSelection();editor.canvas.cancelSelection()
        try expect(document.state.layers[0].raster.bytes==original && !document.canUndo,"Cancel soft selection restores source")
        editor.canvas.applySelectionMask(mask)
        _=editor.canvas.transformSelection {raster in var result=raster;result.colorFilter("invert");return result}
        editor.canvas.finishEditing()
        try expect(document.state.layers[0].raster.pixel(x:12,y:8).a==255 && document.state.layers[0].raster.pixel(x:13,y:8).a==255,"In-place masked filter loses source alpha")
        editor.undoAction(nil);try expect(document.state.layers[0].raster.bytes==original,"Undo masked filter")
        editor.canvas.applySelectionMask(mask);editor.objectToLayerAction(nil)
        try expect(document.state.layers.count==2,"Object layer created")
        try expect(document.state.layers[1].raster.pixel(x:12,y:8).a==128 && document.state.layers[1].raster.pixel(x:0,y:0).a==0,"Object layer keeps coordinates and soft alpha")
        editor.undoAction(nil);try expect(document.state.layers.count==1 && document.state.layers[0].raster.bytes==original,"Undo object layer")
        report.append("PASS soft selections: unchanged commit/cancel, in-place filter alpha, object-to-layer alignment/alpha and undo")

        editor.canvas.applySelectionMask(mask)
        let snapshot=MagicSnapshot(editor:editor),processor=editor.magicProcessor
        let cutout=try await processor.renderBackground(raster:snapshot.raster,mask:mask,effect:.transparent)
        let erased=try await processor.renderBackground(raster:snapshot.raster,mask:mask,effect:.erase)
        let colored=try await processor.renderBackground(raster:snapshot.raster,mask:mask,effect:.color(Pixel(20,40,180)))
        let replacement=try await processor.renderBackground(raster:snapshot.raster,mask:mask,effect:.image(Raster(width:4,height:8,fill:Pixel(20,150,60))))
        let blurred=try await processor.renderBackground(raster:snapshot.raster,mask:mask,effect:.blur(8))
        try expect(cutout.pixel(x:12,y:8).a==128 && cutout.pixel(x:0,y:0).a==0,"Background removal mask")
        try expect(erased.pixel(x:20,y:20).a==0 && erased.pixel(x:0,y:0).a==255,"Erase to transparency")
        try expect(colored.pixel(x:0,y:0)==Pixel(20,40,180) && colored.pixel(x:20,y:20) == .white,"Background color and foreground protection")
        try expect(replacement.pixel(x:0,y:0)==Pixel(20,150,60),"Replacement background")
        try expect(blurred.pixel(x:60,y:70).r>0 && blurred.pixel(x:20,y:20) == .white,"Background blur and foreground protection")
        report.append("PASS native background processing: cutout, erase, color, aspect-fill replacement, blur, protected foreground")

        let previewTimer=cancelNextModal()
        editor.backgroundMagic(.transparent,titleKey:"Удалить фон")
        try await waitForMagic();previewTimer.invalidate()
        try expect(cancelledModals==1,"Background preview cancellation was not exercised")
        try expect(editor.statusLabel.stringValue==editor.magicToolHint,"Preview cancellation left a processing status")
        try expect(document.state.layers[0].raster.bytes==original && !document.canUndo,"Preview cancellation changed document/history")
        report.append("PASS background action cancellation clears processing status and leaves document/history unchanged")

        let alert=editor.makeMagicPreview(result:cutout,snapshot:snapshot,titleKey:"Удалить фон")
        var captured=false,captureError:Error?
        let timer=Timer(timeInterval:0.2,repeats:false) { _ in
            MainActor.assumeIsolated {
            do {if let view=NSApp.modalWindow?.contentView {try capture(view,"magic-preview");captured=true}}
            catch {captureError=error}
            NSApp.stopModal(withCode:.cancel);NSApp.modalWindow?.orderOut(nil)
            }
        }
        RunLoop.main.add(timer,forMode:.modalPanel);RunLoop.main.add(timer,forMode:.common)
        _=alert.runModal();timer.invalidate()
        if let captureError {throw captureError}
        try expect(captured,"Background preview displayed")
        try expect(document.state.layers[0].raster.bytes==original && !document.canUndo,"Preview cancellation changes nothing")
        editor.applyMagicResult(cutout,snapshot:snapshot,titleKey:"Удалить фон",newLayer:true)
        try expect(document.state.layers.count==2 && !document.state.layers[0].visible && document.state.layers[1].visible,"Nondestructive background result")
        editor.undoAction(nil)
        try expect(document.state.layers.count==1 && document.state.layers[0].visible && document.state.layers[0].raster.bytes==original,"Background undo restores visibility and source")
        let stale=MagicSnapshot(editor:editor)
        editor.replaceDocument(document.state)
        editor.applyMagicResult(cutout,snapshot:stale,titleKey:"Удалить фон",newLayer:false)
        try expect(editor.paintDocument.state.layers[0].raster.bytes==original && !editor.paintDocument.canUndo,"Stale async result applied to another document")
        report.append("PASS before/after preview cancellation, hidden-original copy, undo, stale-document protection")

        var textImage=Raster(width:800,height:180,fill:.white)
        textImage.text("MacPaint Magic 2026",rect:CGRect(x:20,y:20,width:760,height:130),font:.systemFont(ofSize:56,weight:.bold),color:.black)
        let text=try await processor.recognizeText(image:textImage.image())
        try expect(text.contains("MacPaint") && text.contains("2026"),"Native OCR result: \(text)")
        try text.write(to:folder.appendingPathComponent("recognized-text.txt"),atomically:true,encoding:.utf8)
        report.append("PASS actual Apple Vision OCR on rendered image")

        var textState=MacPaintState(width:textImage.width,height:textImage.height)
        textState.layers[0].raster=textImage
        editor.replaceDocument(textState)
        let textRevision=editor.paintDocument.state.revision,ocrTimer=cancelNextModal()
        editor.recognizeTextAction(nil)
        try await waitForMagic();ocrTimer.invalidate()
        try expect(cancelledModals==2,"OCR result Close was not exercised")
        try expect(editor.statusLabel.stringValue==editor.magicToolHint,"Closing OCR left a processing status")
        try expect(editor.paintDocument.state.revision==textRevision && !editor.paintDocument.canUndo,"Closing OCR changed document/history")
        report.append("PASS real OCR result dialog Close clears processing status without changing document/history")

        editor.replaceDocument(MacPaintState(width:1152,height:720));editor.setZoom(1.0444)
        let generatedDocument=editor.paintDocument,generatedSource=generatedDocument.state.layers[0].raster.bytes
        let generated=Raster(width:2048,height:2048,fill:Pixel(230,110,40))
        editor.addGeneratedImage(generated)
        try expect(generatedDocument.state.width==2048 && generatedDocument.state.height==2048 && generatedDocument.state.layers.count==2,"Generated image did not expand canvas/add a layer")
        try expect(generatedDocument.state.layers[1].raster.bytes==generated.bytes,"Generated image lost pixels")
        let viewport=editor.scroll.contentSize
        try expect(2048*editor.canvas.zoom<=viewport.width && 2048*editor.canvas.zoom<=viewport.height,"Generated image does not fit the viewport")
        try capture(editor.window!.contentView!,"generated-image-fit")
        editor.undoAction(nil)
        try expect(generatedDocument.state.width==1152 && generatedDocument.state.height==720 && generatedDocument.state.layers.count==1,"One undo did not restore original canvas/layers")
        try expect(generatedDocument.state.layers[0].raster.bytes==generatedSource && !generatedDocument.canUndo && !generatedDocument.isDirty,"Generated image undo changed original pixels or left an extra edit")
        editor.redoAction(nil)
        try expect(generatedDocument.state.width==2048 && generatedDocument.state.height==2048 && generatedDocument.state.layers.count==2 && generatedDocument.state.layers[1].raster.bytes==generated.bytes,"Generated image redo did not restore the result")
        report.append("PASS generated image: 2048x2048 result fits window; one undo restores 1152x720 canvas, original pixels and layers; redo restores result")

        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            let request=GenerateIterativeSegmentationRequest(seedPoint:NormalizedPoint(x:0.5,y:0.5))
            request.qualityLevel = .accurate
            switch await request.assetStatus {
            case .ready: report.append("INFO iterative selection model is installed; point/box/brush API compiled and availability checked")
            case .notReady,.downloading: report.append("SKIP iterative model inference: Apple model requires download; verification never initiates downloads")
            case let .error(error): report.append("SKIP iterative model inference: \(error.localizedDescription)")
            @unknown default: report.append("SKIP iterative model inference: unknown model status")
            }
        }
        #endif
        #if canImport(ImagePlayground)
        if #available(macOS 15.1, *),EditorController.imagePlaygroundAvailable {
            let revision=editor.paintDocument.state.revision,layerCount=editor.paintDocument.state.layers.count
            editor.generateImageAction(nil)
            try await Task.sleep(nanoseconds:500_000_000)
            guard let presenter=editor.magicPlayground as? MagicPlaygroundPresenter,
                  let sheet=editor.window?.attachedSheet,let content=sheet.contentView else {throw Failure(description:"Image Playground sheet did not open")}
            try capture(content,"image-playground")
            presenter.imagePlaygroundViewControllerDidCancel(presenter.playground)
            try expect(!editor.isBusy && editor.magicPlayground == nil,"Image Playground cancellation did not release editor")
            try expect(editor.paintDocument.state.revision==revision && editor.paintDocument.state.layers.count==layerCount,"Image Playground cancellation changed document")
            report.append("PASS actual Image Playground system sheet opens and cancels without changing the document; no image generation requested")
        } else { report.append("SKIP Image Playground presentation: system reports unavailable") }
        #else
        report.append("SKIP Image Playground presentation: framework unavailable in this SDK")
        #endif
        editor.paintDocument.markSaved();editor.recoveryWork?.cancel()
        try (report.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("magic-checks.txt"),atomically:true,encoding:.utf8)
        print(report.joined(separator:"\n"))
    }
}
