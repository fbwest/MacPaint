import AppKit
import MacPaintCore
#if canImport(ImagePlayground)
import ImagePlayground
#endif

struct MagicSnapshot {
    let document: MacPaintDocument
    let key: MagicSourceKey
    let raster: Raster
    let selectionMask: SelectionMask?
    init(editor: EditorController) {
        document = editor.paintDocument
        let state = document.state, layer = state.layers[state.activeIndex]
        key = MagicSourceKey(document: ObjectIdentifier(document), revision: state.revision, layer: layer.id)
        raster = layer.raster; selectionMask = editor.canvas.currentSelectionMask()
    }
    func isCurrent(in editor: EditorController) -> Bool {
        let state = editor.paintDocument.state
        return document === editor.paintDocument && key.revision == state.revision && key.layer == state.layers[state.activeIndex].id
    }
}

extension EditorController {
    func makeMagicTools() -> NSView {
        magicButtons.removeAll()
        let remove = ActionButton(L("Удалить фон"), symbol:"person.crop.rectangle", width:160, height:25, isMomentary:true) { [weak self] in self?.removeBackgroundAction(nil) }
        remove.identifier = NSUserInterfaceItemIdentifier("magic.removeBackground")
        let select = ActionButton(L("Выделить объект"), symbol:MacPaintTool.objectSelect.symbol, tip:L("Выделить объект (O)"), width:160, height:25) { [weak self] in self?.objectSelectAction(nil) }
        select.identifier = NSUserInterfaceItemIdentifier("magic.selectObject"); toolButtons[.objectSelect] = select
        let erase = ActionButton(L("Умное удаление"), symbol:MacPaintTool.smartRemove.symbol, tip:L("Умное удаление (R) — закрасьте деталь целиком, фон восстановится после мазка"), width:132, height:25) { [weak self] in self?.smartRemoveAction(nil) }
        erase.identifier = NSUserInterfaceItemIdentifier("magic.smartRemove"); toolButtons[.smartRemove] = erase
        for button in [remove, select, erase] { button.alignTitleToIconColumn() }
        let more = ActionButton(symbol:"ellipsis", tip:L("Все инструменты магии"), width:25, height:25, isMomentary:true) { [weak self] in guard let self else{return};self.popup(self.magicMenu()) }
        magicButtons = [remove, select, erase, more]
        for button in magicButtons { button.contentTintColor = .labelColor }
        return UI.column([remove, select, UI.row([erase,more],spacing:3)], spacing:3)
    }

