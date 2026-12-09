import AppKit
import MacPaintCore

/// Rendering regression checks on real AppKit views. Run only with --visual-checks.
enum VisualVerification {
    enum Failure: Error { case layout(String) }
    static func run(editor:EditorController,folder:URL)throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try verifyToolPreview(editor:editor,folder:folder)
        try verifyCanvasScrolling(editor:editor)
        editor.replaceDocument(DemoArtwork.make())
        let window=editor.window!
        var report=["PASS tool previews: color/size/opacity, pencil, eraser, zoom, hover exit, modifiers and document integrity"]
        report.append("PASS native canvas: image orientation, checker anchoring, no image uploads while scrolling/zooming, viewport overlay, inline text, edit/cancel and unchanged layout")
        let cases:[(String,NSSize,Bool,MacPaintTool,Bool,Bool)]=[
            ("main-light",NSSize(width:1340,height:860),false,.brush,true,false),
            ("minimum-light",NSSize(width:1024,height:612),false,.brush,true,false),
            ("text-minimum",NSSize(width:1024,height:612),false,.text,true,false),
            ("selection-minimum",NSSize(width:1024,height:612),false,.select,true,false),
            ("layers-hidden",NSSize(width:1024,height:612),false,.brush,false,false),
            ("main-dark",NSSize(width:1340,height:860),true,.brush,true,false),
            ("minimum-dark",NSSize(width:1024,height:612),true,.text,true,false),
            ("rulers-grid",NSSize(width:1340,height:860),false,.pencil,true,true),
            ("wide-light",NSSize(width:1660,height:980),false,.brush,true,false)
        ]
        for (name,size,dark,tool,layers,grid) in cases {
            window.setContentSize(size)
            editor.setTheme(NSAppearance(named:dark ? .darkAqua : .aqua))
            if editor.sidebar.isHidden == layers { editor.toggleLayers(nil) }
            editor.setTool(tool)
            editor.canvas.showGrid=grid;editor.canvas.showRulers=grid
            window.contentView?.layoutSubtreeIfNeeded()
            if grid {editor.setZoom(4)} else {editor.fitAction(nil)}
            window.displayIfNeeded()
            let root=window.contentView!
            guard root.frame.width>0,editor.scroll.frame.width>0 else {throw Failure.layout(name)}
            try capture(root,to:folder.appendingPathComponent(name+".png"))
            report.append("PASS "+name)
        }
        // A long imported/duplicated name must not affect card widths or the visibility button.
        editor.paintDocument.state.layers[editor.paintDocument.state.layers.count-1].name=String(repeating:"Очень длинное имя слоя — копия ",count:20)
        for dark in [false,true] {
            editor.setTheme(NSAppearance(named:dark ? .darkAqua : .aqua))
            window.setContentSize(NSSize(width:1024,height:612))
            window.contentView?.layoutSubtreeIfNeeded()
            let rows=editor.layerStack.arrangedSubviews
            for row in rows {
                row.layoutSubtreeIfNeeded()
                guard abs(row.frame.width-(editor.layerStack.bounds.width-16))<1,
                      abs(row.frame.minX-8)<1,
                      let eye=row.subviews.last as? NSButton,
                      eye.frame.maxX<=row.bounds.width-8,
                      let details=row.subviews.dropFirst().first as? NSStackView,
                      let label=details.arrangedSubviews.first as? NSTextField,
                      label.alignmentRect(forFrame:label.frame).width<=details.bounds.width+1,
                      details.frame.maxX<eye.frame.minX else {
                    throw Failure.layout("Long layer name escaped its fixed card bounds: row=\(row.frame), stack=\(editor.layerStack.bounds), children=\(row.subviews.map{String(describing:type(of:$0))+String(describing:$0.frame)})")
                }
            }
            try capture(editor.sidebar,to:folder.appendingPathComponent(dark ? "long-layer-dark.png" : "long-layer-light.png"))
            report.append("PASS fixed-width long layer names, "+(dark ? "dark" : "light"))
        }
        editor.setTheme(NSAppearance(named:.aqua))
        for dark in [false,true] {
            editor.setTheme(NSAppearance(named:dark ? .darkAqua : .aqua))
            let (panel,picker,target)=editor.makeExportPanel()
            guard let accessory=panel.accessoryView as? PanelAccessoryView else {throw Failure.layout("Export accessory missing")}
            accessory.appearance=NSAppearance(named:dark ? .darkAqua : .aqua)
            for i in ExportFormatTarget.extensions.indices {
                picker.selectItem(at:i);target.changed(picker)
                for width:CGFloat in [420,560,760] {
                    accessory.setFrameSize(NSSize(width:width,height:accessory.frame.height))
                    accessory.layoutSubtreeIfNeeded()
                    let control=picker.superview!.convert(picker.alignmentRect(forFrame:picker.frame),to:accessory)
                    guard control.minX>=24,control.maxX<=width-23,control.minY>=11,control.maxY<=accessory.bounds.height-11,
                          !accessory.content.hasAmbiguousLayout else {
                        throw Failure.layout("Export format \(i), width \(width), control=\(control), accessory=\(accessory.bounds), content=\(accessory.content.frame), ambiguous=\(accessory.content.hasAmbiguousLayout)")
                    }
                }
            }
            picker.selectItem(at:0);target.changed(picker)
            accessory.setFrameSize(NSSize(width:420,height:accessory.frame.height))
            accessory.layoutSubtreeIfNeeded()
            try capture(accessory,to:folder.appendingPathComponent(dark ? "export-accessory-dark.png" : "export-accessory-light.png"))
            report.append("PASS export accessory: 6 formats × 3 widths, "+(dark ? "dark" : "light"))
        }
        for dark in [false,true] {
            editor.setTheme(NSAppearance(named:dark ? .darkAqua : .aqua))
            for (name,action) in [("dialog-new",{editor.newAction(nil)}),("dialog-resize",{editor.showResize(scale:true)}),("dialog-canvas",{editor.showResize(scale:false)}),("dialog-skew",{editor.skewAction(nil)}),("dialog-rotate",{editor.rotateAngleAction(nil)}),("dialog-rename",{editor.renameLayerAction(nil)}),("dialog-help",{editor.helpAction(nil)})] {
                var captureError:Error?
                var captured=false
                let timer=Timer(timeInterval:0.3,repeats:false) { _ in
                    guard let modal=NSApp.modalWindow,let content=modal.contentView else {NSApp.abortModal();return}
                    modal.displayIfNeeded()
                    do {try capture(content,to:folder.appendingPathComponent(name+(dark ? "-dark" : "")+".png"));captured=true}
                    catch {captureError=error}
                    NSApp.stopModal(withCode:.cancel);modal.orderOut(nil)
                }
                RunLoop.main.add(timer,forMode:.modalPanel)
                RunLoop.main.add(timer,forMode:.common)
                action()
                timer.invalidate()
                if let captureError {throw captureError}
                if !captured {throw Failure.layout(name+" did not present a modal window")}
                report.append("PASS "+name)
            }
        }
        let colorPanel=NSColorPanel.shared
        for dark in [false,true] {
            editor.setTheme(NSAppearance(named:dark ? .darkAqua : .aqua))
            for secondary in [false,true] {
                editor.settings.color = .black;editor.settings.secondary = .black
                colorPanel.mode = .wheel
                editor.chooseColor(secondary:secondary)
                guard colorPanel.mode == .wheel,
                      Pixel(color:colorPanel.color)==Pixel(color:.black),
                      Pixel(color:editor.settings.color)==Pixel(color:.black),
                      Pixel(color:editor.settings.secondary)==Pixel(color:.black) else {
                    throw Failure.layout("Black color panel must preserve wheel mode and both paint colors")
                }
                colorPanel.displayIfNeeded()
                if let content=colorPanel.contentView {
                    try capture(content,to:folder.appendingPathComponent("color-black-"+(secondary ? "secondary" : "primary")+(dark ? "-dark" : "-light")+".png"))
                }
                // Native picker edits must reach the requested primary/secondary color.
                colorPanel.color = .red;editor.colorChanged(colorPanel)
                guard Pixel(color:secondary ? editor.settings.secondary : editor.settings.color)==Pixel(color:.red),
                      Pixel(color:secondary ? editor.settings.color : editor.settings.secondary)==Pixel(color:.black) else {
                    throw Failure.layout("Color panel updated the wrong paint color")
                }
            }
            editor.settings.color = .red
            colorPanel.mode = .wheel;editor.chooseColor(secondary:false)
            guard colorPanel.mode == .wheel else {throw Failure.layout("Nonblack wheel mode changed")}
            colorPanel.mode = .crayon;editor.settings.color = .black;editor.chooseColor(secondary:false)
            guard colorPanel.mode == .crayon else {throw Failure.layout("Explicit non-wheel picker changed")}
            colorPanel.orderOut(nil)
            report.append("PASS black color picker: primary/secondary, color preservation, editing, wheel and alternate modes, "+(dark ? "dark" : "light"))
        }
        editor.paintDocument.markSaved();editor.recoveryWork?.cancel()
        report.append("PASS 9 window states + 2 long-name layouts + 36 export accessory layouts + 14 alert dialogs")
        try (report.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("visual-checks.txt"),atomically:true,encoding:.utf8)
    }
    private static func verifyToolPreview(editor:EditorController,folder:URL)throws {
        let canvas=editor.canvas,window=editor.window!
        editor.replaceDocument(MacPaintState(width:400,height:320))
        window.makeKeyAndOrderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded();editor.setZoom(1)
        editor.setTool(.brush);editor.settings.brush = .round
        editor.settings.size=40;editor.settings.color = .red;editor.settings.opacity=0.5
        let point=CGPoint(x:160,y:150)
        func event(_ type:NSEvent.EventType = .mouseMoved,at p:CGPoint=point,flags:NSEvent.ModifierFlags=[])->NSEvent {
            let location=canvas.convert(CGPoint(x:canvas.canvasOrigin.x+p.x*canvas.zoom,y:canvas.canvasOrigin.y+p.y*canvas.zoom),to:nil)
            return NSEvent.mouseEvent(with:type,location:location,modifierFlags:flags,timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        }
        func snapshot()throws->Raster {
            canvas.displayIfNeeded()
            guard let bitmap=canvas.bitmapImageRepForCachingDisplay(in:canvas.bounds) else{throw RasterError.encodingFailed}
            canvas.cacheDisplay(in:canvas.bounds,to:bitmap)
            guard let image=bitmap.cgImage else{throw RasterError.encodingFailed}
            return try Raster(cgImage:image)
        }
        func pixel(_ image:Raster,_ p:CGPoint)->Pixel {
            let x=(canvas.canvasOrigin.x+p.x*canvas.zoom)*CGFloat(image.width)/canvas.bounds.width
            let y=(canvas.canvasOrigin.y+p.y*canvas.zoom)*CGFloat(image.height)/canvas.bounds.height
            return image.pixel(x:Int(x),y:Int(y))
        }
        func require(_ value:Bool,_ message:String)throws {if !value{throw Failure.layout("Tool preview: "+message)}}
        canvas.clearToolPreview()
        let baseline=try snapshot(),original=editor.paintDocument.state.layers[0].raster.bytes
        let revision=editor.paintDocument.state.revision
        canvas.mouseMoved(with:event())
        let red=try snapshot(),redCenter=pixel(red,point)
        try capture(canvas,to:folder.appendingPathComponent("preview-brush-red.png"))
        try require(Int(redCenter.r)>Int(redCenter.g)+40 && redCenter.g>60,"red half-opacity stamp missing: key=\(window.isKeyWindow), center=\(redCenter)")
        try require(pixel(red,CGPoint(x:point.x+25,y:point.y))==pixel(baseline,point),"brush size mismatch")
        editor.settings.color = .blue;editor.setBrushSize(80)
        let blue=try snapshot(),blueCenter=pixel(blue,point)
        try require(Int(blueCenter.b)>Int(blueCenter.r)+40 && pixel(blue,CGPoint(x:point.x+30,y:point.y)) != pixel(baseline,point),"stationary color/size update missing")
        editor.settings.opacity=0
        try require(try snapshot().bytes==baseline.bytes,"zero-opacity stamp must be invisible")
        editor.settings.opacity=0.5
        canvas.mouseMoved(with:event(at:CGPoint(x:-10,y:100)))
        try require(try snapshot().bytes==baseline.bytes,"preview outside canvas")
        canvas.mouseMoved(with:event());canvas.mouseExited(with:event())
        try require(try snapshot().bytes==baseline.bytes,"preview remained after mouse exit")
        canvas.mouseMoved(with:event(flags:.option))
        try require(try snapshot().bytes==baseline.bytes,"preview remained while sampling color")
        canvas.mouseMoved(with:event())
        let space=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:" ",charactersIgnoringModifiers:" ",isARepeat:false,keyCode:49)!
        canvas.keyDown(with:space)
        try require(try snapshot().bytes==baseline.bytes,"preview remained while panning")
        canvas.keyUp(with:space)
        editor.setTool(.fill)
        try require(try snapshot().bytes==baseline.bytes,"preview remained for fill tool")
        editor.setTool(.pencil);canvas.mouseMoved(with:event())
        let pencil=try snapshot()
        try require(pixel(pencil,point) != pixel(baseline,point) && pixel(pencil,CGPoint(x:point.x+5,y:point.y))==pixel(baseline,point),"pencil footprint differs from its effective size")
        try capture(canvas,to:folder.appendingPathComponent("preview-pencil.png"))
        editor.setTool(.eraser);editor.setBrushSize(40)
        let eraser=try snapshot()
        try require(pixel(eraser,point)==pixel(baseline,point),"eraser outline filled the center")
        try require(pixel(eraser,CGPoint(x:point.x-20,y:point.y+15)) != pixel(baseline,point),"square eraser edge missing")
        try capture(canvas,to:folder.appendingPathComponent("preview-eraser.png"))
        editor.setZoom(2);canvas.mouseMoved(with:event())
        let enlarged=try snapshot()
        try require(pixel(enlarged,CGPoint(x:point.x-20,y:point.y+15)) != pixel(enlarged,point),"eraser outline did not follow zoom")
        try require(editor.paintDocument.state.layers[0].raster.bytes==original && editor.paintDocument.state.revision==revision && !editor.paintDocument.isDirty,"hover changed document/history")
        // A click must erase the corners inside the square, and preserve pixels just outside it.
        canvas.mouseDown(with:event(.leftMouseDown));canvas.mouseUp(with:event(.leftMouseUp))
        let erased=editor.paintDocument.state.layers[0].raster
        try require(erased.pixel(x:142,y:132).a==0 && erased.pixel(x:139,y:150) == .white,"actual eraser does not match square outline")
        editor.undoAction(nil)
        try require(editor.paintDocument.state.layers[0].raster.bytes==original,"undo did not restore eraser stroke")
        canvas.clearToolPreview();editor.settings=DrawingSettings();editor.paintDocument.markSaved();editor.recoveryWork?.cancel()
    }
    private static func verifyCanvasScrolling(editor:EditorController)throws {
        func require(_ value:Bool,_ message:String)throws {if !value{throw Failure.layout("Canvas scrolling: "+message)}}
        let canvas=editor.canvas,clip=editor.scroll.contentView
        editor.replaceDocument(MacPaintState(width:2400,height:1350,transparent:true));editor.setTool(.select);editor.setZoom(1)
        func snapshot(_ rect:CGRect)throws->Raster {
            canvas.updateLayer();editor.window?.displayIfNeeded()
            guard let layer=canvas.layer else{throw RasterError.encodingFailed}
            var raster=Raster(width:Int(rect.width),height:Int(rect.height))
            raster.withContext { c in
                c.translateBy(x:-rect.minX,y:-rect.minY);layer.render(in:c)
            }
            return raster
        }
        let region=CGRect(x:1500,y:900,width:120,height:100)
        clip.scroll(to:region.origin);editor.scroll.reflectScrolledClipView(clip)
        let checker=try snapshot(region)
        try require(checker.pixel(x:5,y:5) != checker.pixel(x:15,y:5),"native checker is missing")
        clip.scroll(to:CGPoint(x:clip.bounds.minX-20,y:clip.bounds.minY-20));editor.scroll.reflectScrolledClipView(clip)
        try require(try snapshot(region).bytes==checker.bytes,"checker moved relative to document pixels")

        var source=Raster(width:400,height:300)
        source.withContext { c in
            c.setFillColor(NSColor.red.cgColor);c.fill(CGRect(x:0,y:0,width:200,height:150))
            c.setFillColor(NSColor.green.cgColor);c.fill(CGRect(x:200,y:0,width:200,height:150))
            c.setFillColor(NSColor.blue.cgColor);c.fill(CGRect(x:0,y:150,width:200,height:150))
        }
        canvas.paste(source);canvas.selection=CGRect(x:1500,y:850,width:400,height:300)
        let rect=CGRect(x:canvas.canvasOrigin.x+1500,y:canvas.canvasOrigin.y+850,width:400,height:300)
        let pasted=try snapshot(rect)
        try require(pasted.pixel(x:30,y:30)==Pixel(color:.red) &&
                    pasted.pixel(x:250,y:30)==Pixel(color:.green) &&
                    pasted.pixel(x:30,y:220)==Pixel(color:.blue),"native image orientation/position: top=\(pasted.pixel(x:30,y:30)), right=\(pasted.pixel(x:250,y:30)), bottom=\(pasted.pixel(x:30,y:220))")
        guard let cached=canvas.cachedFloatingImage else{throw Failure.layout("Missing floating image cache")}
        let updates=canvas.presentation.imageUpdates
        for offset in 0..<32 {
            clip.scroll(to:CGPoint(x:1000+offset*4,y:650+offset*2));editor.scroll.reflectScrolledClipView(clip)
            canvas.updateLayer()
        }
        try require(canvas.presentation.imageUpdates==updates,"scrolling resubmitted image pixels")
        for zoom:CGFloat in [0.75,1,4,32] {editor.setZoom(zoom);canvas.updateLayer()}
        try require(canvas.presentation.imageUpdates==updates,"zooming resubmitted image pixels")
        try require(canvas.layer?.contents == nil && canvas.subviews[0].frame.size==canvas.visibleRect.size,"canvas allocated a full zoomed bitmap")
        editor.setZoom(1)
        canvas.selection=canvas.selection?.offsetBy(dx:1,dy:1);canvas.updateLayer()
        try require(canvas.cachedFloatingImage === cached,"moving a selection rebuilt its pixel data")
        canvas.floating?.setPixel(x:30,y:30,Pixel(255,255,255));canvas.updateLayer()
        try require(canvas.cachedFloatingImage !== cached && canvas.presentation.imageUpdates==updates+1,"edited selection did not update its image")
        canvas.needsDisplay=false;canvas.layoutCanvas(in:editor.scroll.contentSize)
        try require(!canvas.needsDisplay,"unchanged layout invalidated the canvas")
        canvas.cancelSelection();canvas.updateLayer()
        try require(canvas.cachedFloatingImage == nil && canvas.presentation.floating.contents == nil,"canceled selection retained its image")
        editor.setTool(.text);editor.textOpaque=true;editor.settings.secondary = .yellow
        canvas.addText(at:CGPoint(x:clip.bounds.minX-canvas.canvasOrigin.x+60,y:clip.bounds.minY-canvas.canvasOrigin.y+60))
        guard let text=canvas.subviews.compactMap({$0 as? NSTextView}).first else{throw Failure.layout("Missing inline text editor")}
        text.string="Layer order";text.displayIfNeeded()
        let textSnapshot=try snapshot(text.frame)
        let background=textSnapshot.pixel(x:textSnapshot.width-12,y:textSnapshot.height-12)
        try require(background.r>200 && background.g>200 && background.b<20,"inline text is hidden behind image layers")
        canvas.cancelSelection();editor.textOpaque=false;editor.settings.secondary = .white;editor.setTool(.select)
        editor.paintDocument.markSaved();editor.recoveryWork?.cancel()
    }
    static func capture(_ view:NSView,to url:URL)throws {
        view.displayIfNeeded()
        guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else {throw RasterError.encodingFailed}
        view.cacheDisplay(in:view.bounds,to:bitmap)
        guard let cg=bitmap.cgImage else {throw RasterError.encodingFailed}
        // cacheDisplay omits the window compositor's background on native alerts.
        // Use the actual window background beneath its unchanged rendered contents.
        var background=Pixel.white
        (NSApp.appearance ?? view.effectiveAppearance).performAsCurrentDrawingAppearance {
            background=Pixel(color:NSColor.windowBackgroundColor.withAlphaComponent(1))
        }
        var image=Raster(width:cg.width,height:cg.height,fill:background)
        image.draw(try Raster(cgImage:cg))
        try image.encoded(type:"png").write(to:url,options:.atomic)
    }
}
