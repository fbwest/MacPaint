import AppKit
import QuartzCore
import MacPaintCore

/// Measures live window/run-loop cadence, not cacheDisplay bitmap throughput.
/// Display-link callbacks are a responsiveness signal, not GPU presentation timestamps.
final class ScrollVerification:NSObject {
    private let editor:EditorController
    private let folder:URL
    private var link:CADisplayLink?
    private var phase=0,frame=0,last=0.0,uploads=0
    private var intervals=[Double](),work=[Double]()
    private var report=[String](),csv=["floating,zoom,frame,callback_interval_ms,callback_work_ms"]
    private let zooms:[CGFloat]=[0.75,1,4,0.75,1,4]

    private init(editor:EditorController,folder:URL) {self.editor=editor;self.folder=folder}
    static func run(editor:EditorController,folder:URL,imageURL:URL?)throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let raster:Raster
        if let imageURL {raster=try Raster(contentsOf:imageURL)}
        else {raster=DemoArtwork.make().composite().resized(width:2400,height:1350)}
        let probe=ScrollVerification(editor:editor,folder:folder)
        editor.window?.setContentSize(NSSize(width:1340,height:860))
        editor.window?.makeKeyAndOrderFront(nil);editor.window?.contentView?.layoutSubtreeIfNeeded()
        editor.replaceDocument(MacPaintState(width:raster.width,height:raster.height))
        editor.canvas.paste(raster);editor.canvas.selection=CGRect(x:0,y:0,width:raster.width,height:raster.height)
        editor.setZoom(probe.zooms[0])
        probe.report.append("Image: \(raster.width) x \(raster.height); backing scale: \(editor.window?.backingScaleFactor ?? 1); display maximum: \(editor.window?.screen?.maximumFramesPerSecond ?? 0) Hz")
        probe.report.append("CADisplayLink callback intervals measure live-window responsiveness; they are not compositor presentation timestamps.")
        let link=editor.canvas.displayLink(target:probe,selector:#selector(tick(_:)))
        probe.link=link;link.add(to:.main,forMode:.common)
        // A missing graphical display must fail instead of leaving verification running.
        DispatchQueue.main.asyncAfter(deadline:.now()+60) { [weak probe] in
            guard let probe,probe.link != nil else{return}
            probe.fail("Live scroll verification timed out")
        }
    }

    @objc private func tick(_ link:CADisplayLink) {
        let now=CACurrentMediaTime(),canvas=editor.canvas,clip=editor.scroll.contentView
        let interval=(now-last)*1000;last=now
        let t=CGFloat(frame%120)/120
        clip.scroll(to:CGPoint(x:round(max(0,canvas.bounds.width-clip.bounds.width)*t),
                               y:round(max(0,canvas.bounds.height-clip.bounds.height)*t)))
        editor.scroll.reflectScrolledClipView(clip);editor.window?.displayIfNeeded()
        let elapsed=(CACurrentMediaTime()-now)*1000
        if frame==10 {uploads=canvas.presentation.imageUpdates}
        if frame>10 {
            intervals.append(interval);work.append(elapsed)
            csv.append("\(phase<3),\(zooms[phase]),\(frame),\(interval),\(elapsed)")
        }
        frame+=1
        guard frame==130 else{return}
        guard canvas.presentation.imageUpdates==uploads else {fail("Scrolling resubmitted source image pixels");return}
        intervals.sort();work.sort()
        let row="PASS floating=\(phase<3) zoom=\(zooms[phase]): callback p50=\(percentile(intervals,0.5)) ms, p95=\(percentile(intervals,0.95)) ms, work p95=\(percentile(work,0.95)) ms; source image updates=0"
        report.append(row);print(row)
        phase+=1
        if phase==zooms.count {finish();return}
        if phase==3 {canvas.finishEditing()}
        editor.setZoom(zooms[phase]);frame=0;intervals=[];work=[]
    }
    private func percentile(_ values:[Double],_ fraction:Double)->String {
        String(format:"%.3f",values[min(values.count-1,Int(Double(values.count)*fraction))])
    }
    private func finish() {
        link?.invalidate();link=nil
        do {
            try (report.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("scroll-checks.txt"),atomically:true,encoding:.utf8)
            try (csv.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("scroll-frames.csv"),atomically:true,encoding:.utf8)
            editor.paintDocument.markSaved();editor.recoveryWork?.cancel();NSApp.terminate(nil)
        } catch {fail("\(error)")}
    }
    private func fail(_ message:String) {
        link?.invalidate();link=nil;fputs("Scroll verification failed: \(message)\n",stderr);exit(1)
    }
}
