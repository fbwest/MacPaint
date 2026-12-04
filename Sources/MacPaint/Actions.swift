import AppKit
import MacPaintCore
import UniformTypeIdentifiers
import Vision
import CoreImage

extension EditorController {
    func item(_ title:String,_ action:Selector,_ key:String="",_ modifiers:NSEvent.ModifierFlags = .command)->NSMenuItem{
        let item=NSMenuItem(title:title,action:action,keyEquivalent:key);item.target=self;item.keyEquivalentModifierMask=modifiers;return item
    }
    func fileMenu()->NSMenu{
        let m=NSMenu(title:L("Файл"))
        m.items=[item(L("Создать…"),#selector(newAction(_:)),"n"),item(L("Открыть…"),#selector(openAction(_:)),"o"),item(L("Добавить изображение слоем…"),#selector(importAction(_:)),"o",[.command,.shift]),.separator(),item(L("Сохранить проект"),#selector(saveAction(_:)),"s"),item(L("Сохранить проект как…"),#selector(saveAsAction(_:)),"s",[.command,.shift]),item(L("Экспорт изображения…"),#selector(exportAction(_:)),"e",[.command,.shift]),.separator(),item(L("Печать…"),#selector(printAction(_:)),"p")];return m
    }
    func editMenu()->NSMenu{
        let m=NSMenu(title:L("Правка"))
        m.items=[item(L("Отменить"),#selector(undoAction(_:)),"z"),item(L("Повторить"),#selector(redoAction(_:)),"z",[.command,.shift]),.separator(),item(L("Вырезать"),#selector(cutAction(_:)),"x"),item(L("Копировать"),#selector(copyAction(_:)),"c"),item(L("Копировать все слои"),#selector(copyMergedAction(_:)),"c",[.command,.shift]),item(L("Вставить"),#selector(pasteAction(_:)),"v"),item(L("Удалить"),#selector(deleteAction(_:))),.separator(),item(L("Выделить всё"),#selector(selectAllAction(_:)),"a"),item(L("Снять выделение"),#selector(deselectAction(_:)),"d"),.separator(),item(L("Поменять цвета местами"),#selector(swapColorsAction(_:)))];return m
    }
    func imageMenu()->NSMenu{
        let m=NSMenu(title:L("Изображение"))
        m.items=[item(L("Обрезать по выделению"),#selector(cropAction(_:)),"x",[.command,.shift]),item(L("Изменить размер…"),#selector(resizeAction(_:)),"r"),item(L("Размер холста…"),#selector(canvasSizeAction(_:)),"r",[.command,.shift]),item(L("Наклонить…"),#selector(skewAction(_:))),.separator(),item(L("Повернуть вправо на 90°"),#selector(rotateRightAction(_:))),item(L("Повернуть влево на 90°"),#selector(rotateLeftAction(_:))),item(L("Повернуть на 180°"),#selector(rotate180Action(_:))),item(L("Повернуть на угол…"),#selector(rotateAngleAction(_:))),item(L("Отразить по горизонтали"),#selector(flipHorizontalAction(_:))),item(L("Отразить по вертикали"),#selector(flipVerticalAction(_:))),.separator(),item(L("Удалить фон"),#selector(removeBackgroundAction(_:))),item(L("Инвертировать цвета"),#selector(invertAction(_:)),"i",[.command,.shift]),item(L("Оттенки серого"),#selector(grayscaleAction(_:)))];return m
    }
    func layersMenu()->NSMenu{
        let m=NSMenu(title:L("Слои"));m.items=[item(L("Новый слой"),#selector(addLayerAction(_:)),"n",[.command,.shift]),item(L("Дублировать слой"),#selector(duplicateLayerAction(_:))),item(L("Объединить с нижним"),#selector(mergeLayerAction(_:)),"e"),item(L("Объединить видимые"),#selector(flattenAction(_:))),item(L("Переименовать слой…"),#selector(renameLayerAction(_:))),item(L("Удалить слой"),#selector(deleteLayerAction(_:)))];return m
    }
    func viewMenu()->NSMenu{
        let m=NSMenu(title:L("Вид"))
        let grid=item(L("Сетка пикселей (от 400%)"),#selector(toggleGrid(_:)),"g",[.command,.shift]);grid.state=canvas.showGrid ? .on : .off
        let rulers=item(L("Линейки"),#selector(toggleRulers(_:)));rulers.state=canvas.showRulers ? .on : .off
        let layers=item(L("Панель слоёв"),#selector(toggleLayers(_:)));layers.state=sidebar.isHidden ? .off : .on
        let language=NSMenuItem(title:L("Язык"),action:nil,keyEquivalent:"");language.submenu=languageMenu()
        m.items=[item(L("Увеличить"),#selector(zoomInAction(_:)),"+"),item(L("Уменьшить"),#selector(zoomOutAction(_:)),"-"),item(L("По размеру окна"),#selector(fitAction(_:)),"0"),item(L("Реальный размер"),#selector(actualSizeAction(_:)),"1"),.separator(),grid,rulers,layers,.separator(),language,.separator(),item(L("Светлая тема"),#selector(lightThemeAction(_:))),item(L("Тёмная тема"),#selector(darkThemeAction(_:))),item(L("Как в системе"),#selector(systemThemeAction(_:))),.separator(),item(L("Полный экран"),#selector(fullScreenAction(_:)),"f",[.command,.control])];return m
    }
    func languageMenu()->NSMenu {
        let menu=NSMenu(title:L("Язык"))
        let system=item(L("Как в системе"),#selector(languageChanged(_:)));system.representedObject="system";system.state=Localization.shared.selection == nil ? .on : .off
        menu.addItem(system);menu.addItem(.separator())
        for language in AppLanguage.allCases {
            let option=item(language.nativeName,#selector(languageChanged(_:)))
            option.representedObject=language.rawValue;option.state=Localization.shared.selection == language ? .on : .off
            menu.addItem(option)
        }
        return menu
    }
    @objc func languageChanged(_ sender:NSMenuItem){
        let choice=(sender.representedObject as? String).flatMap(AppLanguage.init(rawValue:))
        Localization.shared.select(choice)
    }
    func popup(_ menu:NSMenu){
        if let anchor = UI.actionAnchor {
            let y = anchor.isFlipped ? anchor.bounds.maxY + 4 : anchor.bounds.minY - 4
            menu.popUp(positioning:nil, at:NSPoint(x:0,y:y), in:anchor)
        } else {
            menu.popUp(positioning:nil,at:CGPoint(x:16,y:(window?.contentView?.bounds.height ?? 800)-42),in:window?.contentView)
        }
    }
    func showFileMenu(){popup(fileMenu())}
    func showEditMenu(){popup(editMenu())}
    func showViewMenu(){popup(viewMenu())}
    func showRotateMenu(){popup(imageMenu())}
    func showSelectionMenu(){popup(selectionMenu())}
    func selectionMenu()->NSMenu{
        let m=NSMenu();m.items=[item(L("Прямоугольное выделение"),#selector(rectSelectionAction(_:))),item(L("Произвольное выделение"),#selector(lassoAction(_:))),item(L("Перемещение"),#selector(moveToolAction(_:))),.separator(),item(L("Выделить всё"),#selector(selectAllAction(_:))),item(L("Снять выделение"),#selector(deselectAction(_:))),.separator()]
        for (index,mode) in [MacPaintTool.select,.lasso].enumerated(){
            m.items[index].image=UI.symbol(mode.symbol);m.items[index].state=selectionTool == mode ? .on : .off
        }
        let t=item(L("Прозрачное выделение (цвет 2)"),#selector(toggleTransparentSelection(_:)));t.state=transparentSelection ? .on : .off;m.addItem(t)
        return m
    }
    @objc func rectSelectionAction(_ sender:Any?){setTool(.select)}
    @objc func lassoAction(_ sender:Any?){setTool(.lasso)}
    @objc func moveToolAction(_ sender:Any?){setTool(.move)}
    @objc func toggleTransparentSelection(_ sender:Any?){transparentSelection.toggle()}
    @objc func swapColorsAction(_ sender:Any?){swapColors()}
    @objc func undoAction(_ sender:Any?){canvas.commitText();let wasFloating=canvas.floating != nil;canvas.cancelSelection();if !wasFloating{paintDocument.undo()}}
    @objc func redoAction(_ sender:Any?){canvas.finishEditing();paintDocument.redo()}
    @objc func copyAction(_ sender:Any?){if let text=window?.firstResponder as? NSTextView,text !== canvas{text.copy(sender)}else{canvas.copySelection()}}
    @objc func copyMergedAction(_ sender:Any?){canvas.commitFloating();let image=paintDocument.state.composite();NSPasteboard.general.clearContents();NSPasteboard.general.writeObjects([image.nsImage()])}
    @objc func cutAction(_ sender:Any?){if let text=window?.firstResponder as? NSTextView{text.cut(sender)}else{canvas.cutSelection()}}
    @objc func pasteAction(_ sender:Any?){
        if let text=window?.firstResponder as? NSTextView{text.pasteAsPlainText(sender);return}
        guard let image=NSImage(pasteboard:NSPasteboard.general),let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else{updateStatus(L("В буфере обмена нет изображения"));return}
        do{let raster=try Raster(cgImage:cg);expandForImport(raster);canvas.paste(raster)}catch{self.error(error)}
    }
    @objc func deleteAction(_ sender:Any?){canvas.deleteSelection()}
    @objc func selectAllAction(_ sender:Any?){if let text=window?.firstResponder as? NSTextView{text.selectAll(sender)}else{activateSelectionTool();canvas.selectAll()}}
    @objc func deselectAction(_ sender:Any?){canvas.finishEditing()}
    func confirmDiscard()->Bool{
        guard paintDocument.isDirty else{return true}
        let a=UI.alert();a.messageText=L("Сохранить изменения?");a.informativeText=L("%@ содержит несохранённые изменения.",paintDocument.fileURL?.lastPathComponent ?? L("Без имени"))
        let russian=Localization.shared.language == .russian
        for title in russian ? ["Сохранить","Не сохранять","Отмена"] : ["Сохранить","Отмена","Не сохранять"] {a.addButton(withTitle:L(title))}
        if russian {a.buttons[2].keyEquivalent="\u{1b}";a.buttons[2].keyEquivalentModifierMask=[]}
        let discardResponse:NSApplication.ModalResponse=russian ? .alertSecondButtonReturn : .alertThirdButtonReturn
        switch a.runModal(){case .alertFirstButtonReturn:return saveDocument();case discardResponse:return true;default:return false}
    }
    func replaceDocument(_ state:MacPaintState,url:URL?=nil){
        canvas.cancelSelection();recoveryWork?.cancel();paintDocument=MacPaintDocument(state:state);paintDocument.fileURL=url;connectDocument();canvas.invalidateImage();refreshAll();fitAction(nil)
    }
    @objc func newAction(_ sender:Any?){
        canvas.finishEditing();guard confirmDiscard() else{return}
        let a=UI.alert();a.messageText=L("Новое изображение");a.informativeText=L("Укажите размер холста в пикселях.")
        let w=numberField("1152"),h=numberField("720")
        let transparent=NSButton(checkboxWithTitle:L("Прозрачный фон"),target:nil,action:nil)
        let box=UI.column([UI.formRow(L("Ширина, px"),w),UI.formRow(L("Высота, px"),h),transparent],spacing:12)
        a.accessoryView=PanelAccessoryView(content:box,minimumWidth:360)
        a.addButton(withTitle:L("Создать"));a.addButton(withTitle:L("Отмена"))
        a.layout();a.window.title=a.messageText;a.window.initialFirstResponder=w;a.window.displayIfNeeded()
        if a.runModal() == .alertFirstButtonReturn{
            guard Raster.validSize(w.integerValue,h.integerValue) else{error(RasterError.invalidSize);return}
            replaceDocument(MacPaintState(width:w.integerValue,height:h.integerValue,transparent:transparent.state == .on));try? FileManager.default.removeItem(at:Self.recoveryURL)
        }
    }
    @objc func openAction(_ sender:Any?){
        canvas.finishEditing();let panel=NSOpenPanel();panel.title=L("Открыть…");panel.prompt=L("Открыть");panel.allowedContentTypes=[.image,UTType(filenameExtension:"macpaint") ?? .data,UTType(filenameExtension:"paintmac") ?? .data];panel.allowsOtherFileTypes=true;panel.canChooseDirectories=false
        if panel.runModal() == .OK,let url=panel.url{openDocument(url)}
    }
    func openDocument(_ url:URL){
        canvas.finishEditing();guard confirmDiscard() else{return}
        do{
            let state:MacPaintState
            if ProjectCodec.supportedExtensions.contains(url.pathExtension.lowercased()){state=try ProjectCodec.decode(Data(contentsOf:url))}
            else{let image=try Raster(contentsOf:url);var s=MacPaintState(width:image.width,height:image.height,transparent:true);s.layers[0]=MacPaintLayer(name:url.deletingPathExtension().lastPathComponent,raster:image);state=s}
            replaceDocument(state,url:url);NSDocumentController.shared.noteNewRecentDocumentURL(url)
        }catch{self.error(error)}
    }
    @objc func importAction(_ sender:Any?){let p=NSOpenPanel();p.title=L("Добавить изображение слоем…");p.prompt=L("Открыть");p.allowedContentTypes=[.image];if p.runModal() == .OK,let url=p.url{importImage(url)}}
    func expandForImport(_ raster:Raster){
        let w=max(paintDocument.state.width,raster.width),h=max(paintDocument.state.height,raster.height)
        if (w != paintDocument.state.width || h != paintDocument.state.height) && Raster.validSize(w,h) && w*h*(paintDocument.state.layers.count+1)<=64_000_000{
            canvas.finishEditing();paintDocument.perform("Расширить холст"){$0.resize(width:w,height:h,scale:false)}
        }
    }
    func importImage(_ url:URL){
        do{let raster=try Raster(contentsOf:url);canvas.finishEditing();expandForImport(raster)
            guard paintDocument.canAddLayer() else{showLayerLimit();return};paintDocument.addLayer(raster:raster,name:url.deletingPathExtension().lastPathComponent)
        }catch{self.error(error)}
    }
    @objc func saveAction(_ sender:Any?){_ = saveDocument()}
    @objc func saveAsAction(_ sender:Any?){_ = saveDocument(saveAs:true)}
    @discardableResult func saveDocument(saveAs:Bool=false)->Bool{
        canvas.finishEditing();var destination=paintDocument.fileURL
        if saveAs || !ProjectCodec.supportedExtensions.contains(destination?.pathExtension.lowercased() ?? ""){
            let panel=NSSavePanel();panel.title=L("Сохранить проект со слоями");panel.allowedContentTypes=[UTType(filenameExtension:"macpaint") ?? .data];panel.canCreateDirectories=true
            panel.prompt=L("Сохранить");panel.nameFieldLabel=L("Имя:")
            panel.nameFieldStringValue=(paintDocument.fileURL?.deletingPathExtension().lastPathComponent ?? L("Без имени"))+".macpaint"
            guard panel.runModal() == .OK,let url=panel.url else{return false};destination=url
        }
        guard let url=destination else{return false}
        do{try ProjectCodec.encode(paintDocument.state).write(to:url,options:.atomic);paintDocument.markSaved(url:url);NSDocumentController.shared.noteNewRecentDocumentURL(url);updateStatus(L("Проект сохранён"));return true}catch{self.error(error);return false}
    }
    func makeExportPanel() -> (panel:NSSavePanel, picker:NSPopUpButton, target:ExportFormatTarget) {
        let panel=NSSavePanel();panel.title=L("Экспорт изображения");panel.nameFieldStringValue=(paintDocument.fileURL?.deletingPathExtension().lastPathComponent ?? L("Без имени"))+".png"
        panel.prompt=L("Экспорт");panel.nameFieldLabel=L("Имя:")
        let formats=[L("PNG — с прозрачностью"),L("JPEG — белый фон"),L("TIFF — с прозрачностью"),L("BMP — белый фон"),"GIF",L("HEIC — белый фон")]
        let picker=NSPopUpButton(frame:CGRect(x:0,y:0,width:250,height:28));picker.addItems(withTitles:formats)
        let target=ExportFormatTarget(panel:panel);picker.target=target;picker.action=#selector(ExportFormatTarget.changed(_:));panel.allowedContentTypes=[.png]
        picker.translatesAutoresizingMaskIntoConstraints=false
        picker.widthAnchor.constraint(equalToConstant:270).isActive=true
        picker.setAccessibilityLabel(L("Формат изображения"))
        panel.accessoryView=PanelAccessoryView(content:UI.formRow(L("Формат"),picker,labelWidth:64),minimumWidth:420)
        return (panel,picker,target)
    }
    @objc func exportAction(_ sender:Any?){
        canvas.finishEditing()
        let (panel,picker,target)=makeExportPanel()
        if panel.runModal() == .OK,let url=panel.url{
            do{let type=ExportFormatTarget.extensions[picker.indexOfSelectedItem];try paintDocument.state.composite().encoded(type:type).write(to:url,options:.atomic);updateStatus(L("Экспортировано: %@",url.lastPathComponent))}
            catch{self.error(error)}
        }
        withExtendedLifetime(target){}
    }
    @objc func printAction(_ sender:Any?){
        canvas.finishEditing();let image=paintDocument.state.composite().nsImage()
        let view=NSImageView(frame:CGRect(x:0,y:0,width:720,height:720*CGFloat(paintDocument.state.height)/CGFloat(paintDocument.state.width)));view.image=image;view.imageScaling = .scaleProportionallyUpOrDown
        let info=NSPrintInfo.shared.copy() as! NSPrintInfo;info.horizontalPagination = .fit;info.verticalPagination = .fit;info.isHorizontallyCentered=true;info.isVerticallyCentered=true
        let op=NSPrintOperation(view:view,printInfo:info);op.runModal(for:window!,delegate:nil,didRun:nil,contextInfo:nil)
    }
    func numberField(_ value:String)->NSTextField{
        let f=NSTextField(string:value);f.widthAnchor.constraint(equalToConstant:90).isActive=true
        let formatter=NumberFormatter();formatter.allowsFloats=false;formatter.minimum=1;formatter.maximum=8192;f.formatter=formatter;return f
    }
    @objc func cropAction(_ sender:Any?){guard let r=canvas.selection else{return};canvas.finishEditing();paintDocument.perform("Обрезать"){$0.crop(to:r)};fitAction(nil)}
    @objc func resizeAction(_ sender:Any?){showResize(scale:true)}
    @objc func canvasSizeAction(_ sender:Any?){showResize(scale:false)}
    func showResize(scale:Bool){
        canvas.commitFloating()
        let selected=canvas.selection,sourceW=scale ? Int(selected?.width ?? CGFloat(paintDocument.state.width)) : paintDocument.state.width,sourceH=scale ? Int(selected?.height ?? CGFloat(paintDocument.state.height)) : paintDocument.state.height
        let a=UI.alert();a.messageText=scale ? L("Изменить размер") : L("Размер холста");a.informativeText=scale ? (selected != nil ? L("Масштабировать выделение изображения.") : L("Масштабировать все слои изображения.")) : L("Холст расширяется справа и снизу. При уменьшении края обрезаются.")
        let w=numberField("\(sourceW)"),h=numberField("\(sourceH)")
        let aspect=NSButton(checkboxWithTitle:L("Сохранить пропорции (по ширине)"),target:nil,action:nil);aspect.state = .on;aspect.isHidden = !scale
        let nearest=NSButton(checkboxWithTitle:L("Чёткие пиксели без сглаживания"),target:nil,action:nil);nearest.isHidden = !scale
        let unit=NSPopUpButton();unit.addItems(withTitles:[L("Пиксели"),L("Проценты")]);unit.isHidden = !scale
        let box=UI.column([UI.formRow(L("Единицы"),unit),UI.formRow(L("Ширина"),w),UI.formRow(L("Высота"),h),aspect,nearest],spacing:12)
        if !scale { box.arrangedSubviews[0].isHidden=true }
        a.accessoryView=PanelAccessoryView(content:box,minimumWidth:390)
        a.addButton(withTitle:L("Применить"));a.addButton(withTitle:L("Отмена"))
        a.layout();a.window.title=a.messageText;a.window.initialFirstResponder=w;a.window.displayIfNeeded()
        guard a.runModal() == .alertFirstButtonReturn else{return}
        var nw=w.integerValue,nh=h.integerValue
        if unit.indexOfSelectedItem==1{nw=Int((Double(sourceW)*Double(nw)/100).rounded());nh=Int((Double(sourceH)*Double(nh)/100).rounded())}
        if scale && aspect.state == .on{nh=max(1,Int((Double(sourceH)*Double(nw)/Double(sourceW)).rounded()))}
        guard Raster.validSize(nw,nh),nw*nh*paintDocument.state.layers.count<=64_000_000 else{error(RasterError.invalidSize);return}
        if scale && selected != nil { _=canvas.transformSelection{$0.resized(width:nw,height:nh,smooth:nearest.state != .on)} }
        else{canvas.finishEditing();paintDocument.perform(scale ? "Изменить размер" : "Размер холста"){$0.resize(width:nw,height:nh,scale:scale,smooth:nearest.state != .on)};fitAction(nil)}
    }
    @objc func skewAction(_ sender:Any?){
        canvas.commitFloating();let a=UI.alert();a.messageText=L("Наклон изображения");a.informativeText=L("Углы от −60° до 60°. Применяется к активному слою или выделению.")
        let x=NSTextField(string:"0"),y=NSTextField(string:"0");x.widthAnchor.constraint(equalToConstant:70).isActive=true;y.widthAnchor.constraint(equalToConstant:70).isActive=true
        let form=UI.column([UI.formRow(L("Горизонталь, °"),x),UI.formRow(L("Вертикаль, °"),y)],spacing:12);a.accessoryView=PanelAccessoryView(content:form);a.addButton(withTitle:L("Применить"));a.addButton(withTitle:L("Отмена"))
        a.layout();a.window.title=a.messageText;a.window.initialFirstResponder=x;a.window.displayIfNeeded()
        guard a.runModal() == .alertFirstButtonReturn else{return}
        let hx=tan(max(-60,min(60,x.doubleValue)) * .pi/180),hy=tan(max(-60,min(60,y.doubleValue)) * .pi/180)
        func skew(_ source:Raster)->Raster{
            var result=Raster(width:source.width,height:source.height);let image=source.image()
            result.withContext { c in c.translateBy(x:CGFloat(source.width)/2,y:CGFloat(source.height)/2);c.concatenate(CGAffineTransform(a:1,b:hy,c:hx,d:1,tx:0,ty:0));c.translateBy(x:-CGFloat(source.width)/2,y:CGFloat(source.height)/2);c.scaleBy(x:1,y:-1);c.draw(image,in:CGRect(x:0,y:0,width:source.width,height:source.height)) };return result
        }
        if !canvas.transformSelection(skew){paintDocument.perform("Наклонить"){$0.layers[$0.activeIndex].raster=skew($0.layers[$0.activeIndex].raster)}}
    }
    @objc func rotateRightAction(_ sender:Any?){rotate(clockwise:true)}
    @objc func rotateLeftAction(_ sender:Any?){rotate(clockwise:false)}
    @objc func rotate180Action(_ sender:Any?){if !canvas.transformSelection({$0.rotated(clockwise:true).rotated(clockwise:true)}){canvas.finishEditing();paintDocument.perform("Повернуть на 180°"){$0.rotate(clockwise:true);$0.rotate(clockwise:true)}}}
    func rotate(clockwise:Bool){
        if !canvas.transformSelection({$0.rotated(clockwise:clockwise)}){canvas.finishEditing();paintDocument.perform("Повернуть"){$0.rotate(clockwise:clockwise)};fitAction(nil)}
    }
    @objc func rotateAngleAction(_ sender:Any?){
        let a=UI.alert();a.messageText=L("Произвольный поворот");a.informativeText=L("Угол в градусах, по часовой стрелке. Активный слой будет расширен до границ результата.")
        let angle=NSTextField(string:"15");angle.widthAnchor.constraint(equalToConstant:110).isActive=true;a.accessoryView=PanelAccessoryView(content:UI.formRow(L("Угол, °"),angle));a.addButton(withTitle:L("Повернуть"));a.addButton(withTitle:L("Отмена"))
        a.layout();a.window.title=a.messageText;a.window.initialFirstResponder=angle;a.window.displayIfNeeded()
        guard a.runModal() == .alertFirstButtonReturn,angle.doubleValue.isFinite else{return}
        let degrees=angle.doubleValue.truncatingRemainder(dividingBy:360)
        let source=canvas.floating ?? (canvas.selection.flatMap{paintDocument.state.layers[paintDocument.state.activeIndex].raster.cropped(to:$0)} ?? paintDocument.state.layers[paintDocument.state.activeIndex].raster)
        let radians=degrees * .pi/180,w=Int(ceil(abs(Double(source.width)*cos(radians))+abs(Double(source.height)*sin(radians)))),h=Int(ceil(abs(Double(source.width)*sin(radians))+abs(Double(source.height)*cos(radians))))
        guard Raster.validSize(max(1,w),max(1,h)),w*h*paintDocument.state.layers.count<=64_000_000 else{error(RasterError.invalidSize);return}
        if !canvas.transformSelection({$0.rotated(degrees:degrees)}){
            canvas.finishEditing();paintDocument.perform("Произвольный поворот"){s in
                let i=s.activeIndex,rotated=s.layers[i].raster.rotated(degrees:degrees)
                s.resize(width:rotated.width,height:rotated.height,scale:false);s.layers[i].raster=rotated
            };fitAction(nil)
        }
    }
    @objc func flipHorizontalAction(_ sender:Any?){flip(horizontal:true)}
    @objc func flipVerticalAction(_ sender:Any?){flip(horizontal:false)}
    func flip(horizontal:Bool){if !canvas.transformSelection({$0.flipped(horizontal:horizontal)}){canvas.finishEditing();paintDocument.perform("Отразить"){s in for i in s.layers.indices{s.layers[i].raster=s.layers[i].raster.flipped(horizontal:horizontal)}}}}
    @objc func invertAction(_ sender:Any?){applyFilter("invert")}
    @objc func grayscaleAction(_ sender:Any?){applyFilter("grayscale")}
    func applyFilter(_ name:String){if !canvas.transformSelection({var r=$0;r.colorFilter(name);return r}){canvas.finishEditing();paintDocument.perform("Цветовой фильтр"){$0.layers[$0.activeIndex].raster.colorFilter(name)}}}
    func showLayerLimit(){updateStatus(L("Достигнут лимит слоёв / памяти. Объедините существующие слои."));NSSound.beep()}
    @objc func addLayerAction(_ sender:Any?){canvas.finishEditing();guard paintDocument.canAddLayer() else{showLayerLimit();return};paintDocument.addLayer()}
    @objc func duplicateLayerAction(_ sender:Any?){canvas.finishEditing();guard paintDocument.canAddLayer() else{showLayerLimit();return};paintDocument.duplicateLayer()}
    @objc func deleteLayerAction(_ sender:Any?){canvas.finishEditing();paintDocument.deleteLayer()}
    @objc func mergeLayerAction(_ sender:Any?){canvas.finishEditing();paintDocument.mergeDown()}
    @objc func flattenAction(_ sender:Any?){canvas.finishEditing();paintDocument.perform("Объединить видимые"){s in let r=s.composite();s.layers=[MacPaintLayer(name:L("Изображение"),raster:r)];s.activeIndex=0}}
    @objc func renameLayerAction(_ sender:Any?){renameLayer(at:paintDocument.state.activeIndex)}
    func renameLayer(at index:Int){
        canvas.finishEditing();let a=UI.alert();a.messageText=L("Имя слоя");let field=NSTextField(string:paintDocument.state.layers[index].name);field.widthAnchor.constraint(greaterThanOrEqualToConstant:260).isActive=true;a.accessoryView=PanelAccessoryView(content:field,minimumWidth:320);a.addButton(withTitle:L("Переименовать"));a.addButton(withTitle:L("Отмена"))
        a.layout();a.window.title=a.messageText;a.window.initialFirstResponder=field;a.window.displayIfNeeded()
        if a.runModal() == .alertFirstButtonReturn,!field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{paintDocument.perform("Переименовать слой"){$0.layers[index].name=field.stringValue}}
    }
    func moveLayer(by delta:Int){canvas.finishEditing();let i=paintDocument.state.activeIndex,j=i+delta;guard paintDocument.state.layers.indices.contains(j) else{return};paintDocument.perform("Порядок слоёв"){$0.layers.swapAt(i,j);$0.activeIndex=j}}
    @objc func removeBackgroundAction(_ sender:Any?){
        canvas.finishEditing();guard ensureEditableLayer() else{return};isBusy=true;updateStatus(L("Удаление фона…"))
        let index=paintDocument.state.activeIndex,image=paintDocument.state.layers[index].raster.image(),revision=paintDocument.state.revision
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            do{
                let handler=VNImageRequestHandler(cgImage:image,options:[:]);let request=VNGenerateForegroundInstanceMaskRequest();try handler.perform([request])
                guard let result=request.results?.first,!result.allInstances.isEmpty else{throw BackgroundError.noSubject}
                let buffer=try result.generateMaskedImage(ofInstances:result.allInstances,from:handler,croppedToInstancesExtent:false)
                let ci=CIImage(cvPixelBuffer:buffer);let context=CIContext(options:[.useSoftwareRenderer:false])
                guard let cg=context.createCGImage(ci,from:ci.extent) else{throw BackgroundError.noSubject}
                let raster=try Raster(cgImage:cg)
                DispatchQueue.main.async{guard let self else{return};self.isBusy=false;guard self.paintDocument.state.revision==revision else{return};self.paintDocument.perform("Удалить фон"){$0.layers[index].raster=raster};self.updateStatus(L("Фон удалён"))}
            }catch{DispatchQueue.main.async{guard let self else{return};self.isBusy=false;self.updateStatus(L("Не удалось удалить фон"));self.error(error)}}
        }
    }
    @objc func zoomInAction(_ sender:Any?){setZoom(canvas.zoom*1.25)}
    @objc func zoomOutAction(_ sender:Any?){setZoom(canvas.zoom/1.25)}
    @objc func actualSizeAction(_ sender:Any?){setZoom(1)}
    @objc func fitAction(_ sender:Any?){
        let s=paintDocument.state,v=scroll.contentSize
        setZoom(max(0.1,min((v.width-96)/CGFloat(s.width),(v.height-96)/CGFloat(s.height))))
        scroll.contentView.scroll(to:.zero)
    }
    @objc func toggleGrid(_ sender:Any?){canvas.showGrid.toggle();canvas.needsDisplay=true}
    @objc func toggleRulers(_ sender:Any?){canvas.showRulers.toggle();canvas.needsDisplay=true}
    @objc func toggleLayers(_ sender:Any?){sidebar.isHidden.toggle();layerWidth.constant=sidebar.isHidden ? 0 : 216;layerToggle.state=sidebar.isHidden ? .off : .on;window?.contentView?.layoutSubtreeIfNeeded();canvas.layoutCanvas(in:scroll.contentSize)}
    func setTheme(_ appearance:NSAppearance?){NSApp.appearance=appearance;window?.effectiveAppearance.performAsCurrentDrawingAppearance{refreshLayers()};window?.contentView?.needsDisplay=true;canvas.invalidateImage();window?.displayIfNeeded()}
    @objc func lightThemeAction(_ sender:Any?){setTheme(NSAppearance(named:.aqua))}
    @objc func darkThemeAction(_ sender:Any?){setTheme(NSAppearance(named:.darkAqua))}
    @objc func systemThemeAction(_ sender:Any?){setTheme(nil)}
    @objc func fullScreenAction(_ sender:Any?){window?.toggleFullScreen(sender)}
    @objc func helpAction(_ sender:Any?){
        let a=UI.alert();a.messageText="MacPaint";a.informativeText=L("B — кисть · P — карандаш · G — заливка\nE — ластик · I — пипетка · T — текст\nM — выделение · L — лассо · V — перемещение\nU — фигуры · Z — лупа · X — поменять цвета\n[ / ] — размер кисти · D — чёрный и белый\n\nShift — прямая линия, квадрат или круг\nOption + щелчок — взять цвет\nПравая кнопка — рисовать цветом 2\nПробел + перетаскивание — двигать холст\n⌘ + колесо / жест щипка — масштаб\n⌘Enter — применить текст\nВыделение: стрелки — сдвиг, Enter — применить\nМногоугольник: щелчки по вершинам, двойной — закончить\nКривая: проведите линию, затем перетащите изгиб\n\n⌘S сохраняет проект .macpaint со слоями.\n⇧⌘E экспортирует обычное изображение.\nПроекты Microsoft .paint и облачный Copilot не поддерживаются.")
        let helpText=a.informativeText
        a.informativeText=L("Инструменты, работа с холстом и сочетания клавиш.")
        let text=NSTextView(frame:NSRect(x:0,y:0,width:400,height:750))
        text.isEditable=false;text.isSelectable=true;text.drawsBackground=false
        text.font = .systemFont(ofSize:13);text.textColor = .labelColor;text.string=helpText
        text.textContainerInset=NSSize(width:8,height:8);text.isVerticallyResizable=true;text.isHorizontallyResizable=false
        text.textContainer?.widthTracksTextView=true
        let scroll=NSScrollView();scroll.hasVerticalScroller=true;scroll.autohidesScrollers=true;scroll.drawsBackground=false;scroll.documentView=text
        scroll.widthAnchor.constraint(equalToConstant:400).isActive=true;scroll.heightAnchor.constraint(equalToConstant:350).isActive=true
        a.accessoryView=PanelAccessoryView(content:scroll,minimumWidth:448)
        a.addButton(withTitle:L("Понятно"));a.layout();a.window.title=a.messageText;a.runModal()
    }
}

private enum BackgroundError:LocalizedError{
    case noSubject
    var errorDescription:String?{L("Не удалось выделить объект. Попробуйте фотографию с хорошо различимым передним планом.")}
}
final class ExportFormatTarget:NSObject{
    static let extensions=["png","jpg","tiff","bmp","gif","heic"]
    let panel:NSSavePanel
    init(panel:NSSavePanel){self.panel=panel}
    @objc func changed(_ sender:NSPopUpButton){let ext=Self.extensions[sender.indexOfSelectedItem];panel.allowedContentTypes=[UTType(filenameExtension:ext) ?? .image];panel.nameFieldStringValue=(panel.nameFieldStringValue as NSString).deletingPathExtension+"."+ext}
}
