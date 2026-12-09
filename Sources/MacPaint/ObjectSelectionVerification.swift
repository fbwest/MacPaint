import AppKit
import MacPaintCore

/// Opt-in native model checks. The fixture has a central subject and a second object below it.
enum ObjectSelectionVerification {
    struct Failure: Error, CustomStringConvertible { let description: String }

    @MainActor static func run(editor:EditorController,folder:URL) async throws {
        guard let index=CommandLine.arguments.firstIndex(of:"--object-image"),CommandLine.arguments.count>index+1 else {
            throw Failure(description:"Pass --object-image with the cat/cushion fixture")
        }
        guard MagicImageProcessor.supportsIterativeSelection else {throw Failure(description:"Requires macOS 27 and its SDK")}
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let source=try Raster(contentsOf:URL(fileURLWithPath:CommandLine.arguments[index+1]))
        let w=CGFloat(source.width),h=CGFloat(source.height)
        let subject=CGPoint(x:w*0.48,y:h*0.4),addition=CGPoint(x:w*0.5,y:h*0.83)
        var report=[String](),failures=[String]()
        func record(_ line:String) throws {
            report.append(line);print(line)
            try (report.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("object-checks.txt"),atomically:true,encoding:.utf8)
        }
        func expect(_ value:Bool,_ message:String) {if !value {failures.append(message)}}
        func coverage(_ mask:SelectionMask,_ point:CGPoint)->UInt8 {mask.values[Int(point.y)*mask.width+Int(point.x)]}
        func area(_ mask:SelectionMask)->Int {mask.values.reduce(0){$0+($1>=128 ? 1:0)}}
        func iou(_ a:SelectionMask,_ b:SelectionMask)->Double {
            var intersection=0,union=0
            for (x,y) in zip(a.values,b.values) {if x>=128 || y>=128 {union+=1};if x>=128 && y>=128 {intersection+=1}}
            return union==0 ? 1:Double(intersection)/Double(union)
        }
        func retain(_ a:SelectionMask,_ b:SelectionMask)->Double {
            var kept=0,total=0
            for (x,y) in zip(a.values,b.values) where x>=128 {total+=1;if y>=128 {kept+=1}}
            return total==0 ? 1:Double(kept)/Double(total)
        }
        func select(_ seed:MagicSeed,_ modifiers:NSEvent.ModifierFlags=[]) async throws -> SelectionMask {
            editor.magicSelect(seed:seed,modifiers:modifiers)
            for _ in 0..<4800 {
                if !editor.isBusy {break}
                try await Task.sleep(nanoseconds:25_000_000)
            }
            guard !editor.isBusy,editor.window?.attachedSheet == nil else {
                throw Failure(description:"Selection failed: \(editor.statusLabel.stringValue)")
            }
            if let mask=editor.canvas.selectionMask {return mask}
            if modifiers.contains(.option) {return SelectionMask(width:source.width,height:source.height,values:[UInt8](repeating:0,count:source.width*source.height))}
            throw Failure(description:"Selection unexpectedly empty")
        }
        func save(_ mask:SelectionMask,_ name:String) throws {
            try source.cropped(to:CGRect(x:0,y:0,width:source.width,height:source.height),selectionMask:mask).encoded(type:"png").write(to:folder.appendingPathComponent(name+".png"))
            try record("INFO \(name): area=\(area(mask)), subject=\(coverage(mask,subject)), second=\(coverage(mask,addition))")
        }
        let seeds:[(String,MacPaintTool,MagicSeed)]=[
            ("point",.objectSelect,.point(subject)),
            ("box",.smartBox,.box(CGRect(x:w*0.14,y:h*0.11,width:w*0.7,height:h*0.56))),
            ("brush",.smartBrush,.scribble([CGPoint(x:w*0.28,y:h*0.3),CGPoint(x:w*0.48,y:h*0.5)],32))
        ]
        for (name,tool,seed) in seeds {
            var state=MacPaintState(width:source.width,height:source.height,transparent:true);state.layers[0].raster=source
            editor.replaceDocument(state);editor.setTool(tool)
            let revision=editor.paintDocument.state.revision,before=failures.count
            do {
                let initial=try await select(seed);try save(initial,name+"-initial")
                expect(coverage(initial,subject)>=128 && coverage(initial,addition)<128,"\(name): initial subject/background")
                editor.setTool(.objectSelect)
                let added=try await select(.point(addition),.shift);try save(added,name+"-add")
                expect(coverage(added,subject)>=128 && coverage(added,addition)>=128,"\(name): add lost the subject or missed the second object")
                expect(retain(initial,added)>=0.98,"\(name): add lost previously selected pixels")
                let removed=try await select(.point(addition),.option);try save(removed,name+"-remove")
                try record("INFO \(name): remove/base IoU=\(iou(initial,removed))")
                expect(coverage(removed,subject)>=128 && coverage(removed,addition)<128,"\(name): exclude lost the subject or kept the second object")
                expect(iou(initial,removed)>=0.95,"\(name): excluding an added object damaged the original selection")
                let readded=try await select(.point(addition),.shift);try save(readded,name+"-readd")
                expect(iou(added,readded)>=0.98,"\(name): reversing exclude did not restore the added selection")
                let repeated=try await select(.point(addition),.shift)
                expect(repeated.values==readded.values,"\(name): duplicate add changed the mask")
                let removedAgain=try await select(.point(addition),.option)
                let repeatedRemoval=try await select(.point(addition),.option)
                expect(repeatedRemoval.values==removedAgain.values,"\(name): duplicate exclude eroded the mask")
                expect(iou(initial,removedAgain)>=0.95,"\(name): repeated include/exclude damaged the original selection")
                for _ in 0..<16 {
                    _=try await select(.point(addition),.shift)
                    let reverted=try await select(.point(CGPoint(x:w*0.52,y:h*0.85)),.option)
                    expect(reverted.values==initial.values,"\(name): a nearby exclusion did not restore the exact original soft mask")
                }
                let trimmed=try await select(.point(subject),.option)
                try save(trimmed,name+"-trim-original")
                expect(coverage(trimmed,subject)<128 && area(trimmed)<=area(initial),"\(name): trimming the original subject failed")
                expect(trimmed.values.allSatisfy{$0==0},"\(name): excluding the whole original object left a faint fringe")
                let trimRepeated=try await select(.point(subject),.option)
                expect(trimRepeated.values==trimmed.values,"\(name): duplicate trim changed the mask")
                let restored=try await select(.point(subject),.shift)
                expect(restored.values==initial.values,"\(name): undoing a trim did not restore original soft edges")
                expect(editor.paintDocument.state.revision==revision && !editor.paintDocument.canUndo,"\(name): selecting changed pixels/history")
                editor.objectToLayerAction(nil)
                expect(editor.paintDocument.state.layers.count==2,"\(name): object-to-layer failed")
                editor.undoAction(nil)
                expect(editor.paintDocument.state.layers.count==1 && editor.paintDocument.state.layers[0].raster.bytes==source.bytes,"\(name): undo did not restore source")
                editor.canvas.applySelectionMask(initial);editor.setTool(.objectSelect)
                _=try await select(.point(addition),.shift)
                let externalReverted=try await select(.point(addition),.option)
                expect(externalReverted.values==initial.values,"\(name): refinement of an externally supplied soft mask was destructive")
                editor.paintDocument.perform("Fixture edit") {$0.layers[0].raster.setPixel(x:0,y:0,.white)}
                _=try await select(.point(addition),.shift)
                let afterEdit=try await select(.point(addition),.option)
                expect(afterEdit.values==initial.values,"\(name): document revision change reused stale refinement state")
                editor.undoAction(nil)
                expect(editor.paintDocument.state.layers[0].raster.bytes==source.bytes,"\(name): refinement after a document edit damaged pixels")
                try record("\(failures.count==before ? "PASS":"FAIL") \(name): include/exclude reversal, duplicate edits, preserved source, layer/undo")
            } catch {failures.append("\(name): \(error)");try record("FAIL \(name): \(error)")}
        }
        for failure in failures {try record("FAIL \(failure)")}
        editor.paintDocument.markSaved();editor.recoveryWork?.cancel()
        try record("\(seeds.count) native scenarios, \(failures.count) failures")
        if !failures.isEmpty {throw Failure(description:"\(failures.count) object selection checks failed")}
    }
}
