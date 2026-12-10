import AppKit
import MacPaintCore

final class EditorController:NSWindowController,NSWindowDelegate,NSMenuItemValidation,NSComboBoxDelegate {
    var paintDocument=MacPaintDocument()
    var tool:MacPaintTool = .brush
    var selectionTool:MacPaintTool = .select
    var selectionToolButton:ActionButton!
    var shape:MacPaintShape = .rectangle
    var settings=DrawingSettings(){didSet{canvas.needsDisplay=true;refreshShapeStyleButtons()}}
    var fillTolerance=24
    var transparentSelection=false
    var textUnderline=false
    var textOpaque=false
    var textBold=false
    var textItalic=false
    var textAlignment:NSTextAlignment = .left
    var fontFamily="Helvetica"
    var fontSize:CGFloat=32
    var currentFont:NSFont {
        var font=NSFont(name:fontFamily,size:fontSize) ?? .systemFont(ofSize:fontSize)
        var traits:NSFontTraitMask=[];if textBold{traits.insert(.boldFontMask)};if textItalic{traits.insert(.italicFontMask)}
        font=NSFontManager.shared.convert(font,toHaveTrait:traits);return font
    }
    let canvas=CanvasView()
    let scroll=CanvasScrollView()
    var sidebar=SurfaceView()
    var sidebarContainer=NSView()
    var layerStack=TopStackView()
    var statusLabel=UI.label("",size:11)
    var dimensionsLabel=UI.label("",size:11)
    var coordinatesLabel=UI.label("",size:11)
    var zoomPicker=NSComboBox()
    var sizeLabel=UI.label("6 px",size:11)
    var opacityLabel=UI.label("100%",size:11)
    var layerOpacity=NSSlider(value:1,minValue:0,maxValue:1,target:nil,action:nil)
    var zoomSlider=NSSlider(value:log2(0.75),minValue:log2(0.1),maxValue:log2(32),target:nil,action:nil)
    var sizeSlider=NSSlider(value:6,minValue:1,maxValue:100,target:nil,action:nil)
    var opacitySlider=NSSlider(value:1,minValue:0.01,maxValue:1,target:nil,action:nil)
    var toolButtons:[MacPaintTool:ActionButton]=[:]
    var shapeButtons:[MacPaintShape:ShapeButton]=[:]
    var outlineStyleButton:ShapeStyleButton?
    var fillStyleButton:ShapeStyleButton?
    var swatches:[Swatch]=[]
    var colorOne:Swatch!
    var colorTwo:Swatch!
    var brushPicker:NSPopUpButton!
    var layerToggle:ActionButton!
    var undoButton:ActionButton!
    var redoButton:ActionButton!
    var properties=NSStackView()
    var textProperties=NSStackView()
    var normalProperties=NSStackView()
    var selectionProperties=NSStackView()
    var recoveryWork:DispatchWorkItem?
    var layerWidth:NSLayoutConstraint!
    var magicButtons:[ActionButton]=[]
    let magicProcessor=MagicImageProcessor()
    var magicTask:Task<Void,Never>?
    var magicPlayground:AnyObject?
    var magicSelectionKey:MagicSourceKey?
    var selectionHint:NSTextField?
    var isBusy=false {didSet{refreshMagicButtons()}}
    var colorTargetSecondary=false
    var discardConfirmedForClose=false
    static var recoveryURL:URL {
        let folder:URL
        if AppRunMode.isVerification {
            folder=FileManager.default.temporaryDirectory.appendingPathComponent("MacPaint-Verification-\(ProcessInfo.processInfo.processIdentifier)",isDirectory:true)
        } else {
            folder=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("MacPaint",isDirectory:true)
        }
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let current=folder.appendingPathComponent("Recovery.macpaint")
        let marker=folder.appendingPathComponent("LegacyRecoveryMigrated")
        if !AppRunMode.isVerification && !FileManager.default.fileExists(atPath:marker.path) {
            let legacy=folder.deletingLastPathComponent().appendingPathComponent("PaintMac/Recovery.paintmac")
            if !FileManager.default.fileExists(atPath:current.path),FileManager.default.fileExists(atPath:legacy.path) {
                try? FileManager.default.copyItem(at:legacy,to:current)
            }
            try? Data().write(to:marker)
        }
        return current
    }
    init(){
        let window=NSWindow(contentRect:CGRect(x:0,y:0,width:1340,height:860),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        super.init(window:window);window.contentView=SurfaceView();window.delegate=self;window.title=L("Без имени — MacPaint");window.minSize=CGSize(width:1024,height:640)
        window.isReleasedWhenClosed=false;if !AppRunMode.isVerification{window.setFrameAutosaveName("MacPaintMainWindow")};window.center()
        buildInterface();connectDocument();canvas.registerForDraggedTypes([.fileURL]);window.makeFirstResponder(canvas)
        NSColorPanel.shared.showsAlpha=true;refreshAll()
    }
    required init?(coder:NSCoder){fatalError()}
    func connectDocument(){paintDocument.onChange={ [weak self] in self?.documentChanged() }}
    private func buildInterface(){
        guard let root=window?.contentView else{return}
        let ribbon=buildRibbon(),bar=buildProperties(),footer=buildStatus()
        let body=NSView()
        scroll.hasHorizontalScroller=true;scroll.hasVerticalScroller=true;scroll.autohidesScrollers=true;scroll.drawsBackground=false;scroll.documentView=canvas
        scroll.onResize={ [weak self] in guard let self else{return};self.canvas.layoutCanvas(in:self.scroll.contentSize) }
        canvas.editor=self;canvas.clipsToBounds=true
        buildSidebar()
        for view in [ribbon,bar,body,footer]{view.translatesAutoresizingMaskIntoConstraints=false;root.addSubview(view)}
        scroll.translatesAutoresizingMaskIntoConstraints=false;sidebar.translatesAutoresizingMaskIntoConstraints=false;sidebarContainer.translatesAutoresizingMaskIntoConstraints=false
        sidebarContainer.clipsToBounds=true
        body.addSubview(scroll);body.addSubview(sidebarContainer);sidebarContainer.addSubview(sidebar)
        layerWidth=sidebarContainer.widthAnchor.constraint(equalToConstant:216)
        NSLayoutConstraint.activate([
            ribbon.topAnchor.constraint(equalTo:root.topAnchor),ribbon.leadingAnchor.constraint(equalTo:root.leadingAnchor),ribbon.trailingAnchor.constraint(equalTo:root.trailingAnchor),ribbon.heightAnchor.constraint(equalToConstant:138),
            bar.topAnchor.constraint(equalTo:ribbon.bottomAnchor),bar.leadingAnchor.constraint(equalTo:root.leadingAnchor),bar.trailingAnchor.constraint(equalTo:root.trailingAnchor),bar.heightAnchor.constraint(equalToConstant:38),
            body.topAnchor.constraint(equalTo:bar.bottomAnchor),body.leadingAnchor.constraint(equalTo:root.leadingAnchor),body.trailingAnchor.constraint(equalTo:root.trailingAnchor),body.bottomAnchor.constraint(equalTo:footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo:root.leadingAnchor),footer.trailingAnchor.constraint(equalTo:root.trailingAnchor),footer.bottomAnchor.constraint(equalTo:root.bottomAnchor),footer.heightAnchor.constraint(equalToConstant:32),
            scroll.leadingAnchor.constraint(equalTo:body.leadingAnchor),scroll.topAnchor.constraint(equalTo:body.topAnchor),scroll.bottomAnchor.constraint(equalTo:body.bottomAnchor),scroll.trailingAnchor.constraint(equalTo:sidebarContainer.leadingAnchor),
            sidebarContainer.trailingAnchor.constraint(equalTo:body.trailingAnchor),sidebarContainer.topAnchor.constraint(equalTo:body.topAnchor),sidebarContainer.bottomAnchor.constraint(equalTo:body.bottomAnchor),layerWidth,
            sidebar.leadingAnchor.constraint(equalTo:sidebarContainer.leadingAnchor),sidebar.topAnchor.constraint(equalTo:sidebarContainer.topAnchor),sidebar.bottomAnchor.constraint(equalTo:sidebarContainer.bottomAnchor),sidebar.widthAnchor.constraint(equalToConstant:216)])
    }
    func refreshLanguage(){
        guard let root=window?.contentView else{return}
        let origin=scroll.contentView.bounds.origin,hidden=sidebar.isHidden
        let responder=window?.firstResponder
        let canvasHasFocus=responder === canvas || (responder as? NSView)?.isDescendant(of:canvas) == true
        // Keep the document, canvas, pending text, selection, zoom, and history intact.
        scroll.removeFromSuperview()
        for view in root.subviews{view.removeFromSuperview()}
        sidebar=SurfaceView();sidebarContainer=NSView();layerStack=TopStackView()
        statusLabel=UI.label("",size:11);dimensionsLabel=UI.label("",size:11);coordinatesLabel=UI.label("",size:11)
        zoomPicker=NSComboBox();sizeLabel=UI.label("\(Int(settings.size)) px",size:11);opacityLabel=UI.label("\(Int(settings.opacity*100))%",size:11)
        sizeSlider=NSSlider(value:Double(settings.size),minValue:1,maxValue:100,target:nil,action:nil)
        opacitySlider=NSSlider(value:Double(settings.opacity),minValue:0.01,maxValue:1,target:nil,action:nil)
        zoomSlider=NSSlider(value:log2(Double(canvas.zoom)),minValue:log2(0.1),maxValue:log2(32),target:nil,action:nil)
        layerOpacity=NSSlider(value:1,minValue:0,maxValue:1,target:nil,action:nil)
        properties=NSStackView();toolButtons.removeAll();shapeButtons.removeAll();swatches.removeAll()
        buildInterface()
        sidebar.isHidden=hidden;layerWidth.constant=hidden ? 0 : 216;layerToggle.state=hidden ? .off : .on
        refreshAll();updateTextStyleButtons();root.layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to:origin);scroll.reflectScrolledClipView(scroll.contentView)
        if canvasHasFocus,let responder{window?.makeFirstResponder(responder)}
    }
    func inset(_ inner:NSView,in outer:NSView,dx:CGFloat=12,dy:CGFloat=8){
        inner.translatesAutoresizingMaskIntoConstraints=false;outer.addSubview(inner)
        NSLayoutConstraint.activate([inner.leadingAnchor.constraint(equalTo:outer.leadingAnchor,constant:dx),inner.trailingAnchor.constraint(equalTo:outer.trailingAnchor,constant:-dx),inner.topAnchor.constraint(equalTo:outer.topAnchor,constant:dy),inner.bottomAnchor.constraint(equalTo:outer.bottomAnchor,constant:-dy)])
    }
    private func group(_ title:String,content:NSView,width:CGFloat)->NSView{
        let group=NSView();group.widthAnchor.constraint(equalToConstant:width).isActive=true
        let caption=UI.label(title,size:10);caption.alignment = .center
        let slot=NSView();slot.translatesAutoresizingMaskIntoConstraints=false;group.addSubview(slot)
        content.translatesAutoresizingMaskIntoConstraints=false;caption.translatesAutoresizingMaskIntoConstraints=false
        slot.addSubview(content);group.addSubview(caption)
        NSLayoutConstraint.activate([slot.topAnchor.constraint(equalTo:group.topAnchor,constant:7),slot.leadingAnchor.constraint(equalTo:group.leadingAnchor),slot.trailingAnchor.constraint(equalTo:group.trailingAnchor),slot.heightAnchor.constraint(equalToConstant:82),
            content.centerXAnchor.constraint(equalTo:slot.centerXAnchor),content.centerYAnchor.constraint(equalTo:slot.centerYAnchor),
            caption.bottomAnchor.constraint(equalTo:group.bottomAnchor,constant:-6),caption.leadingAnchor.constraint(equalTo:group.leadingAnchor),caption.trailingAnchor.constraint(equalTo:group.trailingAnchor)])
        return group
    }
    private func buildRibbon()->NSView{
        let host=NSScrollView();host.hasHorizontalScroller=true;host.hasVerticalScroller=false;host.autohidesScrollers=true;host.scrollerStyle = .legacy;host.drawsBackground=false
        let ribbon=UI.row([],spacing:4);ribbon.alignment = .top
        undoButton=ActionButton(symbol:"arrow.uturn.backward",tip:L("Отменить (⌘Z)"),width:32,isMomentary:true){[weak self] in self?.undoAction(nil)}
        redoButton=ActionButton(symbol:"arrow.uturn.forward",tip:L("Повторить (⇧⌘Z)"),width:32,isMomentary:true){[weak self] in self?.redoAction(nil)}
        let history=UI.column([undoButton,redoButton],spacing:4)
        let save=ActionButton(L("Сохранить"),symbol:"square.and.arrow.down",tip:L("Сохранить (⌘S)"),width:104,isMomentary:true,titleOffsetY:3){[weak self] in self?.saveAction(nil)}
        let export=ActionButton(L("Экспорт"),symbol:"square.and.arrow.up",width:104,isMomentary:true,titleOffsetY:3){[weak self] in self?.exportAction(nil)}
        for button in [save,export] { button.alignTitleToIconColumn() }
        let files=UI.column([save,export],spacing:4)
        let paste=ActionButton(symbol:"doc.on.clipboard",tip:L("Вставить"),width:34,isMomentary:true){[weak self] in self?.pasteAction(nil)}
        let clipboard=UI.column([paste,UI.row([ActionButton(symbol:"scissors",tip:L("Вырезать (⌘X)"),width:34,isMomentary:true){[weak self] in self?.cutAction(nil)},ActionButton(symbol:"doc.on.doc",tip:L("Копировать (⌘C)"),width:34,isMomentary:true){[weak self] in self?.copyAction(nil)}])],spacing:4)
        clipboard.alignment = .centerX
        selectionToolButton=ActionButton(symbol:selectionTool.symbol,tip:selectionTool.title,width:30){[weak self] in self?.activateSelectionTool()}
        let selectionMenuButton=ActionButton(symbol:"ellipsis",tip:L("Выбрать инструмент выделения"),width:30,isMomentary:true){[weak self] in self?.showSelectionMenu()}
        let imageTools=UI.column([
            UI.row([selectionToolButton,selectionMenuButton],spacing:4),
            UI.row([ActionButton(symbol:"crop",tip:L("Обрезать выделение (⇧⌘X)"),width:30,isMomentary:true){[weak self] in self?.cropAction(nil)},ActionButton(symbol:"arrow.up.left.and.arrow.down.right",tip:L("Изменить размер (⌘R)"),width:30,isMomentary:true){[weak self] in self?.resizeAction(nil)},ActionButton(symbol:"rotate.right",tip:L("Повернуть / отразить"),width:30,isMomentary:true){[weak self] in self?.showRotateMenu()}],spacing:4)
        ],spacing:3)
        let grid=NSGridView();grid.rowSpacing=5;grid.columnSpacing=5
        for row in [[MacPaintTool.pencil,.fill,.text],[.eraser,.eyedropper,.magnifier]] {
            grid.addRow(with:row.map { t in let b=ActionButton(symbol:t.symbol,tip:"\(t.title) (\(t.shortcut))",width:30){[weak self] in self?.setTool(t)};toolButtons[t]=b;return b })
        }
        let brush=ActionButton(L("Кисти"),symbol:"paintbrush.pointed.fill",width:104,height:46){[weak self] in self?.setTool(.brush)};brush.imagePosition = .imageAbove;toolButtons[.brush]=brush
        brushPicker=NSPopUpButton();brushPicker.isBordered=false;brushPicker.font = .systemFont(ofSize:10)
        brushPicker.addItems(withTitles:BrushStyle.allCases.map(\.title))
        for (index,style) in BrushStyle.allCases.enumerated() {brushPicker.item(at:index)?.image=UI.brushSample(style)}
        brushPicker.imagePosition = .imageLeading
        brushPicker.selectItem(at:BrushStyle.allCases.firstIndex(of:settings.brush) ?? 0);brushPicker.target=self;brushPicker.action=#selector(brushChanged(_:));brushPicker.widthAnchor.constraint(equalToConstant:144).isActive=true
        let brushes=UI.column([brush,brushPicker],spacing:3);brushes.alignment = .centerX
        let shapes=NSGridView();shapes.rowSpacing=0;shapes.columnSpacing=0
        for i in 0..<3 { shapes.addRow(with:(0..<8).map { j in
            let shape=MacPaintShape.allCases[i*8+j],b=ShapeButton(shape);shapeButtons[shape]=b
            b.onPick={ [weak self] in self?.shape=shape;self?.setTool(.shape) };return b
        }) }
        let outline=ShapeStyleButton(.outline,applied:settings.outlineShape)
        let fill=ShapeStyleButton(.fill,applied:settings.fillShape)
        outline.onToggle={ [weak self] in self?.settings.outlineShape.toggle() }
        fill.onToggle={ [weak self] in self?.settings.fillShape.toggle() }
        outlineStyleButton=outline;fillStyleButton=fill
        let styles=UI.column([outline,fill],spacing:6);styles.alignment = .centerX
        let shapeGroup=UI.row([shapes,styles],spacing:8)
        let colorSelectors=UI.column([],spacing:8)
        colorOne=Swatch(color:.black,size:32);colorOne.primary=true;colorOne.toolTip=L("Основной цвет")
        colorOne.onPick={ [weak self] _ in self?.chooseColor(secondary:false) }
        colorTwo=Swatch(color:.white,size:32);colorTwo.secondary=true;colorTwo.toolTip=L("Фоновый цвет / правая кнопка")
        colorTwo.onPick={ [weak self] _ in self?.chooseColor(secondary:true) }
        colorSelectors.addArrangedSubview(colorOne)
        colorSelectors.addArrangedSubview(colorTwo)
        let palette=UI.column([],spacing:1)
        palette.heightAnchor.constraint(equalToConstant:68).isActive=true
        let colors:[UInt32]=[0x000000,0x7f7f7f,0x880015,0xed1c24,0xff7f27,0xffc90e,0x22b14c,0x00a2e8,0x3f48cc,0xa349a4,
                            0xffffff,0xc3c3c3,0xb97a57,0xffaec9,0xffc99b,0xfff200,0xb5e61d,0x99d9ea,0x7092be,0xc8bfe7,
                            0xf2f2f2,0x9ca3af,0x4c2639,0xf06b79,0xc67c48,0xe8c75b,0x76b6a0,0x66bdb5,0x9ea8d5,0xd4a9cc]
        for row in 0..<3 { palette.addArrangedSubview(UI.row((0..<10).map { col in
            let hex=colors[row*10+col],color=NSColor(srgbRed:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255,alpha:1)
            let swatch=Swatch(color:color);swatches.append(swatch);swatch.toolTip=String(format:L("#%06X · правая кнопка: цвет 2"),hex)
            swatch.onPick={ [weak self] secondary in guard let self else{return};if secondary{self.settings.secondary=color}else{self.settings.color=color};self.refreshColors() };return swatch
        },spacing:1)) }
        let more=ActionButton(symbol:"slider.horizontal.3",tip:L("Изменить цвета"),width:25,isMomentary:true){[weak self] in self?.chooseColor(secondary:false)}
        let colorsContent=UI.row([colorSelectors,palette,more],spacing:7)
        layerToggle=ActionButton(symbol:"square.3.layers.3d",tip:L("Панель слоёв"),width:40,height:40){[weak self] in self?.toggleLayers(nil)};layerToggle.state = .on
        let groups:[NSView]=[group(L("Буфер обмена"),content:clipboard,width:78),group(L("Изображение"),content:imageTools,width:104),group(L("Магия"),content:makeMagicTools(),width:168),group(L("Инструменты"),content:grid,width:100),group(L("Кисти"),content:brushes,width:144),group(L("Фигуры"),content:shapeGroup,width:268),group(L("Цвета"),content:colorsContent,width:300),group(L("Слои"),content:layerToggle,width:48)]
        for (i,g) in groups.enumerated(){
            ribbon.addArrangedSubview(g);g.heightAnchor.constraint(equalToConstant:120).isActive=true
            if i<groups.count-1{let d=UI.divider();d.heightAnchor.constraint(equalToConstant:94).isActive=true;ribbon.addArrangedSubview(d)}
        }
        let preferredRibbonWidth=ribbon.fittingSize.width
        ribbon.translatesAutoresizingMaskIntoConstraints=false;host.documentView=ribbon
        NSLayoutConstraint.activate([ribbon.heightAnchor.constraint(equalToConstant:138),ribbon.widthAnchor.constraint(greaterThanOrEqualTo:host.contentView.widthAnchor),ribbon.leadingAnchor.constraint(equalTo:host.contentView.leadingAnchor),ribbon.topAnchor.constraint(equalTo:host.contentView.topAnchor)])
        // Keep File next to Layers, while allowing the middle ribbon to shrink on narrow windows.
        let historyGroup=group(L("История"),content:history,width:48),fileGroup=group(L("Файл"),content:files,width:104)
        for g in [historyGroup,fileGroup]{g.heightAnchor.constraint(equalToConstant:120).isActive=true}
        let leftDivider=UI.divider(),rightDivider=UI.divider()
        for divider in [leftDivider,rightDivider]{divider.heightAnchor.constraint(equalToConstant:94).isActive=true}
        host.heightAnchor.constraint(equalToConstant:138).isActive=true
        host.widthAnchor.constraint(greaterThanOrEqualToConstant:1).isActive=true
        host.widthAnchor.constraint(lessThanOrEqualToConstant:preferredRibbonWidth).isActive=true
        let preferredWidth=host.widthAnchor.constraint(equalToConstant:preferredRibbonWidth);preferredWidth.priority = .init(249);preferredWidth.isActive=true
        host.setContentHuggingPriority(.init(1),for:.horizontal);host.setContentCompressionResistancePriority(.init(1),for:.horizontal)
        let row=UI.row([historyGroup,leftDivider,host,rightDivider,fileGroup,UI.spacer()],spacing:4);row.alignment = .top
        let container=NSView();row.translatesAutoresizingMaskIntoConstraints=false;container.addSubview(row)
        NSLayoutConstraint.activate([row.leadingAnchor.constraint(equalTo:container.leadingAnchor,constant:12),row.trailingAnchor.constraint(equalTo:container.trailingAnchor,constant:-12),row.topAnchor.constraint(equalTo:container.topAnchor),row.bottomAnchor.constraint(equalTo:container.bottomAnchor)])
        return container
    }
    private func buildProperties()->NSView{
        let host=SurfaceView()
        sizeSlider.target=self;sizeSlider.action=#selector(sizeChanged(_:));sizeSlider.widthAnchor.constraint(equalToConstant:120).isActive=true
        opacitySlider.target=self;opacitySlider.action=#selector(opacityChanged(_:));opacitySlider.widthAnchor.constraint(equalToConstant:100).isActive=true
        let tolerance=NSPopUpButton();tolerance.addItems(withTitles:[L("Точность заливки: 0"),L("Допуск: 12"),L("Допуск: 24"),L("Допуск: 48"),L("Допуск: 80")]);tolerance.selectItem(at:[0,12,24,48,80].firstIndex(of:fillTolerance) ?? 2);tolerance.font = .systemFont(ofSize:11);tolerance.isBordered=false;tolerance.target=self;tolerance.action=#selector(toleranceChanged(_:))
        normalProperties=UI.row([UI.label(L("Размер")),sizeSlider,sizeLabel,UI.divider(),UI.label(L("Непрозрачность")),opacitySlider,opacityLabel,UI.divider(),tolerance],spacing:8)
        let family=NSPopUpButton();family.addItems(withTitles:NSFontManager.shared.availableFontFamilies.sorted());family.selectItem(withTitle:fontFamily);family.widthAnchor.constraint(equalToConstant:170).isActive=true;family.font = .systemFont(ofSize:11);family.target=self;family.action=#selector(fontChanged(_:))
        let size=NSComboBox();size.addItems(withObjectValues:["10","12","14","18","24","32","48","64","72","96","144"]);size.stringValue="\(Int(fontSize))";size.widthAnchor.constraint(equalToConstant:64).isActive=true;size.target=self;size.action=#selector(fontSizeChanged(_:))
        let bold=ActionButton("B",tip:L("Полужирный"),width:28){[weak self] in self?.textBold.toggle();self?.updateTextStyleButtons()};bold.font = .boldSystemFont(ofSize:13);bold.identifier=NSUserInterfaceItemIdentifier("bold")
        let italic=ActionButton("I",tip:L("Курсив"),width:28){[weak self] in self?.textItalic.toggle();self?.updateTextStyleButtons()};italic.font=NSFontManager.shared.convert(.systemFont(ofSize:13),toHaveTrait:.italicFontMask);italic.identifier=NSUserInterfaceItemIdentifier("italic")
        let underline=ActionButton("U",tip:L("Подчёркнутый"),width:28){[weak self] in self?.textUnderline.toggle();self?.updateTextStyleButtons()};underline.identifier=NSUserInterfaceItemIdentifier("underline")
        let align=NSPopUpButton();align.addItems(withTitles:[L("По левому краю"),L("По центру"),L("По правому краю")]);align.font = .systemFont(ofSize:11);align.target=self;align.action=#selector(alignmentChanged(_:))
        let background=NSPopUpButton();background.addItems(withTitles:[L("Прозрачный фон"),L("Цветной фон")]);background.font = .systemFont(ofSize:11);background.target=self;background.action=#selector(textBackgroundChanged(_:))
        align.selectItem(at:[NSTextAlignment.left,.center,.right].firstIndex(of:textAlignment) ?? 0);background.selectItem(at:textOpaque ? 1 : 0)
        textProperties=UI.row([family,size,bold,italic,underline,UI.divider(),align,background],spacing:6);textProperties.isHidden=true
        let hint=UI.label(L("Перетащите выделение · стрелки — сдвиг · Enter — применить · Esc — отменить"),size:11)
        selectionHint=hint;selectionProperties=UI.row([hint],spacing:8);selectionProperties.isHidden=true
        properties.orientation = .horizontal;properties.spacing=0;properties.alignment = .centerY
        for row in [normalProperties,textProperties,selectionProperties]{properties.addArrangedSubview(row)}
        properties.addArrangedSubview(UI.spacer());inset(properties,in:host,dx:18,dy:3);return host
    }
    private func buildSidebar(){
        let title=UI.label(L("Слои"),size:13,color:.labelColor,weight:.semibold)
        let add=ActionButton(symbol:"plus",tip:L("Новый слой (⇧⌘N)"),width:28,isMomentary:true){[weak self] in self?.addLayerAction(nil)}
        let header=UI.row([title,UI.spacer(),add],spacing:6)
        let opacityHeader=UI.row([UI.label(L("Непрозрачность")),UI.spacer()],spacing:4)
        layerOpacity.target=self;layerOpacity.action=#selector(layerOpacityChanged(_:));layerOpacity.isContinuous=false
        let layersScroll=NSScrollView();layersScroll.drawsBackground=false;layersScroll.hasVerticalScroller=true;layersScroll.autohidesScrollers=true
        layerStack.orientation = .vertical;layerStack.spacing=6;layerStack.alignment = .width;layerStack.edgeInsets=NSEdgeInsets(top:0,left:8,bottom:8,right:8)
        layerStack.translatesAutoresizingMaskIntoConstraints=false;layersScroll.documentView=layerStack
        NSLayoutConstraint.activate([layerStack.widthAnchor.constraint(equalTo:layersScroll.contentView.widthAnchor)])
        let footer=UI.row([
            ActionButton(symbol:"arrow.up",tip:L("Слой выше"),width:30,isMomentary:true){[weak self] in self?.moveLayer(by:1)},
            ActionButton(symbol:"arrow.down",tip:L("Слой ниже"),width:30,isMomentary:true){[weak self] in self?.moveLayer(by:-1)},
            ActionButton(symbol:"plus.square.on.square",tip:L("Дублировать слой"),width:30,isMomentary:true){[weak self] in self?.duplicateLayerAction(nil)},
            ActionButton(symbol:"square.stack.3d.down.right",tip:L("Объединить с нижним"),width:30,isMomentary:true){[weak self] in self?.mergeLayerAction(nil)},
            ActionButton(symbol:"trash",tip:L("Удалить слой"),width:30,isMomentary:true){[weak self] in self?.deleteLayerAction(nil)}],spacing:4)
        for v in [header,opacityHeader,layerOpacity,layersScroll,footer]{v.translatesAutoresizingMaskIntoConstraints=false;sidebar.addSubview(v)}
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo:sidebar.topAnchor,constant:12),header.leadingAnchor.constraint(equalTo:sidebar.leadingAnchor,constant:14),header.trailingAnchor.constraint(equalTo:sidebar.trailingAnchor,constant:-12),
            opacityHeader.topAnchor.constraint(equalTo:header.bottomAnchor,constant:10),opacityHeader.leadingAnchor.constraint(equalTo:sidebar.leadingAnchor,constant:14),opacityHeader.trailingAnchor.constraint(equalTo:sidebar.trailingAnchor,constant:-14),
            layerOpacity.topAnchor.constraint(equalTo:opacityHeader.bottomAnchor,constant:5),layerOpacity.leadingAnchor.constraint(equalTo:sidebar.leadingAnchor,constant:14),layerOpacity.trailingAnchor.constraint(equalTo:sidebar.trailingAnchor,constant:-14),
            layersScroll.topAnchor.constraint(equalTo:layerOpacity.bottomAnchor,constant:14),layersScroll.leadingAnchor.constraint(equalTo:sidebar.leadingAnchor),layersScroll.trailingAnchor.constraint(equalTo:sidebar.trailingAnchor),layersScroll.bottomAnchor.constraint(equalTo:footer.topAnchor,constant:-8),
            footer.bottomAnchor.constraint(equalTo:sidebar.bottomAnchor,constant:-9),footer.centerXAnchor.constraint(equalTo:sidebar.centerXAnchor)])
    }
    private func buildStatus()->NSView{
        let view=NSView();zoomSlider.target=self;zoomSlider.action=#selector(zoomChanged(_:));zoomSlider.widthAnchor.constraint(equalToConstant:130).isActive=true
        dimensionsLabel.widthAnchor.constraint(equalToConstant:125).isActive=true;coordinatesLabel.widthAnchor.constraint(equalToConstant:102).isActive=true;zoomPicker.widthAnchor.constraint(equalToConstant:76).isActive=true
        zoomPicker.font = .systemFont(ofSize:11);zoomPicker.controlSize = .small;zoomPicker.isEditable=true;zoomPicker.completes=false
        zoomPicker.addItems(withObjectValues:[10,25,50,75,100,125,150,200,300,400,500,600,700,800,900,1000,1600,3200].map{"\($0)%"})
        zoomPicker.numberOfVisibleItems=10;zoomPicker.delegate=self;zoomPicker.target=self;zoomPicker.action=#selector(zoomValueChanged(_:))
        zoomPicker.toolTip=L("Масштаб: 10–3200%");zoomPicker.setAccessibilityLabel(L("Масштаб (%)"))
        let minus=ActionButton(symbol:"minus",tip:L("Уменьшить (⌘−)"),width:25,isMomentary:true){[weak self] in self?.zoomOutAction(nil)}
        let plus=ActionButton(symbol:"plus",tip:L("Увеличить (⌘+)"),width:25,isMomentary:true){[weak self] in self?.zoomInAction(nil)}
        let fit=ActionButton(symbol:"arrow.up.left.and.down.right.and.arrow.up.right.and.down.left",tip:L("По размеру окна (⌘0)"),width:28,isMomentary:true){[weak self] in self?.fitAction(nil)}
        let stack=UI.row([statusLabel,UI.spacer(),coordinatesLabel,UI.divider(),dimensionsLabel,UI.divider(),fit,zoomPicker,minus,zoomSlider,plus],spacing:8)
        inset(stack,in:view,dx:14,dy:1);return view
    }
    func documentChanged(){
        canvas.invalidateImage();refreshAll();scheduleRecovery()
    }
    func refreshAll(){
        window?.title="\(paintDocument.fileURL?.lastPathComponent ?? L("Без имени")) — MacPaint"
        window?.isDocumentEdited=paintDocument.isDirty;window?.representedURL=paintDocument.fileURL
        undoButton?.isEnabled=paintDocument.canUndo;redoButton?.isEnabled=paintDocument.canRedo
        refreshLayers();refreshColors();updateToolButtons();refreshMagicButtons();updateStatus();canvas.layoutCanvas(in:scroll.contentSize)
    }
    func updateStatus(_ message:String?=nil){
        statusLabel.stringValue=message ?? magicToolHint ?? (tool == .shape ? shape.title : tool.title)
        let s=paintDocument.state
        if let r=canvas.selection { dimensionsLabel.stringValue="\(Int(r.width)) × \(Int(r.height)) px" }
        else{dimensionsLabel.stringValue="\(s.width) × \(s.height) px"}
        let formatter=NumberFormatter();formatter.maximumFractionDigits=2;formatter.minimumFractionDigits=0;formatter.usesGroupingSeparator=false
        zoomPicker.stringValue=(formatter.string(from:NSNumber(value:Double(canvas.zoom*100))) ?? "100")+"%"
        zoomSlider.doubleValue=log2(Double(canvas.zoom))
    }
    func updateCoordinates(_ p:CGPoint){coordinatesLabel.stringValue=paintDocument.state.rect.contains(p) ? "\(Int(p.x)), \(Int(p.y)) px" : ""}
    func setTool(_ t:MacPaintTool){
        guard !isBusy else{return}
        if (t == .smartBox || t == .smartBrush) && !MagicImageProcessor.supportsIterativeSelection {updateStatus(MagicError.requiresNewSystem.localizedDescription);return}
        if t == .select || t == .lasso {selectionTool=t}
        if t != tool{canvas.prepareForToolChange()};tool=t;canvas.needsDisplay=true;updateToolButtons();updateStatus();window?.makeFirstResponder(canvas)
    }
    func activateSelectionTool(){setTool(selectionTool)}
    private func updateToolButtons(){
        selectionToolButton?.image=UI.symbol(selectionTool.symbol)
        let selectionTip="\(selectionTool.title) (\(selectionTool.shortcut))"
        selectionToolButton?.toolTip=selectionTip;selectionToolButton?.setAccessibilityLabel(selectionTip)
        selectionToolButton?.state=[MacPaintTool.select,.lasso,.move].contains(tool) ? .on : .off
        selectionToolButton?.contentTintColor=selectionToolButton?.state == .on ? UI.blue : .labelColor
        selectionToolButton?.needsDisplay=true
        for (t,b) in toolButtons{b.state=t==tool ? .on : .off;b.contentTintColor=t==tool ? UI.blue : .labelColor;b.needsDisplay=true}
        for (s,b) in shapeButtons{b.state=tool == .shape && s==shape ? .on : .off;b.needsDisplay=true}
        textProperties.isHidden=tool != .text
        let showsSelection = tool.isSelection && tool != .magicWand && tool != .smartBrush
        selectionProperties.isHidden = !showsSelection
        selectionHint?.stringValue=magicToolHint ?? L("Перетащите выделение · стрелки — сдвиг · Enter — применить · Esc — отменить")
        normalProperties.isHidden=tool == .text || showsSelection
    }
    func refreshColors(){
        colorOne?.color=settings.color;colorOne?.needsDisplay=true;colorTwo?.color=settings.secondary;colorTwo?.needsDisplay=true
        for swatch in swatches{swatch.primary=Pixel(color:swatch.color)==Pixel(color:settings.color);swatch.secondary=Pixel(color:swatch.color)==Pixel(color:settings.secondary);swatch.needsDisplay=true}
        canvas.refreshTextSettings()
    }
    func refreshLayers(){
        for view in layerStack.arrangedSubviews{layerStack.removeArrangedSubview(view);view.removeFromSuperview()}
        for i in paintDocument.state.layers.indices.reversed(){
            let layer=paintDocument.state.layers[i],row=LayerRow();row.isSelected=i==paintDocument.state.activeIndex
            row.heightAnchor.constraint(equalToConstant:76).isActive=true
            let thumb=ThumbnailView();thumb.clipsToBounds=true;thumb.raster=layer.raster;thumb.widthAnchor.constraint(equalToConstant:64).isActive=true;thumb.heightAnchor.constraint(equalToConstant:44).isActive=true
            let name=UI.label(layer.name,size:11,color:layer.visible ? .labelColor : .tertiaryLabelColor,weight:i==paintDocument.state.activeIndex ? .semibold : .regular)
            name.maximumNumberOfLines=1;name.toolTip=layer.name
            name.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
            let info=UI.label("\(Int(layer.opacity*100))%",size:10)
            let visible=ActionButton(symbol:layer.visible ? "eye" : "eye.slash",tip:layer.visible ? L("Скрыть слой") : L("Показать слой"),width:24,isMomentary:true){[weak self] in
                guard let self else{return};self.canvas.finishEditing();self.paintDocument.perform("Видимость слоя"){$0.layers[i].visible.toggle()}
            }
            // Explicit edges keep intrinsic text width from widening a row or moving its eye button.
            let details=UI.column([name,info],spacing:5);details.alignment = .leading
            details.setClippingResistancePriority(.defaultLow,for:.horizontal)
            for view in [thumb,details,visible]{view.translatesAutoresizingMaskIntoConstraints=false;row.addSubview(view)}
            layerStack.addArrangedSubview(row)
            NSLayoutConstraint.activate([
                row.widthAnchor.constraint(equalTo:layerStack.widthAnchor,constant:-16),
                thumb.leadingAnchor.constraint(equalTo:row.leadingAnchor,constant:9),
                thumb.centerYAnchor.constraint(equalTo:row.centerYAnchor),
                details.leadingAnchor.constraint(equalTo:thumb.trailingAnchor,constant:7),
                details.trailingAnchor.constraint(equalTo:visible.leadingAnchor,constant:-7),
                details.centerYAnchor.constraint(equalTo:row.centerYAnchor),
                name.widthAnchor.constraint(equalTo:details.widthAnchor),
                visible.trailingAnchor.constraint(equalTo:row.trailingAnchor,constant:-9),
                visible.centerYAnchor.constraint(equalTo:row.centerYAnchor)
            ])
            row.select={ [weak self] in guard let self else{return};self.canvas.finishEditing();self.paintDocument.state.activeIndex=i;self.refreshLayers();self.window?.makeFirstResponder(self.canvas) }
            row.rename={ [weak self] in self?.renameLayer(at:i) }
        }
        layerOpacity.doubleValue=Double(paintDocument.state.layers[paintDocument.state.activeIndex].opacity)
    }
    func ensureEditableLayer()->Bool{
        if !paintDocument.state.layers[paintDocument.state.activeIndex].visible { updateStatus(L("Слой скрыт. Включите его видимость в панели слоёв."));NSSound.beep();return false };return !isBusy
    }
    func setBrushSize(_ size:CGFloat){settings.size=size;sizeSlider.doubleValue=Double(size);sizeLabel.stringValue="\(Int(size)) px"}
    func swapColors(){let primary=settings.color;settings.color=settings.secondary;settings.secondary=primary;refreshColors()}
    func chooseColor(secondary:Bool){
        colorTargetSecondary=secondary;let panel=NSColorPanel.shared
        let selected=secondary ? settings.secondary : settings.color
        panel.setTarget(nil);panel.setAction(nil)
        panel.color=selected
        panel.setTarget(self);panel.setAction(#selector(colorChanged(_:)));panel.isContinuous=true;panel.orderFront(nil)
    }
    @objc func colorChanged(_ panel:NSColorPanel){if colorTargetSecondary{settings.secondary=panel.color}else{settings.color=panel.color};refreshColors()}
    @objc func brushChanged(_ sender:NSPopUpButton){settings.brush=BrushStyle.allCases[sender.indexOfSelectedItem];setTool(.brush)}
    @objc func sizeChanged(_ sender:NSSlider){setBrushSize(CGFloat(sender.integerValue))}
    @objc func opacityChanged(_ sender:NSSlider){settings.opacity=sender.doubleValue;opacityLabel.stringValue="\(Int(sender.doubleValue*100))%"}
    private func refreshShapeStyleButtons(){
        outlineStyleButton?.update(applied:settings.outlineShape)
        fillStyleButton?.update(applied:settings.fillShape)
    }
    @objc func toleranceChanged(_ sender:NSPopUpButton){fillTolerance=[0,12,24,48,80][sender.indexOfSelectedItem]}
    @objc func fontChanged(_ sender:NSPopUpButton){fontFamily=sender.titleOfSelectedItem ?? "Helvetica";canvas.refreshTextSettings()}
    @objc func fontSizeChanged(_ sender:NSComboBox){fontSize=max(1,min(1000,CGFloat(Double(sender.stringValue) ?? 32)));canvas.refreshTextSettings()}
    @objc func alignmentChanged(_ sender:NSPopUpButton){textAlignment=[.left,.center,.right][sender.indexOfSelectedItem];canvas.refreshTextSettings()}
    @objc func textBackgroundChanged(_ sender:NSPopUpButton){textOpaque=sender.indexOfSelectedItem==1;canvas.refreshTextSettings()}
    func updateTextStyleButtons(){
        for case let b as ActionButton in textProperties.arrangedSubviews{switch b.identifier?.rawValue{case "bold":b.state=textBold ? .on : .off;case "italic":b.state=textItalic ? .on : .off;case "underline":b.state=textUnderline ? .on : .off;default:break};b.needsDisplay=true}
        canvas.refreshTextSettings()
    }
    @objc func layerOpacityChanged(_ sender:NSSlider){canvas.finishEditing();let value=sender.doubleValue;paintDocument.perform("Непрозрачность слоя"){$0.layers[$0.activeIndex].opacity=value}}
    @objc func zoomValueChanged(_ sender:NSComboBox){
        var value=sender.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.hasSuffix("%") {value.removeLast()}
        value=value.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        guard let percent=Double(value),percent.isFinite,percent>0 else {NSSound.beep();updateStatus();return}
        setZoom(CGFloat(percent/100))
    }
    func comboBoxSelectionDidChange(_ notification:Notification){
        guard let picker=notification.object as? NSComboBox,picker === zoomPicker,
              let value=picker.objectValueOfSelectedItem as? String else{return}
        picker.stringValue=value;zoomValueChanged(picker)
    }
    func controlTextDidEndEditing(_ notification:Notification){
        guard let picker=notification.object as? NSComboBox,picker === zoomPicker else{return}
        zoomValueChanged(picker)
    }
    @objc func zoomChanged(_ sender:NSSlider){setZoom(pow(2,sender.doubleValue))}
    func setZoom(_ zoom:CGFloat,anchor:CGPoint?=nil){
        canvas.commitText();let clip=scroll.contentView
        let center=anchor ?? CGPoint(x:(clip.bounds.midX-canvas.canvasOrigin.x)/canvas.zoom,y:(clip.bounds.midY-canvas.canvasOrigin.y)/canvas.zoom)
        let oldView=CGPoint(x:canvas.canvasOrigin.x+center.x*canvas.zoom-clip.bounds.minX,y:canvas.canvasOrigin.y+center.y*canvas.zoom-clip.bounds.minY)
        canvas.zoom=max(0.1,min(32,zoom));canvas.layoutCanvas(in:scroll.contentSize)
        clip.scroll(to:CGPoint(x:canvas.canvasOrigin.x+center.x*canvas.zoom-oldView.x,y:canvas.canvasOrigin.y+center.y*canvas.zoom-oldView.y));scroll.reflectScrolledClipView(clip);updateStatus()
    }
    func scheduleRecovery(){
        recoveryWork?.cancel()
        guard paintDocument.isDirty else{try? FileManager.default.removeItem(at:Self.recoveryURL);return}
        let state=paintDocument.state
        let work=DispatchWorkItem{[weak self] in
            guard let data=try? ProjectCodec.encode(state) else{return}
            DispatchQueue.main.async{guard let self,self.paintDocument.isDirty,self.paintDocument.state.revision==state.revision else{return};try? data.write(to:Self.recoveryURL,options:.atomic)}
        }
        recoveryWork=work;DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+1.5,execute:work)
    }
    func error(_ error:Error){let alert=UI.alert(error:error);alert.beginSheetModal(for:window!)}
    func windowShouldClose(_ sender:NSWindow)->Bool{canvas.finishEditing();discardConfirmedForClose=confirmDiscard();return discardConfirmedForClose}
    func windowWillClose(_ notification:Notification){recoveryWork?.cancel();try? FileManager.default.removeItem(at:Self.recoveryURL);NSApp.terminate(nil)}
    func windowDidResignKey(_ notification:Notification){canvas.clearToolPreview()}
    func windowDidResize(_ notification:Notification){canvas.layoutCanvas(in:scroll.contentSize)}
    func validateMenuItem(_ item:NSMenuItem)->Bool{
        guard !isBusy else{return false}
        switch item.action {
        case #selector(objectSelectAction(_:)):item.state=tool == .objectSelect ? .on : .off;return true
        case #selector(magicWandAction(_:)):item.state=tool == .magicWand ? .on : .off;return true
        case #selector(smartBoxAction(_:)):item.state=tool == .smartBox ? .on : .off;return MagicImageProcessor.supportsIterativeSelection
        case #selector(smartBrushAction(_:)):item.state=tool == .smartBrush ? .on : .off;return MagicImageProcessor.supportsIterativeSelection
        case #selector(smartRemoveAction(_:)):item.state=tool == .smartRemove ? .on : .off;return true
        case #selector(generateImageAction(_:)):return Self.imagePlaygroundAvailable && paintDocument.canAddLayer()
        case #selector(objectToLayerAction(_:)):return paintDocument.canAddLayer()
        case #selector(undoAction(_:)):item.title=paintDocument.canUndo ? L("Отменить: %@",L(paintDocument.undoName)) : L("Отменить");return paintDocument.canUndo
        case #selector(redoAction(_:)):item.title=paintDocument.canRedo ? L("Повторить: %@",L(paintDocument.redoName)) : L("Повторить");return paintDocument.canRedo
        case #selector(cropAction(_:)):return canvas.selection != nil
        case #selector(mergeLayerAction(_:)):return paintDocument.state.activeIndex>0
        case #selector(toggleGrid(_:)):item.state=canvas.showGrid ? .on : .off;return true
        case #selector(toggleRulers(_:)):item.state=canvas.showRulers ? .on : .off;return true
        case #selector(toggleLayers(_:)):item.state=sidebar.isHidden ? .off : .on;return true
        default:return !isBusy
        }
    }
}
