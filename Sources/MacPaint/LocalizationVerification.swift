import AppKit
import MacPaintCore

/// Uses isolated preferences and real controls, including the actual language menu action.
enum LocalizationVerification {
    struct Failure:Error,CustomStringConvertible {let description:String}
    static func run(editor:EditorController,folder:URL)throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var report=[String]()
        func expect(_ condition:Bool,_ message:String)throws {if !condition{throw Failure(description:message)}}
        func choose(_ language:AppLanguage?)throws {
            let code=language?.rawValue ?? "system"
            guard let item=editor.languageMenu().items.first(where:{$0.representedObject as? String == code}) else{throw Failure(description:"Language menu item missing")}
            editor.languageChanged(item)
            try expect(editor.languageMenu().items.first(where:{$0.representedObject as? String == code})?.state == .on,"Selected language checkmark")
        }
        try expect(Localization.shared.selection==nil,"First launch must use the system preference")
        try expect(Localization.shared.language==AppLanguage.preferred(in:Locale.preferredLanguages),"Initial system language")
        report.append("PASS initial system language without a stored override")

        editor.lassoAction(nil)
        try expect(editor.selectionTool == .lasso && editor.tool == .lasso,"Free-form mask choice")
        editor.setTool(.brush)
        try expect(editor.selectionToolButton.state == .off,"Inactive mask button")
        editor.selectionToolButton.performClick(nil)
        try expect(editor.tool == .lasso && editor.selectionToolButton.state == .on,"Mask button restores chosen tool")
        try expect(editor.selectionMenu().items[1].state == .on,"Chosen mask menu checkmark")
        editor.rectSelectionAction(nil);editor.setTool(.pencil);editor.selectionToolButton.performClick(nil)
        try expect(editor.tool == .select && editor.selectionMenu().items[0].state == .on,"Rectangular mask restores independently")
        editor.lassoAction(nil);editor.setTool(.brush)
        report.append("PASS separate mask activation button and remembered rectangle/free-form menu choice")

        editor.replaceDocument(DemoArtwork.make())
        let document=editor.paintDocument,canvas=editor.canvas
        document.state.layers[0].name="User layer / Мой слой"
        document.perform("Заливка"){$0.layers[0].raster.setPixel(x:0,y:0,Pixel(12,34,56))}
        editor.settings.brush = .watercolor;editor.settings.fillShape=true;editor.settings.outlineShape=false
        editor.fillTolerance=80;editor.setBrushSize(29);editor.settings.opacity=0.42
        editor.fontFamily=NSFontManager.shared.availableFontFamilies.sorted().first ?? "Helvetica";editor.fontSize=48;editor.textBold=true;editor.textItalic=true;editor.textUnderline=true;editor.textOpaque=true;editor.textAlignment = .right
        editor.setZoom(1.5);editor.toggleLayers(nil)
        canvas.selection=CGRect(x:20,y:30,width:40,height:50)
        let revision=document.state.revision,bytes=document.state.composite().bytes,names=document.state.layers.map(\.name),origin=editor.scroll.contentView.bounds.origin
        for language in [AppLanguage.english,.russian,.english,.russian] {
            try choose(language)
            try expect(editor.paintDocument === document && editor.canvas === canvas,"Document and canvas identity")
            try expect(document.state.revision==revision && document.state.composite().bytes==bytes && document.isDirty,"Image, revision, and unsaved state")
            try expect(document.state.layers.map(\.name)==names && document.canUndo,"Layer names and undo history")
            try expect(canvas.selection==CGRect(x:20,y:30,width:40,height:50) && canvas.zoom==1.5,"Selection and zoom")
            try expect(editor.sidebar.isHidden && editor.scroll.contentView.bounds.origin==origin,"Hidden sidebar and scroll position")
            try expect(editor.sizeSlider.doubleValue==29 && editor.opacitySlider.doubleValue==0.42 && editor.fillTolerance==80,"Brush settings")
            try expect(editor.brushPicker.indexOfSelectedItem==BrushStyle.allCases.firstIndex(of:.watercolor),"Brush picker selection")
            try expect(NSApp.mainMenu?.items.contains(where:{$0.title==L("Файл")}) == true,"Live application menus")
            try expect(editor.selectionTool == .lasso && editor.selectionMenu().items[1].state == .on,"Mask choice survives language switch")
            let (panel,picker,target)=editor.makeExportPanel()
            try expect(panel.title==L("Экспорт изображения") && picker.itemTitle(at:0)==L("PNG — с прозрачностью"),"Export dialog translation")
            withExtendedLifetime(target){}
        }
        report.append("PASS live menu switching preserves document, image, history, selection, zoom, scroll, and settings")

        canvas.selection=nil;canvas.paste(Raster(width:4,height:3,fill:Pixel(90,80,70)))
        let selection=canvas.selection,floating=canvas.floating!.bytes
        try choose(.english)
        try expect(canvas.selection==selection && canvas.floating?.bytes==floating,"Floating selection survives language switch")
        canvas.cancelSelection()
        editor.setTool(.text);canvas.addText(at:CGPoint(x:100,y:100))
        guard let text=canvas.subviews.compactMap({$0 as? NSTextView}).first else{throw Failure(description:"Text editor missing")}
        text.string="User text / Мой текст"
        let textFrame=text.frame
        try choose(.russian);try choose(.english)
        try expect(text.superview === canvas && text.string=="User text / Мой текст" && text.frame==textFrame,"Pending text survives language switch")
        try expect(editor.fontSize==48 && editor.textBold && editor.textItalic && editor.textUnderline && editor.textOpaque && editor.textAlignment == .right,"Text settings survive language switch")
        report.append("PASS floating selection and uncommitted text survive both language changes")
        canvas.commitText();editor.setTool(.brush)
        try choose(nil)
        try expect(Localization.shared.selection==nil,"Return to system language")
        report.append("PASS return to automatic system language")

        for language in AppLanguage.allCases {
            try choose(language)
            let screenshots=folder.appendingPathComponent(language.rawValue,isDirectory:true)
            try VisualVerification.run(editor:editor,folder:screenshots)
            report.append("PASS \(language.rawValue): 9 window states, 36 export layouts, 7 modal dialogs")
        }
        editor.paintDocument.markSaved();editor.recoveryWork?.cancel()
        try (report.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("localization-checks.txt"),atomically:true,encoding:.utf8)
    }
}
