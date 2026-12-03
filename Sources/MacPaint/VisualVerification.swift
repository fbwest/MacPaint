import AppKit
import MacPaintCore

/// Rendering regression checks on real AppKit views. Run only with --visual-checks.
enum VisualVerification {
    enum Failure: Error { case layout(String) }
    static func run(editor:EditorController,folder:URL)throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        editor.replaceDocument(DemoArtwork.make())
        let window=editor.window!
        var report=[String]()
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
        editor.setTheme(NSAppearance(named:.aqua))
        for (name,action) in [("dialog-new",{editor.newAction(nil)}),("dialog-resize",{editor.showResize(scale:true)}),("dialog-canvas",{editor.showResize(scale:false)}),("dialog-skew",{editor.skewAction(nil)}),("dialog-rotate",{editor.rotateAngleAction(nil)}),("dialog-rename",{editor.renameLayerAction(nil)}),("dialog-help",{editor.helpAction(nil)})] {
            var captureError:Error?
            var captured=false
            let timer=Timer(timeInterval:0.3,repeats:false) { _ in
                guard let modal=NSApp.modalWindow,let content=modal.contentView else {NSApp.abortModal();return}
                modal.displayIfNeeded()
                do {try capture(content,to:folder.appendingPathComponent(name+".png"));captured=true}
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
        editor.paintDocument.markSaved();editor.recoveryWork?.cancel()
        report.append("PASS 9 window states + 36 export accessory layouts")
        try (report.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("visual-checks.txt"),atomically:true,encoding:.utf8)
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
