import AppKit
import MacPaintCore

final class AppDelegate:NSObject,NSApplicationDelegate {
    var editor:EditorController!
    var pendingURL:URL?
    private var languageObserver:NSObjectProtocol?
    private var needsInitialWindowActivation=true
    func applicationDidBecomeActive(_ notification:Notification){
        guard needsInitialWindowActivation,let window=editor?.window else{return}
        needsInitialWindowActivation=false;window.makeKeyAndOrderFront(nil)
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        // Load the bundled icon directly so Dock also updates after replacing an existing build.
        if let url=Bundle.main.url(forResource:"AppIcon",withExtension:"icns"),let icon=NSImage(contentsOf:url) {
            icon.isTemplate=false
            NSApp.applicationIconImage=icon
        }
        NSApp.appearance=NSAppearance(named:.aqua)
        editor=EditorController();buildMenus();editor.showWindow(nil);editor.fitAction(nil)
        languageObserver=NotificationCenter.default.addObserver(forName:Localization.didChange,object:Localization.shared,queue:.main){[weak self] _ in
            self?.editor.refreshLanguage();self?.buildMenus()
        }
        NSApp.activate(ignoringOtherApps:true)
        if NSApp.isActive {applicationDidBecomeActive(notification)}
        if let url=pendingURL{editor.openDocument(url)}
        else if CommandLine.arguments.contains("--demo") { editor.replaceDocument(DemoArtwork.make()) }
        else if FileManager.default.fileExists(atPath:EditorController.recoveryURL.path){
            let a=UI.alert();a.messageText=L("Восстановить несохранённый рисунок?");a.informativeText=L("После прошлого запуска осталась резервная копия проекта.");a.addButton(withTitle:L("Восстановить"));a.addButton(withTitle:L("Пропустить"))
            if a.runModal() == .alertFirstButtonReturn,let data=try? Data(contentsOf:EditorController.recoveryURL),let state=try? ProjectCodec.decode(data){editor.replaceDocument(state);editor.paintDocument.markRecovered();editor.refreshAll()}
            else{try? FileManager.default.removeItem(at:EditorController.recoveryURL)}
        }
        if let index=CommandLine.arguments.firstIndex(of:"--object-checks"),CommandLine.arguments.count>index+1 {
            Task { @MainActor in
                do {try await ObjectSelectionVerification.run(editor:self.editor,folder:URL(fileURLWithPath:CommandLine.arguments[index+1],isDirectory:true));NSApp.terminate(nil)}
                catch {fputs("Object selection verification failed: \(error)\n",stderr);exit(1)}
            }
        } else if let index=CommandLine.arguments.firstIndex(of:"--magic-checks"),CommandLine.arguments.count>index+1 {
            Task { @MainActor in
                do {try await MagicVerification.run(editor:self.editor,folder:URL(fileURLWithPath:CommandLine.arguments[index+1],isDirectory:true));NSApp.terminate(nil)}
                catch {fputs("Magic verification failed: \(error)\n",stderr);exit(1)}
            }
        } else if let index=CommandLine.arguments.firstIndex(of:"--localization-checks"),CommandLine.arguments.count>index+1 {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.7) { [weak self] in
                guard let self else{return}
                do {try LocalizationVerification.run(editor:self.editor,folder:URL(fileURLWithPath:CommandLine.arguments[index+1],isDirectory:true));NSApp.terminate(nil)}
                catch {fputs("Localization verification failed: \(error)\n",stderr);exit(1)}
            }
        } else if let index=CommandLine.arguments.firstIndex(of:"--visual-checks"),CommandLine.arguments.count>index+1 {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.7) { [weak self] in
                guard let self else{return}
                do { try VisualVerification.run(editor:self.editor,folder:URL(fileURLWithPath:CommandLine.arguments[index+1],isDirectory:true));NSApp.terminate(nil) }
                catch { fputs("Visual verification failed: \(error)\n",stderr);exit(1) }
            }
        } else if let index=CommandLine.arguments.firstIndex(of:"--scroll-checks"),CommandLine.arguments.count>index+1 {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.7) { [weak self] in
                guard let self else{return}
                let imageIndex=CommandLine.arguments.firstIndex(of:"--scroll-image")
                let image=imageIndex.flatMap { CommandLine.arguments.count>$0+1 ? URL(fileURLWithPath:CommandLine.arguments[$0+1]) : nil }
                do {try ScrollVerification.run(editor:self.editor,folder:URL(fileURLWithPath:CommandLine.arguments[index+1],isDirectory:true),imageURL:image)}
                catch {fputs("Scroll verification failed: \(error)\n",stderr);exit(1)}
            }
        } else if CommandLine.arguments.contains("--smoke") { runSmoke() }
    }
    private func buildMenus(){
        let main=NSMenu()
        let app=NSMenu(title:"MacPaint")
        app.addItem(withTitle:L("О MacPaint"),action:#selector(about(_:)),keyEquivalent:"").target=self
        app.addItem(.separator());app.addItem(withTitle:L("Скрыть MacPaint"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        let others=NSMenuItem(title:L("Скрыть остальные"),action:#selector(NSApplication.hideOtherApplications(_:)),keyEquivalent:"h");others.keyEquivalentModifierMask=[.command,.option];app.addItem(others)
        app.addItem(withTitle:L("Показать все"),action:#selector(NSApplication.unhideAllApplications(_:)),keyEquivalent:"")
        app.addItem(.separator());app.addItem(withTitle:L("Завершить MacPaint"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let appRoot=NSMenuItem();appRoot.submenu=app;main.addItem(appRoot)
        for menu in [editor.fileMenu(),editor.editMenu(),editor.imageMenu(),editor.magicMenu(),editor.layersMenu(),editor.viewMenu()]{let item=NSMenuItem();item.title=menu.title;item.submenu=menu;main.addItem(item)}
        let help=NSMenu(title:L("Справка"));help.addItem(editor.item(L("Инструменты и сочетания клавиш"),#selector(EditorController.helpAction(_:)),"?"));let helpItem=NSMenuItem();helpItem.title=L("Справка");helpItem.submenu=help;main.addItem(helpItem);NSApp.helpMenu=help
        NSApp.mainMenu=main
    }
    @objc func about(_ sender:Any?){NSApp.orderFrontStandardAboutPanel(options:[.applicationName:"MacPaint",.applicationIcon:NSApp.applicationIconImage!,.applicationVersion:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.3",.version:"Apple Silicon · macOS 14+",.credits:NSAttributedString(string:L("Независимый нативный редактор изображений.\nЗнакомые инструменты Paint на вашем Mac.\nНе является продуктом Microsoft."))])}
    func application(_ sender:NSApplication,openFiles filenames:[String]){if let first=filenames.first{let url=URL(fileURLWithPath:first);if editor != nil{editor.openDocument(url)}else{pendingURL=url}};sender.reply(toOpenOrPrint:.success)}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{guard let editor else{return .terminateNow};editor.canvas.finishEditing();if editor.discardConfirmedForClose || editor.confirmDiscard(){editor.recoveryWork?.cancel();try? FileManager.default.removeItem(at:EditorController.recoveryURL);return .terminateNow};return .terminateCancel}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    private func runSmoke(){
        DispatchQueue.main.asyncAfter(deadline:.now()+0.7){[weak self] in
            guard let self else{return}
            let folder=URL(fileURLWithPath:CommandLine.arguments.last ?? "/tmp/macpaint-smoke",isDirectory:true)
            let clipboard=NSPasteboard.general
            let backup=clipboard.pasteboardItems?.map{item in item.types.compactMap{type in item.data(forType:type).map{(type,$0)}}} ?? []
            func restoreClipboard(){
                clipboard.clearContents()
                let items=backup.map{values -> NSPasteboardItem in let item=NSPasteboardItem();for (type,data) in values{item.setData(data,forType:type)};return item}
                if !items.isEmpty{clipboard.writeObjects(items)}
            }
            do{
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                self.editor.replaceDocument(DemoArtwork.make());self.editor.fitAction(nil)
                self.editor.window?.contentView?.layoutSubtreeIfNeeded();self.editor.canvas.displayIfNeeded()
                guard let view=self.editor.window?.contentView,let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{throw RasterError.encodingFailed}
                view.cacheDisplay(in:view.bounds,to:bitmap)
                try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("MacPaint-window.png"))
                try ProjectCodec.encode(self.editor.paintDocument.state).write(to:folder.appendingPathComponent("Alpine.macpaint"))
                try self.editor.paintDocument.state.composite().encoded(type:"png").write(to:folder.appendingPathComponent("Alpine.png"))
                // Exercise UI-connected commands, not just core functions.
                self.editor.setTool(.pencil);self.editor.setBrushSize(12);self.editor.addLayerAction(nil)
                precondition(self.editor.paintDocument.state.layers.count==5)
                self.editor.undoAction(nil);precondition(self.editor.paintDocument.state.layers.count==4)
                self.editor.redoAction(nil);precondition(self.editor.paintDocument.state.layers.count==5)
                self.editor.canvas.selectAll();self.editor.copyAction(nil);self.editor.pasteAction(nil);self.editor.canvas.finishEditing()
                // Finder offers both a file URL and an icon bitmap; paste the file's actual pixels.
                let source=try Raster(contentsOf:folder.appendingPathComponent("Alpine.png"))
                let copiedFile=NSPasteboardItem()
                copiedFile.setString(folder.appendingPathComponent("Alpine.png").absoluteString,forType:.fileURL)
                copiedFile.setData(try Raster(width:32,height:32,fill:.white).encoded(type:"tiff"),forType:.tiff)
                clipboard.clearContents();clipboard.writeObjects([copiedFile])
                self.editor.pasteAction(nil)
                precondition(self.editor.canvas.floating?.width==source.width && self.editor.canvas.floating?.height==source.height)
                precondition(self.editor.canvas.floating?.bytes==source.bytes)
                self.editor.canvas.finishEditing()
                self.editor.toggleGrid(nil);self.editor.setZoom(4);self.editor.fitAction(nil)
                self.editor.paintDocument.markSaved();self.editor.recoveryWork?.cancel()
                try "PASS: window rendered; 4-layer project/PNG exported; UI layer undo/redo; clipboard round-trip; Finder file paste preserves pixels instead of icon; zoom/grid.\n".write(to:folder.appendingPathComponent("smoke.txt"),atomically:true,encoding:.utf8)
                restoreClipboard()
                NSApp.terminate(nil)
            }catch{restoreClipboard();fputs("Smoke failed: \(error)\n",stderr);exit(1)}
        }
    }
}

if AppRunMode.isVerification {
    let suite="com.fbwest.MacPaint.verification.\(ProcessInfo.processInfo.processIdentifier)"
    let defaults=UserDefaults(suiteName:suite)!
    defaults.removePersistentDomain(forName:suite)
    Localization.shared=Localization(defaults:defaults)
}
let application=NSApplication.shared
application.setActivationPolicy(.regular)
let delegate=AppDelegate();application.delegate=delegate
application.run()
