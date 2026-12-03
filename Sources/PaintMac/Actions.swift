import AppKit
import PaintCore
import UniformTypeIdentifiers
import Vision
import CoreImage

extension EditorController {
    func item(_ title:String,_ action:Selector,_ key:String="",_ modifiers:NSEvent.ModifierFlags = .command)->NSMenuItem{
        let item=NSMenuItem(title:title,action:action,keyEquivalent:key);item.target=self;item.keyEquivalentModifierMask=modifiers;return item
    }
    func fileMenu()->NSMenu{
        let m=NSMenu(title:"Файл")
        m.items=[item("Создать…",#selector(newAction(_:)),"n"),item("Открыть…",#selector(openAction(_:)),"o"),item("Добавить изображение слоем…",#selector(importAction(_:)),"o",[.command,.shift]),.separator(),item("Сохранить проект",#selector(saveAction(_:)),"s"),item("Сохранить проект как…",#selector(saveAsAction(_:)),"s",[.command,.shift]),item("Экспорт изображения…",#selector(exportAction(_:)),"e",[.command,.shift]),.separator(),item("Печать…",#selector(printAction(_:)),"p")];return m
    }
    func editMenu()->NSMenu{
        let m=NSMenu(title:"Правка")
        m.items=[item("Отменить",#selector(undoAction(_:)),"z"),item("Повторить",#selector(redoAction(_:)),"z",[.command,.shift]),.separator(),item("Вырезать",#selector(cutAction(_:)),"x"),item("Копировать",#selector(copyAction(_:)),"c"),item("Копировать все слои",#selector(copyMergedAction(_:)),"c",[.command,.shift]),item("Вставить",#selector(pasteAction(_:)),"v"),item("Удалить",#selector(deleteAction(_:))),.separator(),item("Выделить всё",#selector(selectAllAction(_:)),"a"),item("Снять выделение",#selector(deselectAction(_:)),"d"),.separator(),item("Поменять цвета местами",#selector(swapColorsAction(_:)))];return m
    }
    func imageMenu()->NSMenu{
        let m=NSMenu(title:"Изображение")
        m.items=[item("Обрезать по выделению",#selector(cropAction(_:)),"x",[.command,.shift]),item("Изменить размер…",#selector(resizeAction(_:)),"r"),item("Размер холста…",#selector(canvasSizeAction(_:)),"r",[.command,.shift]),item("Наклонить…",#selector(skewAction(_:))),.separator(),item("Повернуть вправо на 90°",#selector(rotateRightAction(_:))),item("Повернуть влево на 90°",#selector(rotateLeftAction(_:))),item("Повернуть на 180°",#selector(rotate180Action(_:))),item("Повернуть на угол…",#selector(rotateAngleAction(_:))),item("Отразить по горизонтали",#selector(flipHorizontalAction(_:))),item("Отразить по вертикали",#selector(flipVerticalAction(_:))),.separator(),item("Удалить фон",#selector(removeBackgroundAction(_:))),item("Инвертировать цвета",#selector(invertAction(_:)),"i",[.command,.shift]),item("Оттенки серого",#selector(grayscaleAction(_:)))];return m
    }
    func layersMenu()->NSMenu{
        let m=NSMenu(title:"Слои");m.items=[item("Новый слой",#selector(addLayerAction(_:)),"n",[.command,.shift]),item("Дублировать слой",#selector(duplicateLayerAction(_:))),item("Объединить с нижним",#selector(mergeLayerAction(_:)),"e"),item("Объединить видимые",#selector(flattenAction(_:))),item("Переименовать слой…",#selector(renameLayerAction(_:))),item("Удалить слой",#selector(deleteLayerAction(_:)))];return m
    }
    func viewMenu()->NSMenu{
        let m=NSMenu(title:"Вид")
        let grid=item("Сетка пикселей (от 400%)",#selector(toggleGrid(_:)),"g",[.command,.shift]);grid.state=canvas.showGrid ? .on : .off
        let rulers=item("Линейки",#selector(toggleRulers(_:)));rulers.state=canvas.showRulers ? .on : .off
        let layers=item("Панель слоёв",#selector(toggleLayers(_:)));layers.state=sidebar.isHidden ? .off : .on
        m.items=[item("Увеличить",#selector(zoomInAction(_:)),"+"),item("Уменьшить",#selector(zoomOutAction(_:)),"-"),item("По размеру окна",#selector(fitAction(_:)),"0"),item("Реальный размер",#selector(actualSizeAction(_:)),"1"),.separator(),grid,rulers,layers,.separator(),item("Светлая тема",#selector(lightThemeAction(_:))),item("Тёмная тема",#selector(darkThemeAction(_:))),item("Как в системе",#selector(systemThemeAction(_:))),.separator(),item("Полный экран",#selector(fullScreenAction(_:)),"f",[.command,.control])];return m
    }
    func popup(_ menu:NSMenu){menu.popUp(positioning:nil,at:CGPoint(x:100,y:(window?.contentView?.bounds.height ?? 800)-39),in:window?.contentView)}
    func showFileMenu(){popup(fileMenu())}
    func showEditMenu(){popup(editMenu())}
    func showViewMenu(){popup(viewMenu())}
    func showRotateMenu(){popup(imageMenu())}
    func showSelectionMenu(){
        let m=NSMenu();m.items=[item("Прямоугольное выделение",#selector(rectSelectionAction(_:))),item("Произвольное выделение",#selector(lassoAction(_:))),item("Перемещение",#selector(moveToolAction(_:))),.separator(),item("Выделить всё",#selector(selectAllAction(_:))),item("Снять выделение",#selector(deselectAction(_:))),.separator()]
        let t=item("Прозрачное выделение (цвет 2)",#selector(toggleTransparentSelection(_:)));t.state=transparentSelection ? .on : .off;m.addItem(t);popup(m)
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
        guard let image=NSImage(pasteboard:NSPasteboard.general),let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else{updateStatus("В буфере обмена нет изображения");return}
        do{let raster=try Raster(cgImage:cg);expandForImport(raster);canvas.paste(raster)}catch{self.error(error)}
    }
    @objc func deleteAction(_ sender:Any?){canvas.deleteSelection()}
    @objc func selectAllAction(_ sender:Any?){if let text=window?.firstResponder as? NSTextView{text.selectAll(sender)}else{setTool(.select);canvas.selectAll()}}
    @objc func deselectAction(_ sender:Any?){canvas.finishEditing()}
    func confirmDiscard()->Bool{
        guard paintDocument.isDirty else{return true}
        let a=NSAlert();a.messageText="Сохранить изменения?";a.informativeText="\(paintDocument.fileURL?.lastPathComponent ?? "Без имени") содержит несохранённые изменения."
        a.addButton(withTitle:"Сохранить");a.addButton(withTitle:"Отмена");a.addButton(withTitle:"Не сохранять")
        switch a.runModal(){case .alertFirstButtonReturn:return saveDocument();case .alertThirdButtonReturn:return true;default:return false}
    }
    func replaceDocument(_ state:PaintState,url:URL?=nil){
        canvas.cancelSelection();recoveryWork?.cancel();paintDocument=PaintDocument(state:state);paintDocument.fileURL=url;connectDocument();canvas.invalidateImage();refreshAll();fitAction(nil)
    }
    @objc func newAction(_ sender:Any?){
        canvas.finishEditing();guard confirmDiscard() else{return}
        let a=NSAlert();a.messageText="Новое изображение";a.informativeText="Укажите размер холста в пикселях."
        let w=numberField("1152"),h=numberField("720")
        let transparent=NSButton(checkboxWithTitle:"Прозрачный фон",target:nil,action:nil)
        let box=UI.column([UI.row([UI.label("Ширина",size:12),w,UI.label("Высота",size:12),h],spacing:10),transparent],spacing:12);box.frame=CGRect(x:0,y:0,width:350,height:68);a.accessoryView=box
        a.addButton(withTitle:"Создать");a.addButton(withTitle:"Отмена")
        if a.runModal() == .alertFirstButtonReturn{
            guard Raster.validSize(w.integerValue,h.integerValue) else{error(RasterError.invalidSize);return}
            replaceDocument(PaintState(width:w.integerValue,height:h.integerValue,transparent:transparent.state == .on));try? FileManager.default.removeItem(at:Self.recoveryURL)
        }
    }
    @objc func openAction(_ sender:Any?){
        canvas.finishEditing();let panel=NSOpenPanel();panel.allowedContentTypes=[.image,UTType(filenameExtension:"paintmac") ?? .data];panel.allowsOtherFileTypes=true;panel.canChooseDirectories=false
        if panel.runModal() == .OK,let url=panel.url{openDocument(url)}
    }
    func openDocument(_ url:URL){
        canvas.finishEditing();guard confirmDiscard() else{return}
        do{
            let state:PaintState
            if url.pathExtension.lowercased()=="paintmac"{state=try ProjectCodec.decode(Data(contentsOf:url))}
            else{let image=try Raster(contentsOf:url);var s=PaintState(width:image.width,height:image.height,transparent:true);s.layers[0]=PaintLayer(name:url.deletingPathExtension().lastPathComponent,raster:image);state=s}
            replaceDocument(state,url:url);NSDocumentController.shared.noteNewRecentDocumentURL(url)
        }catch{self.error(error)}
    }
    @objc func importAction(_ sender:Any?){let p=NSOpenPanel();p.allowedContentTypes=[.image];if p.runModal() == .OK,let url=p.url{importImage(url)}}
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
        if saveAs || destination?.pathExtension.lowercased() != "paintmac"{
            let panel=NSSavePanel();panel.title="Сохранить проект со слоями";panel.allowedContentTypes=[UTType(filenameExtension:"paintmac") ?? .data];panel.canCreateDirectories=true
            panel.nameFieldStringValue=(paintDocument.fileURL?.deletingPathExtension().lastPathComponent ?? "Без имени")+".paintmac"
            guard panel.runModal() == .OK,let url=panel.url else{return false};destination=url
        }
        guard let url=destination else{return false}
        do{try ProjectCodec.encode(paintDocument.state).write(to:url,options:.atomic);paintDocument.markSaved(url:url);NSDocumentController.shared.noteNewRecentDocumentURL(url);updateStatus("Проект сохранён");return true}catch{self.error(error);return false}
    }
    @objc func exportAction(_ sender:Any?){
        canvas.finishEditing();let panel=NSSavePanel();panel.title="Экспорт изображения";panel.nameFieldStringValue=(paintDocument.fileURL?.deletingPathExtension().lastPathComponent ?? "Без имени")+".png"
        let formats=["PNG — с прозрачностью","JPEG — белый фон","TIFF — с прозрачностью","BMP — белый фон","GIF","HEIC — белый фон"]
        let picker=NSPopUpButton(frame:CGRect(x:0,y:0,width:250,height:28));picker.addItems(withTitles:formats)
        let target=ExportFormatTarget(panel:panel);picker.target=target;picker.action=#selector(ExportFormatTarget.changed(_:));panel.allowedContentTypes=[.png]
        let box=UI.row([UI.label("Формат",size:12),picker],spacing:10);box.frame=CGRect(x:0,y:0,width:340,height:32);panel.accessoryView=box
        if panel.runModal() == .OK,let url=panel.url{
            do{let type=ExportFormatTarget.extensions[picker.indexOfSelectedItem];try paintDocument.state.composite().encoded(type:type).write(to:url,options:.atomic);updateStatus("Экспортировано: \(url.lastPathComponent)")}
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
        let a=NSAlert();a.messageText=scale ? "Изменить размер" : "Размер холста";a.informativeText=scale ? "Масштабировать \(selected != nil ? "выделение" : "все слои") изображения." : "Холст расширяется справа и снизу. При уменьшении края обрезаются."
        let w=numberField("\(sourceW)"),h=numberField("\(sourceH)")
        let aspect=NSButton(checkboxWithTitle:"Сохранить пропорции (по ширине)",target:nil,action:nil);aspect.state = .on;aspect.isHidden = !scale
        let nearest=NSButton(checkboxWithTitle:"Чёткие пиксели без сглаживания",target:nil,action:nil);nearest.isHidden = !scale
        let unit=NSPopUpButton();unit.addItems(withTitles:["Пиксели","Проценты"]);unit.isHidden = !scale
        let box=UI.column([UI.row([UI.label("Ширина"),w,UI.label("Высота"),h,unit],spacing:8),aspect,nearest],spacing:10);box.frame=CGRect(x:0,y:0,width:460,height:100);a.accessoryView=box
        a.addButton(withTitle:"Применить");a.addButton(withTitle:"Отмена")
        guard a.runModal() == .alertFirstButtonReturn else{return}
        var nw=w.integerValue,nh=h.integerValue
        if unit.indexOfSelectedItem==1{nw=Int((Double(sourceW)*Double(nw)/100).rounded());nh=Int((Double(sourceH)*Double(nh)/100).rounded())}
        if scale && aspect.state == .on{nh=max(1,Int((Double(sourceH)*Double(nw)/Double(sourceW)).rounded()))}
        guard Raster.validSize(nw,nh),nw*nh*paintDocument.state.layers.count<=64_000_000 else{error(RasterError.invalidSize);return}
        if scale && selected != nil { _=canvas.transformSelection{$0.resized(width:nw,height:nh,smooth:nearest.state != .on)} }
        else{canvas.finishEditing();paintDocument.perform(scale ? "Изменить размер" : "Размер холста"){$0.resize(width:nw,height:nh,scale:scale,smooth:nearest.state != .on)};fitAction(nil)}
    }
    @objc func skewAction(_ sender:Any?){
        canvas.commitFloating();let a=NSAlert();a.messageText="Наклон изображения";a.informativeText="Углы от −60° до 60°. Применяется к активному слою или выделению."
        let x=NSTextField(string:"0"),y=NSTextField(string:"0");x.widthAnchor.constraint(equalToConstant:70).isActive=true;y.widthAnchor.constraint(equalToConstant:70).isActive=true
        let row=UI.row([UI.label("По горизонтали"),x,UI.label("По вертикали"),y]);row.frame=CGRect(x:0,y:0,width:400,height:32);a.accessoryView=row;a.addButton(withTitle:"Применить");a.addButton(withTitle:"Отмена")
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
        let a=NSAlert();a.messageText="Произвольный поворот";a.informativeText="Угол в градусах, по часовой стрелке. Активный слой будет расширен до границ результата."
        let angle=NSTextField(string:"15");angle.frame=CGRect(x:0,y:0,width:180,height:26);a.accessoryView=angle;a.addButton(withTitle:"Повернуть");a.addButton(withTitle:"Отмена")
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
    func showLayerLimit(){updateStatus("Достигнут лимит слоёв / памяти. Объедините существующие слои.");NSSound.beep()}
    @objc func addLayerAction(_ sender:Any?){canvas.finishEditing();guard paintDocument.canAddLayer() else{showLayerLimit();return};paintDocument.addLayer()}
    @objc func duplicateLayerAction(_ sender:Any?){canvas.finishEditing();guard paintDocument.canAddLayer() else{showLayerLimit();return};paintDocument.duplicateLayer()}
    @objc func deleteLayerAction(_ sender:Any?){canvas.finishEditing();paintDocument.deleteLayer()}
    @objc func mergeLayerAction(_ sender:Any?){canvas.finishEditing();paintDocument.mergeDown()}
    @objc func flattenAction(_ sender:Any?){canvas.finishEditing();paintDocument.perform("Объединить видимые"){s in let r=s.composite();s.layers=[PaintLayer(name:"Изображение",raster:r)];s.activeIndex=0}}
    @objc func renameLayerAction(_ sender:Any?){renameLayer(at:paintDocument.state.activeIndex)}
    func renameLayer(at index:Int){
        canvas.finishEditing();let a=NSAlert();a.messageText="Имя слоя";let field=NSTextField(string:paintDocument.state.layers[index].name);field.frame=CGRect(x:0,y:0,width:280,height:26);a.accessoryView=field;a.addButton(withTitle:"Переименовать");a.addButton(withTitle:"Отмена")
        if a.runModal() == .alertFirstButtonReturn,!field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{paintDocument.perform("Переименовать слой"){$0.layers[index].name=field.stringValue}}
    }
    func moveLayer(by delta:Int){canvas.finishEditing();let i=paintDocument.state.activeIndex,j=i+delta;guard paintDocument.state.layers.indices.contains(j) else{return};paintDocument.perform("Порядок слоёв"){$0.layers.swapAt(i,j);$0.activeIndex=j}}
    @objc func removeBackgroundAction(_ sender:Any?){
        canvas.finishEditing();guard ensureEditableLayer() else{return};isBusy=true;updateStatus("Удаление фона…")
        let index=paintDocument.state.activeIndex,image=paintDocument.state.layers[index].raster.image(),revision=paintDocument.state.revision
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            do{
                let handler=VNImageRequestHandler(cgImage:image,options:[:]);let request=VNGenerateForegroundInstanceMaskRequest();try handler.perform([request])
                guard let result=request.results?.first,!result.allInstances.isEmpty else{throw BackgroundError.noSubject}
                let buffer=try result.generateMaskedImage(ofInstances:result.allInstances,from:handler,croppedToInstancesExtent:false)
                let ci=CIImage(cvPixelBuffer:buffer);let context=CIContext(options:[.useSoftwareRenderer:false])
                guard let cg=context.createCGImage(ci,from:ci.extent) else{throw BackgroundError.noSubject}
                let raster=try Raster(cgImage:cg)
                DispatchQueue.main.async{guard let self else{return};self.isBusy=false;guard self.paintDocument.state.revision==revision else{return};self.paintDocument.perform("Удалить фон"){$0.layers[index].raster=raster};self.updateStatus("Фон удалён")}
            }catch{DispatchQueue.main.async{guard let self else{return};self.isBusy=false;self.updateStatus("Не удалось удалить фон");self.error(error)}}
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
    func setTheme(_ appearance:NSAppearance?){NSApp.appearance=appearance;window?.effectiveAppearance.performAsCurrentDrawingAppearance{refreshLayers()};window?.contentView?.needsDisplay=true;canvas.needsDisplay=true}
    @objc func lightThemeAction(_ sender:Any?){setTheme(NSAppearance(named:.aqua))}
    @objc func darkThemeAction(_ sender:Any?){setTheme(NSAppearance(named:.darkAqua))}
    @objc func systemThemeAction(_ sender:Any?){setTheme(nil)}
    @objc func fullScreenAction(_ sender:Any?){window?.toggleFullScreen(sender)}
    @objc func helpAction(_ sender:Any?){
        let a=NSAlert();a.messageText="Paint для Mac";a.informativeText="B — кисть · P — карандаш · G — заливка\nE — ластик · I — пипетка · T — текст\nM — выделение · L — лассо · V — перемещение\nU — фигуры · Z — лупа · X — поменять цвета\n[ / ] — размер кисти · D — чёрный и белый\n\nShift — прямая линия, квадрат или круг\nOption + щелчок — взять цвет\nПравая кнопка — рисовать цветом 2\nПробел + перетаскивание — двигать холст\n⌘ + колесо / жест щипка — масштаб\n⌘Enter — применить текст\nВыделение: стрелки — сдвиг, Enter — применить\nМногоугольник: щелчки по вершинам, двойной — закончить\nКривая: проведите линию, затем перетащите изгиб\n\n⌘S сохраняет проект .paintmac со слоями.\n⇧⌘E экспортирует обычное изображение.\nПроекты Microsoft .paint и облачный Copilot не поддерживаются.";a.addButton(withTitle:"Понятно");a.runModal()
    }
}

private enum BackgroundError:LocalizedError{
    case noSubject
    var errorDescription:String?{"Не удалось выделить объект. Попробуйте фотографию с хорошо различимым передним планом."}
}
final class ExportFormatTarget:NSObject{
    static let extensions=["png","jpg","tiff","bmp","gif","heic"]
    let panel:NSSavePanel
    init(panel:NSSavePanel){self.panel=panel}
    @objc func changed(_ sender:NSPopUpButton){let ext=Self.extensions[sender.indexOfSelectedItem];panel.allowedContentTypes=[UTType(filenameExtension:ext) ?? .image];panel.nameFieldStringValue=(panel.nameFieldStringValue as NSString).deletingPathExtension+"."+ext}
}