    func magicMenu() -> NSMenu {
        let menu = NSMenu(title:L("Магия"))
        let tools: [(String, Selector, MacPaintTool)] = [
            ("Выделить объект",#selector(objectSelectAction(_:)),.objectSelect),
            ("Волшебная палочка",#selector(magicWandAction(_:)),.magicWand),
            ("Умная рамка",#selector(smartBoxAction(_:)),.smartBox),
            ("Умная кисть",#selector(smartBrushAction(_:)),.smartBrush),
            ("Умное удаление",#selector(smartRemoveAction(_:)),.smartRemove)
        ]
        for (title,action,tool) in tools {
            let entry = item(L(title),action); entry.image = UI.symbol(tool.symbol); entry.state = self.tool == tool ? .on : .off
            if tool == .smartBox || tool == .smartBrush { entry.toolTip = L("macOS 27+: выделение по рамке или мазку. При первом использовании загружается модель.") }
            if tool == .smartRemove { entry.toolTip = L("Умное удаление (R) — закрасьте деталь целиком, фон восстановится после мазка") }
            menu.addItem(entry)
        }
        menu.addItem(item(L("Выделить передний план"),#selector(selectForegroundAction(_:))))
        menu.addItem(.separator())
        menu.addItem(item(L("Объект на новый слой"),#selector(objectToLayerAction(_:))))
        let erase = item(L("Стереть объект до прозрачности…"),#selector(eraseObjectAction(_:)))
        erase.toolTip = L("Удаляет выделенный объект, оставляя прозрачную область."); menu.addItem(erase)
        menu.addItem(.separator())
        menu.addItem(item(L("Удалить фон"),#selector(removeBackgroundAction(_:))))
        menu.addItem(item(L("Размыть фон…"),#selector(blurBackgroundAction(_:))))
        menu.addItem(item(L("Залить фон цветом 2…"),#selector(colorBackgroundAction(_:))))
        menu.addItem(item(L("Заменить фон изображением…"),#selector(replaceBackgroundAction(_:))))
        menu.addItem(.separator())
        menu.addItem(item(L("Распознать текст…"),#selector(recognizeTextAction(_:))))
        let generate = item(L("Создать изображение…"),#selector(generateImageAction(_:)))
        generate.toolTip = L("Image Playground. Требуется доступная Apple Intelligence; генерация может использовать облако Apple.")
        menu.addItem(generate)
        return menu
    }

    func refreshMagicButtons() {
        for button in magicButtons { button.isEnabled = !isBusy }
        canvas.needsDisplay = true
    }

    var magicToolHint: String? {
        switch tool {
        case .objectSelect: return L("Щёлкните объект · Shift — добавить · Option — исключить · V — переместить")
        case .smartBox: return L("Обведите объект рамкой · O — уточнить щелчками · V — переместить")
        case .smartBrush: return L("Проведите кистью по объекту · размер кисти задаётся выше · O — уточнить")
        case .smartRemove: return L("Закрасьте деталь целиком · [ / ] — размер · Esc — отменить · ⌘Z — вернуть")
        case .magicWand: return L("Щёлкните цвет · допуск задаётся выше · Shift — добавить · Option — исключить")
        default: return nil
        }
    }

    @objc func objectSelectAction(_ sender: Any?) { setTool(.objectSelect) }
    @objc func magicWandAction(_ sender: Any?) { setTool(.magicWand) }
    @objc func smartBoxAction(_ sender: Any?) { setTool(.smartBox) }
    @objc func smartBrushAction(_ sender: Any?) { setTool(.smartBrush) }
    @objc func smartRemoveAction(_ sender: Any?) { setTool(.smartRemove) }

    func smartRemove(points: [CGPoint], size: CGFloat) {
        let processor=magicProcessor
        runMagic(message:L("Восстановление фона… Esc — отменить"),operation: { snapshot in
            try await processor.removeDetails(raster:snapshot.raster,points:points,size:size,clipping:snapshot.selectionMask)
        }) { editor,_,result in
            // Keep the selection for the next stroke; every completed stroke is one history entry.
            guard result.bytes != editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster.bytes else {return}
            editor.paintDocument.perform("Умное удаление") { state in state.layers[state.activeIndex].raster=result }
            editor.updateStatus()
        }
    }

    func runMagic<Result>(message: String, operation: @escaping (MagicSnapshot) async throws -> Result,
                          completion: @escaping (EditorController, MagicSnapshot, Result) -> Void) {
        guard !isBusy, ensureEditableLayer() else { return }
        canvas.commitFloating()
        let snapshot = MagicSnapshot(editor:self)
        isBusy = true; updateStatus(message)
        magicTask = Task { [weak self] in
            do {
                let result = try await operation(snapshot)
                try Task.checkCancellation()
                guard let self else { return }
                self.isBusy = false; self.magicTask = nil
                guard snapshot.isCurrent(in:self) else { self.updateStatus(L("Изображение изменилось. Запустите инструмент ещё раз.")); return }
                self.updateStatus()
                completion(self,snapshot,result)
            } catch {
                guard let self else { return }
                self.isBusy = false; self.magicTask = nil
                // Vision can throw its own request-cancelled error when Esc cancels this task.
                if Task.isCancelled || error is CancellationError { self.updateStatus(L("Операция отменена")) }
                else { self.updateStatus(L("Не удалось выполнить действие")); self.error(error) }
            }
        }
    }

    func magicSelect(seed: MagicSeed, modifiers: NSEvent.ModifierFlags) {
        let processor = magicProcessor, selectedTool = tool, oldMask = canvas.currentSelectionMask(), tolerance = fillTolerance
        let adding = modifiers.contains(.shift), subtracting = modifiers.contains(.option)
        let state=paintDocument.state
        let sourceKey=MagicSourceKey(document:ObjectIdentifier(paintDocument),revision:state.revision,layer:state.layers[state.activeIndex].id)
        let refine = selectedTool == .objectSelect && magicSelectionKey == sourceKey
        if subtracting && oldMask == nil && !refine { updateStatus(magicToolHint);return }
        let refinesObject = selectedTool == .objectSelect && (refine || oldMask != nil) && (adding || subtracting)
        let refinement: MagicRefinement = refinesObject && subtracting ? .subtract : refinesObject && adding ? .add : .replace
        let progress=selectedTool == .magicWand ? L("Выделение цвета…") : L("Выделение объекта… При первом запуске может загружаться модель.")
        runMagic(message:progress, operation: { snapshot in
            if selectedTool == .magicWand, case let .point(point) = seed {
                return try await processor.colorSelection(raster:snapshot.raster,point:point,tolerance:tolerance)
            }
            return try await processor.selection(image:snapshot.raster.image(),key:snapshot.key,seed:seed,refinement:refinement,baseMask:refinesObject && !refine ? oldMask : nil)
        }) { editor,snapshot,result in
            let combines = !refinesObject && oldMask != nil && (adding || subtracting)
            let mask = combines ? oldMask!.combining(result,subtract:subtracting) : result
            editor.canvas.applySelectionMask(mask)
            editor.magicSelectionKey = selectedTool != .magicWand && !combines ? snapshot.key : nil
            editor.updateStatus(editor.magicToolHint)
        }
    }

    @objc func selectForegroundAction(_ sender: Any?) {
        let processor = magicProcessor
        runMagic(message:L("Выделение переднего плана…"),operation: { snapshot in
            try await processor.foregroundMask(image:snapshot.raster.image(),key:snapshot.key)
        }) { editor,_,mask in
            editor.setTool(.select); editor.canvas.applySelectionMask(mask)
        }
    }

    @objc func objectToLayerAction(_ sender: Any?) {
        guard !isBusy,ensureEditableLayer() else { return }
        guard paintDocument.canAddLayer() else { showLayerLimit(); return }
        canvas.commitFloating()
        if canvas.selection != nil, let selected = canvas.selectedImage() {
            let origin = canvas.selection!.origin
            var full = Raster(width:paintDocument.state.width,height:paintDocument.state.height);full.draw(selected,at:origin)
            addMagicObjectLayer(full); return
        }
        let processor = magicProcessor
        runMagic(message:L("Выделение переднего плана…"),operation: { snapshot in
            try await processor.background(raster:snapshot.raster,key:snapshot.key,mask:nil,effect:.transparent)
        }) { editor,_,raster in editor.addMagicObjectLayer(raster) }
    }

    func addMagicObjectLayer(_ raster: Raster) {
        guard paintDocument.canAddLayer() else { showLayerLimit(); return }
        canvas.finishEditing()
        paintDocument.addLayer(raster:raster,name:L("Объект"));updateStatus(L("Объект скопирован на новый слой"))
    }

    @objc func eraseObjectAction(_ sender: Any?) { backgroundMagic(.erase,titleKey:"Стереть объект до прозрачности…") }
    @objc func colorBackgroundAction(_ sender: Any?) { backgroundMagic(.color(Pixel(color:settings.secondary)),titleKey:"Залить фон цветом 2…") }
    @objc func blurBackgroundAction(_ sender: Any?) {
        guard !isBusy else { return }
        let alert = UI.alert();alert.messageText=L("Размыть фон")
        let slider=NSSlider(value:18,minValue:1,maxValue:80,target:nil,action:nil);slider.widthAnchor.constraint(equalToConstant:260).isActive=true
        alert.accessoryView=PanelAccessoryView(content:UI.formRow(L("Сила"),slider),minimumWidth:420)
        alert.addButton(withTitle:L("Продолжить"));alert.addButton(withTitle:L("Отмена"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        backgroundMagic(.blur(slider.doubleValue),titleKey:"Размыть фон")
    }
    @objc func replaceBackgroundAction(_ sender: Any?) {
        guard !isBusy else { return }
        let panel=NSOpenPanel();panel.allowedContentTypes=[.image];panel.title=L("Выберите изображение для фона")
        guard panel.runModal() == .OK,let url=panel.url else { return }
        do { backgroundMagic(.image(try Raster(contentsOf:url)),titleKey:"Заменить фон изображением…") } catch { self.error(error) }
    }

    func backgroundMagic(_ effect: MagicBackground, titleKey: String) {
        let processor=magicProcessor
        runMagic(message:L("Подготовка предпросмотра…"),operation: { snapshot in
            try await processor.background(raster:snapshot.raster,key:snapshot.key,mask:snapshot.selectionMask,effect:effect)
        }) { editor,snapshot,result in editor.previewMagicResult(result,snapshot:snapshot,titleKey:titleKey) }
    }

    func makeMagicPreview(result: Raster, snapshot: MagicSnapshot, titleKey: String) -> NSAlert {
        let alert=UI.alert();alert.messageText=L(titleKey)
        alert.informativeText=L("Проверьте результат перед применением. Исходный слой можно сохранить скрытым под новой копией.")
        func preview(_ raster: Raster, title: String) -> NSView {
            let image=ThumbnailView();image.raster=raster
            image.widthAnchor.constraint(equalToConstant:280).isActive=true;image.heightAnchor.constraint(equalToConstant:220).isActive=true
            return UI.column([UI.label(title,size:12,color:.labelColor),image],spacing:6)
        }
        alert.accessoryView=PanelAccessoryView(content:UI.row([preview(snapshot.raster,title:L("До")),preview(result,title:L("После"))],spacing:16),minimumWidth:624)
        alert.addButton(withTitle:L("Применить"));alert.addButton(withTitle:L("Отмена"))
        let copy=alert.addButton(withTitle:L("На новый слой"));copy.isEnabled=paintDocument.canAddLayer()
        alert.layout();alert.window.title=alert.messageText
        return alert
    }

    func previewMagicResult(_ result: Raster, snapshot: MagicSnapshot, titleKey: String) {
        let response=makeMagicPreview(result:result,snapshot:snapshot,titleKey:titleKey).runModal()
        guard snapshot.isCurrent(in:self),response == .alertFirstButtonReturn || response == .alertThirdButtonReturn else { return }
        applyMagicResult(result,snapshot:snapshot,titleKey:titleKey,newLayer:response == .alertThirdButtonReturn)
    }

    func applyMagicResult(_ result: Raster, snapshot: MagicSnapshot, titleKey: String, newLayer: Bool) {
        guard snapshot.isCurrent(in:self) else { return }
        if newLayer && !paintDocument.canAddLayer() { showLayerLimit();return }
        canvas.finishEditing()
        paintDocument.perform(titleKey) { state in
            if newLayer {
                let index=state.activeIndex
                state.layers[index].visible=false
                var layer=MacPaintLayer(name:state.layers[index].name+" · "+L(titleKey).replacingOccurrences(of:"…",with:""),raster:result)
                layer.opacity=state.layers[index].opacity
                state.layers.insert(layer,at:index+1);state.activeIndex=index+1
            } else { state.layers[state.activeIndex].raster=result }
        }
        updateStatus(L("Готово"))
    }

    @objc func recognizeTextAction(_ sender: Any?) {
        guard !isBusy else { return }
        canvas.commitFloating()
        guard let source=canvas.selectedImage() else { return }
        let origin=canvas.selection?.origin ?? CGPoint(x:24,y:24),processor=magicProcessor
        runMagic(message:L("Распознавание текста…"),operation: { _ in try await processor.recognizeText(image:source.image()) }) { editor,_,text in
            let alert=UI.alert();alert.messageText=L("Распознанный текст")
            alert.informativeText=L("Текст можно исправить, скопировать или добавить на холст для редактирования.")
            let field=NSTextView(frame:CGRect(x:0,y:0,width:440,height:240));field.isRichText=false;field.font = .systemFont(ofSize:14);field.string=text
            let scroll=NSScrollView();scroll.hasVerticalScroller=true;scroll.documentView=field
            scroll.widthAnchor.constraint(equalToConstant:440).isActive=true;scroll.heightAnchor.constraint(equalToConstant:240).isActive=true
            alert.accessoryView=PanelAccessoryView(content:scroll,minimumWidth:488)
            alert.addButton(withTitle:L("Скопировать"));alert.addButton(withTitle:L("Закрыть"));alert.addButton(withTitle:L("Текст на холст"))
            let response=alert.runModal()
            if response == .alertFirstButtonReturn { NSPasteboard.general.clearContents();NSPasteboard.general.setString(field.string,forType:.string) }
            if response == .alertThirdButtonReturn { editor.canvas.finishEditing();editor.canvas.addRecognizedText(field.string,at:origin) }
        }
    }

    static var imagePlaygroundAvailable: Bool {
        #if canImport(ImagePlayground)
        if #available(macOS 15.1, *) { return ImagePlaygroundViewController.isAvailable }
        #endif
        return false
    }

    func addGeneratedImage(_ raster: Raster) {
        guard paintDocument.canAddLayer() else { showLayerLimit();return }
        canvas.finishEditing()
        paintDocument.addLayer(raster:raster,name:L("Созданное изображение"),expandingCanvas:true)
        fitAction(nil)
        updateStatus(L("Готово"))
    }

    @objc func generateImageAction(_ sender: Any?) {
        guard !isBusy else { return }
        #if canImport(ImagePlayground)
        if #available(macOS 15.1, *),Self.imagePlaygroundAvailable {
            guard paintDocument.canAddLayer() else { showLayerLimit();return }
            canvas.finishEditing()
            let presenter=MagicPlaygroundPresenter(editor:self);magicPlayground=presenter;presenter.show();return
        }
        #endif
        let alert=UI.alert();alert.messageText=L("Image Playground недоступен")
        alert.informativeText=L("Требуются macOS 15.1 или новее и доступная Apple Intelligence. Проверьте её настройки, язык и регион.")
        alert.addButton(withTitle:L("Понятно"));alert.runModal()
    }
}

#if canImport(ImagePlayground)
@available(macOS 15.1, *)
final class MagicPlaygroundPresenter: NSObject, ImagePlaygroundViewController.Delegate {
    private weak var editor: EditorController?
    private let presenter=NSViewController()
    let playground=ImagePlaygroundViewController()
    private let snapshot: MagicSnapshot
    init(editor: EditorController) { self.editor=editor;snapshot=MagicSnapshot(editor:editor);super.init() }
    func show() {
        guard let editor,let root=editor.window?.contentView else { return }
        presenter.view=NSView(frame:.zero);root.addSubview(presenter.view)
        playground.delegate=self
        editor.isBusy=true
        presenter.presentAsSheet(playground)
    }
    private func close() {
        presenter.dismiss(playground);presenter.view.removeFromSuperview()
        editor?.isBusy=false;editor?.magicPlayground=nil
    }
    func imagePlaygroundViewController(_ imagePlaygroundViewController: ImagePlaygroundViewController,didCreateImageAt imageURL: URL) {
        guard let editor else { close();return }
        do {
            let raster=try Raster(contentsOf:imageURL)
            close()
            guard snapshot.isCurrent(in:editor) else { return }
            editor.addGeneratedImage(raster)
        } catch { close();editor.error(error) }
    }
    func imagePlaygroundViewControllerDidCancel(_ imagePlaygroundViewController: ImagePlaygroundViewController) { close() }
}
#endif
