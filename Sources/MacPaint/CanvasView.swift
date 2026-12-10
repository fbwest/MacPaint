import AppKit
import QuartzCore
import MacPaintCore

final class CanvasView: NSView {
    weak var editor: EditorController?
    var zoom: CGFloat = 0.75
    var showGrid = false
    var showRulers = false
    var canvasOrigin = CGPoint(x: 48, y: 48)
    var cachedImage: CGImage?
    let presentation = CanvasPresentation()
    private let overlay = CanvasOverlayView()
    private var clipObserver: NSObjectProtocol?
    private weak var observedClip: NSClipView?
    var selection: CGRect? { didSet { if selection == nil { selectionMask = nil } } }
    var selectionPath: CGPath?
    var selectionMask: SelectionMask? { didSet { editor?.magicSelectionKey=nil; maskOutline = selectionMask?.outline(); needsDisplay = true } }
    private var maskOutline: CGPath?
    private var magicStroke: [CGPoint] = []
    private var magicStrokeSize: CGFloat = 1
    private var liftedSoftSelection: (raster:Raster, origin:CGPoint, mask:SelectionMask)?
    var floating: Raster? { didSet { cachedFloatingImage = nil } }
    private(set) var cachedFloatingImage: CGImage?
    private var start = CGPoint.zero
    private var last = CGPoint.zero
    private var current = CGPoint.zero
    private var baseRaster: Raster?
    private var dragging = false
    private var moving = false
    private var panning = false
    private var panStart = CGPoint.zero
    private var scrollStart = CGPoint.zero
    private var selectionStart = CGRect.zero
    private var pathStart: CGPath?
    private var lasso = CGMutablePath()
    private var spaceDown = false
    private var rightStroke = false
    private var textEditor: NSTextView?
    private var tracking: NSTrackingArea?
    private var hoverLocationInWindow: CGPoint?
    private var hoverModifiers: NSEvent.ModifierFlags = []
    private var polygonPoints: [CGPoint] = []
    private var curveEnds: (CGPoint, CGPoint)?
    private var curveControl: CGPoint?
    private var resizeHandle: Int?
    private var resizeOriginal: Raster?
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true;layerContentsRedrawPolicy = .onSetNeedsDisplay
        overlay.canvas=self;overlay.wantsLayer=true;overlay.layerContentsRedrawPolicy = .onSetNeedsDisplay
        addSubview(overlay)
    }
    required init?(coder:NSCoder) { fatalError() }
    deinit { if let clipObserver { NotificationCenter.default.removeObserver(clipObserver) } }
    override var wantsUpdateLayer:Bool { true }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        let clip=enclosingScrollView?.contentView
        guard clip !== observedClip else { return }
        if let clipObserver { NotificationCenter.default.removeObserver(clipObserver) }
        observedClip=clip
        clip?.postsBoundsChangedNotifications=true
        clipObserver=clip.map { NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:$0,queue:nil) { [weak self] _ in self?.updateViewport() } }
    }
    override func updateLayer() {
        guard let editor,let layer else { return }
        if cachedImage == nil { cachedImage=editor.paintDocument.state.composite().image() }
        if cachedFloatingImage == nil { cachedFloatingImage=floating?.image() }
        presentation.update(in:layer,rect:imageRect,viewport:visibleRect,zoom:zoom,scale:window?.backingScaleFactor ?? 1,
                            dark:effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua,
                            composite:cachedImage,selectionImage:cachedFloatingImage,selection:selection)
        updateViewport()
    }
    private func updateViewport() {
        let visible=visibleRect
        guard !visible.isEmpty else { return }
        presentation.updateViewport(rect:imageRect,viewport:visible,scale:window?.backingScaleFactor ?? 1)
        if overlay.frame != visible { overlay.frame=visible;overlay.setBoundsOrigin(visible.origin) }
        overlay.isHidden=selection == nil && polygonPoints.isEmpty && magicStroke.isEmpty && !showGrid && !showRulers && hoverLocationInWindow == nil
        if !overlay.isHidden { overlay.needsDisplay=true }
    }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var imageRect: CGRect {
        guard let s = editor?.paintDocument.state else { return .zero }
        return CGRect(x: canvasOrigin.x, y: canvasOrigin.y, width: CGFloat(s.width)*zoom, height: CGFloat(s.height)*zoom)
    }
    func invalidateImage() { cachedImage = nil; needsDisplay = true }
    func layoutCanvas(in viewport: CGSize, preserveCenter: Bool = false) {
        guard let state = editor?.paintDocument.state else { return }
        let w = CGFloat(state.width)*zoom, h = CGFloat(state.height)*zoom
        let extent = CGSize(width: max(viewport.width, w+96), height: max(viewport.height, h+96))
        let origin = CGPoint(x: max(48,(extent.width-w)/2), y: max(48,(extent.height-h)/2))
        guard frame.size != extent || canvasOrigin != origin else { return }
        if frame.size != extent { setFrameSize(extent) }
        canvasOrigin = origin
        needsDisplay = true
    }
    func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: (p.x-canvasOrigin.x)/zoom, y: (p.y-canvasOrigin.y)/zoom)
    }
    func constrained(_ p: CGPoint, event: NSEvent, line: Bool = false) -> CGPoint {
        guard event.modifierFlags.contains(.shift) else { return p }
        let dx = p.x-start.x, dy = p.y-start.y
        if line {
            let a = (atan2(dy,dx)/(.pi/4)).rounded() * (.pi/4), d = hypot(dx,dy)
            return CGPoint(x:start.x+cos(a)*d,y:start.y+sin(a)*d)
        }
        let size = max(abs(dx),abs(dy))
        return CGPoint(x:start.x + (dx < 0 ? -size : size),y:start.y + (dy < 0 ? -size : size))
    }
    private func dragRect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:max(1,abs(b.x-a.x)),height:max(1,abs(b.y-a.y)))
    }
    // Software fallback for AppKit bitmap capture. On screen, updateLayer()
    // supplies image layers and only the viewport overlay uses draw(_:).
    override func draw(_ dirtyRect: NSRect) {
        guard let editor else { return }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua
        (dark ? NSColor(calibratedWhite:0.13,alpha:1) : NSColor(srgbRed:0.895,green:0.906,blue:0.922,alpha:1)).setFill()
        dirtyRect.fill()
        let r = imageRect
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.4 : 0.16)
        shadow.shadowBlurRadius = 9; shadow.shadowOffset = CGSize(width:0,height:-2); shadow.set()
        NSColor.white.setFill(); NSBezierPath(rect:r).fill()
        NSGraphicsContext.restoreGraphicsState()
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState(); c.clip(to:r)
        checker(in:r, dirtyRect:dirtyRect, context:c)
        if cachedImage == nil { cachedImage = editor.paintDocument.state.composite().image() }
        // Smooth normal-size Retina presentation; expose source pixels when zooming in.
        if let img = cachedImage {
            c.interpolationQuality=zoom > 1 ? .none : .high
            c.saveGState();c.translateBy(x:r.minX,y:r.maxY);c.scaleBy(x:1,y:-1)
            c.draw(img,in:CGRect(origin:.zero,size:r.size));c.restoreGState()
        }
        if let floating, let selection {
            // Panning and moving a selection do not change its pixels. Keep the
            // immutable image (and its copied pixel data) until the raster changes.
            if cachedFloatingImage == nil { cachedFloatingImage = floating.image() }
            if let image = cachedFloatingImage {
                let destination=CGRect(x:canvasOrigin.x+selection.minX*zoom,y:canvasOrigin.y+selection.minY*zoom,width:selection.width*zoom,height:selection.height*zoom)
                c.saveGState();c.translateBy(x:destination.minX,y:destination.maxY);c.scaleBy(x:1,y:-1)
                c.draw(image,in:CGRect(origin:.zero,size:destination.size));c.restoreGState()
            }
        }
        c.restoreGState()
        c.setStrokeColor(NSColor.black.withAlphaComponent(0.16).cgColor);c.setLineWidth(1);c.stroke(r.insetBy(dx:-0.5,dy:-0.5))
        drawOverlays(dirtyRect,context:c)
    }
    func drawOverlays(_ dirtyRect:NSRect,context c:CGContext) {
        guard let editor else { return }
        let r=imageRect
        c.saveGState();c.clip(to:r)
        if showGrid && zoom >= 4 {
            c.setStrokeColor(NSColor.gray.withAlphaComponent(0.28).cgColor); c.setLineWidth(0.5)
            let visible = dirtyRect.intersection(r)
            let x0 = max(0,Int((visible.minX-r.minX)/zoom)), x1 = min(editor.paintDocument.state.width,Int((visible.maxX-r.minX)/zoom)+1)
            let y0 = max(0,Int((visible.minY-r.minY)/zoom)), y1 = min(editor.paintDocument.state.height,Int((visible.maxY-r.minY)/zoom)+1)
            if x1 >= x0 { for x in x0...x1 { let v=r.minX+CGFloat(x)*zoom; c.move(to:CGPoint(x:v,y:visible.minY));c.addLine(to:CGPoint(x:v,y:visible.maxY)) } }
            if y1 >= y0 { for y in y0...y1 { let v=r.minY+CGFloat(y)*zoom; c.move(to:CGPoint(x:visible.minX,y:v));c.addLine(to:CGPoint(x:visible.maxX,y:v)) } }
            c.strokePath()
        }
        c.restoreGState()
        if let selection {
            c.saveGState(); c.translateBy(x:canvasOrigin.x,y:canvasOrigin.y); c.scaleBy(x:zoom,y:zoom)
            let p = maskOutline ?? selectionPath ?? CGPath(rect:selection,transform:nil)
            c.setLineWidth(1/zoom); c.setStrokeColor(NSColor.white.cgColor); c.addPath(p); c.strokePath()
            c.setLineDash(phase:0,lengths:[4/zoom,4/zoom]);c.setStrokeColor(NSColor.controlAccentColor.cgColor);c.addPath(p);c.strokePath()
            c.setLineDash(phase:0,lengths:[])
            if selectionPath == nil && selectionMask == nil {
                for p in [selection.origin,CGPoint(x:selection.midX,y:selection.minY),CGPoint(x:selection.maxX,y:selection.minY),
                          CGPoint(x:selection.minX,y:selection.midY),CGPoint(x:selection.maxX,y:selection.midY),
                          CGPoint(x:selection.minX,y:selection.maxY),CGPoint(x:selection.midX,y:selection.maxY),CGPoint(x:selection.maxX,y:selection.maxY)] {
                    let handle=CGRect(x:p.x-3/zoom,y:p.y-3/zoom,width:6/zoom,height:6/zoom)
                    c.setFillColor(NSColor.white.cgColor);c.fill(handle);c.setStrokeColor(NSColor.controlAccentColor.cgColor);c.stroke(handle)
                }
            }
            c.restoreGState()
        }
        if !magicStroke.isEmpty {
            c.saveGState(); c.clip(to: r)
            c.translateBy(x:canvasOrigin.x,y:canvasOrigin.y); c.scaleBy(x:zoom,y:zoom)
            if editor.tool == .smartRemove {
                if let selection {c.clip(to:selection)}
                if let selectionPath {c.addPath(selectionPath);c.clip()}
                selectionMask?.clip(in:c)
            }
            let color=editor.tool == .smartRemove ? NSColor.systemPink : UI.blue
            c.setStrokeColor(color.withAlphaComponent(0.65).cgColor)
            c.setFillColor(color.withAlphaComponent(0.65).cgColor)
            c.setLineWidth([.smartBrush,.smartRemove].contains(editor.tool) ? magicStrokeSize : 1/zoom)
            c.setLineCap(.round); c.setLineJoin(.round)
            if editor.tool == .smartBox { c.stroke(dragRect(magicStroke[0],current)) }
            else {
                let first=magicStroke[0],size=magicStrokeSize
                c.setAlpha(0.65);c.beginTransparencyLayer(auxiliaryInfo:nil)
                c.setAlpha(1);c.setStrokeColor(color.cgColor);c.setFillColor(color.cgColor)
                c.fillEllipse(in:CGRect(x:first.x-size/2,y:first.y-size/2,width:size,height:size))
                c.move(to:first); for point in magicStroke.dropFirst() { c.addLine(to:point) }; c.strokePath()
                c.endTransparencyLayer()
            }
            c.restoreGState()
        }
        if !polygonPoints.isEmpty {
            c.saveGState();c.translateBy(x:canvasOrigin.x,y:canvasOrigin.y);c.scaleBy(x:zoom,y:zoom)
            c.setStrokeColor(editor.settings.color.cgColor);c.setLineWidth(editor.settings.size)
            c.move(to:polygonPoints[0]);for p in polygonPoints.dropFirst(){ c.addLine(to:p) };c.addLine(to:current);c.strokePath();c.restoreGState()
        }
        drawToolPreview(in:c)
        if showRulers { drawRulers() }
    }
    private func drawToolPreview(in c:CGContext) {
        guard let editor,let location=hoverLocationInWindow,window?.isKeyWindow == true,
              !spaceDown,!panning,!hoverModifiers.contains(.option),textEditor == nil,
              [.brush,.pencil,.eraser,.smartRemove].contains(editor.tool),
              editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].visible,
              !editor.isBusy else{return}
        let viewPoint=convert(location,from:nil)
        guard visibleRect.contains(viewPoint),imageRect.contains(viewPoint) else{return}
        if showRulers && (viewPoint.x<visibleRect.minX+28 || viewPoint.y<visibleRect.minY+22){return}
        let p=CGPoint(x:(viewPoint.x-canvasOrigin.x)/zoom,y:(viewPoint.y-canvasOrigin.y)/zoom)
        let settings=strokeSettings()
        c.saveGState();defer{c.restoreGState()}
        c.clip(to:imageRect)
        c.translateBy(x:canvasOrigin.x,y:canvasOrigin.y);c.scaleBy(x:zoom,y:zoom)
        if editor.tool == .smartRemove {
            let size=max(1,settings.size),rect=CGRect(x:p.x-size/2,y:p.y-size/2,width:size,height:size)
            c.setStrokeColor(NSColor.white.cgColor);c.setLineWidth(3/zoom);c.strokeEllipse(in:rect)
            c.setStrokeColor(NSColor.systemPink.cgColor);c.setLineWidth(1/zoom);c.strokeEllipse(in:rect)
        } else if editor.tool == .eraser {
            // Match the rounded pixel coordinates of the square eraser stamp.
            let size=max(1,settings.size)
            let rect=CGRect(x:round(p.x-size/2),y:round(p.y-size/2),width:ceil(size),height:ceil(size))
            c.setStrokeColor(NSColor.white.cgColor);c.setLineWidth(3/zoom);c.stroke(rect)
            c.setStrokeColor(NSColor.black.cgColor);c.setLineWidth(1/zoom);c.stroke(rect)
        } else if !dragging {
            // The stroke itself is already visible while dragging; avoid doubling its opacity.
            let stamp=settings.stampPreview(at:p)
            if let selection {c.clip(to:selection)}
            if let selectionPath {c.addPath(selectionPath);c.clip()}
            selectionMask?.clip(in: c)
            c.setAlpha(editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].opacity)
            c.interpolationQuality=zoom>=1 ? .none : .high
            c.translateBy(x:stamp.rect.minX,y:stamp.rect.maxY);c.scaleBy(x:1,y:-1)
            c.draw(stamp.raster.image(),in:CGRect(origin:.zero,size:stamp.rect.size))
        }
    }
    private func updateToolPreview(with event:NSEvent) {
        hoverLocationInWindow=event.locationInWindow;hoverModifiers=event.modifierFlags;needsDisplay=true
    }
    func clearToolPreview() {
        hoverLocationInWindow=nil;spaceDown=false;needsDisplay=true
    }
    private func checker(in r: CGRect, dirtyRect: CGRect, context c: CGContext) {
        // AppKit also draws outside visibleRect to prepare responsive scrolling.
        let dirty = dirtyRect.intersection(r)
        guard !dirty.isEmpty else { return }
        c.setFillColor(NSColor.white.cgColor);c.fill(dirty)
        c.setFillColor(NSColor(calibratedWhite:0.87,alpha:1).cgColor)
        let tile: CGFloat = 10
        let x0 = max(0,Int((dirty.minX-r.minX)/tile)), x1 = Int((dirty.maxX-r.minX)/tile)
        let y0 = max(0,Int((dirty.minY-r.minY)/tile)), y1 = Int((dirty.maxY-r.minY)/tile)
        for y in y0...y1 { for x in x0...x1 where (x+y)%2==0 { c.fill(CGRect(x:r.minX+CGFloat(x)*tile,y:r.minY+CGFloat(y)*tile,width:tile,height:tile)) } }
    }
    private func drawRulers() {
        let top = CGRect(x:visibleRect.minX,y:visibleRect.minY,width:visibleRect.width,height:22)
        let left = CGRect(x:visibleRect.minX,y:visibleRect.minY,width:28,height:visibleRect.height)
        NSColor.windowBackgroundColor.setFill();top.fill();left.fill()
        let step = zoom >= 2 ? 10 : zoom >= 0.5 ? 100 : 500
        let attrs: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:9),.foregroundColor:NSColor.secondaryLabelColor]
        guard let state=editor?.paintDocument.state else{return}
        for x in stride(from:0,through:state.width,by:step) { let px=canvasOrigin.x+CGFloat(x)*zoom; if px>=top.minX+28 && px<top.maxX { "\(x)".draw(at:CGPoint(x:px+3,y:top.minY+4),withAttributes:attrs) } }
        for y in stride(from:0,through:state.height,by:step) { let py=canvasOrigin.y+CGFloat(y)*zoom; if py>left.minY+22 && py<left.maxY { "\(y)".draw(at:CGPoint(x:left.minX+2,y:py),withAttributes:attrs) } }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas();if let tracking{removeTrackingArea(tracking)}
        tracking=NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect,.cursorUpdate],owner:self,userInfo:nil)
        addTrackingArea(tracking!)
    }
    override func cursorUpdate(with event: NSEvent) {
        if let text=textEditor as? MovableTextView,text.isOnDragBorder(text.convert(event.locationInWindow,from:nil)) {NSCursor.openHand.set()}
        else if spaceDown { NSCursor.openHand.set() }
        else if editor?.tool == .text { NSCursor.iBeam.set() }
        else if editor?.tool == .move { NSCursor.openHand.set() }
        else { NSCursor.crosshair.set() }
    }
    override func mouseEntered(with event:NSEvent) {updateToolPreview(with:event);cursorUpdate(with:event)}
    override func mouseExited(with event:NSEvent) {hoverLocationInWindow=nil;needsDisplay=true}
    override func flagsChanged(with event:NSEvent) {hoverModifiers=event.modifierFlags;needsDisplay=true;super.flagsChanged(with:event)}
    override func mouseMoved(with event:NSEvent) {
        updateToolPreview(with:event)
        cursorUpdate(with:event)
        let p=point(event);current=p;editor?.updateCoordinates(p)
        if !polygonPoints.isEmpty { needsDisplay=true }
    }
    override func rightMouseDown(with event:NSEvent) { rightStroke=true;mouseDown(with:event) }
    override func rightMouseDragged(with event:NSEvent) { mouseDragged(with:event) }
    override func rightMouseUp(with event:NSEvent) { mouseUp(with:event);rightStroke=false;needsDisplay=true }
    override func mouseDown(with event:NSEvent) {
        updateToolPreview(with:event)
        guard let editor else{return}
        if textEditor != nil { commitText() }
        window?.makeFirstResponder(self)
        let p=point(event);start=p;last=p;current=p
        if spaceDown || event.buttonNumber==2 {
            panning=true;panStart=event.locationInWindow;scrollStart=enclosingScrollView?.contentView.bounds.origin ?? .zero;NSCursor.closedHand.set();return
        }
        guard !editor.isBusy else { return }
        if [.objectSelect,.magicWand,.smartBox,.smartBrush,.smartRemove].contains(editor.tool) {
            guard editor.paintDocument.state.rect.contains(p) else { return }
            if editor.tool == .smartRemove {
                guard editor.ensureEditableLayer() else { return }
                commitFloating()
            }
            if editor.tool == .objectSelect || editor.tool == .magicWand {
                editor.magicSelect(seed:.point(p),modifiers:event.modifierFlags)
            } else { magicStroke=[p];magicStrokeSize=max(editor.tool == .smartRemove ? 1 : 4,editor.settings.size); dragging=true; needsDisplay=true }
            return
        }
        if editor.tool == .shape && editor.shape == .polygon {
            if event.clickCount>=2 && polygonPoints.count>=2 { finishPolygon();return }
            polygonPoints.append(p);needsDisplay=true;return
        }
        if let ends=curveEnds, editor.tool == .shape && editor.shape == .curve {
            editor.paintDocument.begin("Кривая");baseRaster=editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster
            start=ends.0;last=ends.1;curveControl=p;dragging=true;previewCurve(control:p);return
        }
        if [.select,.move].contains(editor.tool),let selection,selectionPath == nil,selectionMask == nil {
            let handles=[selection.origin,CGPoint(x:selection.midX,y:selection.minY),CGPoint(x:selection.maxX,y:selection.minY),CGPoint(x:selection.minX,y:selection.midY),CGPoint(x:selection.maxX,y:selection.midY),CGPoint(x:selection.minX,y:selection.maxY),CGPoint(x:selection.midX,y:selection.maxY),CGPoint(x:selection.maxX,y:selection.maxY)]
            if let handle=handles.firstIndex(where:{hypot($0.x-p.x,$0.y-p.y)<7/zoom}) {
                liftSelection();selectionStart=selection;resizeOriginal=floating;resizeHandle=handle;dragging=true;return
            }
        }
        if [.select,.lasso,.move].contains(editor.tool), let selection, selection.contains(p), selectionPath?.contains(p) != false,selectionMask?.contains(p) != false {
            liftSelection();selectionStart=selection;pathStart=selectionPath;moving=true;dragging=true;return
        }
        commitFloating()
        if [.select,.lasso,.move].contains(editor.tool) { selection=nil;selectionPath=nil }
        guard editor.paintDocument.state.rect.contains(p) else{return}
        if event.modifierFlags.contains(.option) || editor.tool == .eyedropper {
            let color=editor.paintDocument.state.composite().pixel(x:Int(p.x),y:Int(p.y)).color
            if rightStroke { editor.settings.secondary=color } else { editor.settings.color=color };editor.refreshColors();return
        }
        switch editor.tool {
        case .fill:
            guard editor.ensureEditableLayer() else{return}
            let color=Pixel(color:rightStroke ? editor.settings.secondary : editor.settings.color)
            editor.paintDocument.perform("Заливка") { s in s.layers[s.activeIndex].raster.floodFill(x:Int(p.x),y:Int(p.y),color:color,tolerance:editor.fillTolerance,clip:selection,mask:selectionPath,selectionMask:selectionMask) }
        case .magnifier: editor.setZoom(zoom * (rightStroke || event.modifierFlags.contains(.option) ? 0.5 : 2), anchor:p)
        case .text: addText(at:p)
        case .select:
            dragging=true;needsDisplay=true
        case .lasso:
            dragging=true;lasso=CGMutablePath();lasso.move(to:p);selection=CGRect(origin:p,size:CGSize(width:1,height:1));needsDisplay=true
        case .move:
            selection=editor.paintDocument.state.rect;liftSelection();selectionStart=selection!;moving=true;dragging=true
        default:
            guard editor.ensureEditableLayer() else{return}
            dragging=true;editor.paintDocument.begin(editor.tool.titleKey)
            baseRaster=editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster
            if editor.tool != .shape { paint(to:p,event:event) }
        }
    }
    override func mouseDragged(with event:NSEvent) {
        updateToolPreview(with:event)
        guard let editor else{return}
        if panning {
            let d=CGPoint(x:event.locationInWindow.x-panStart.x,y:event.locationInWindow.y-panStart.y)
            enclosingScrollView?.contentView.scroll(to:CGPoint(x:scrollStart.x-d.x,y:scrollStart.y+d.y));enclosingScrollView?.reflectScrolledClipView(enclosingScrollView!.contentView);return
        }
        guard dragging else{return}
        let p=point(event);current=p;editor.updateCoordinates(p)
        if !magicStroke.isEmpty {
            if [.smartBrush,.smartRemove].contains(editor.tool),let last=magicStroke.last,hypot(last.x-p.x,last.y-p.y)>=1 { magicStroke.append(p) }
            needsDisplay=true;autoscroll(with:event);return
        }
        if let handle=resizeHandle,let source=resizeOriginal {
            var x0=selectionStart.minX,y0=selectionStart.minY,x1=selectionStart.maxX,y1=selectionStart.maxY
            if [0,3,5].contains(handle){x0=round(p.x)};if [2,4,7].contains(handle){x1=round(p.x)}
            if [0,1,2].contains(handle){y0=round(p.y)};if [5,6,7].contains(handle){y1=round(p.y)}
            var r=CGRect(x:min(x0,x1),y:min(y0,y1),width:max(1,abs(x1-x0)),height:max(1,abs(y1-y0)))
            if event.modifierFlags.contains(.shift){r.size.height=max(1,round(r.width*CGFloat(source.height)/CGFloat(source.width)))}
            guard Raster.validSize(Int(r.width),Int(r.height)) else{return}
            floating=source.resized(width:Int(r.width),height:Int(r.height),smooth:zoom<4);selection=r;needsDisplay=true;return
        }
        if moving {
            let dx=round(p.x-start.x),dy=round(p.y-start.y)
            selection=selectionStart.offsetBy(dx:dx,dy:dy)
            if let pathStart { var t=CGAffineTransform(translationX:dx,y:dy);selectionPath=pathStart.copy(using:&t) }
            needsDisplay=true;return
        }
        switch editor.tool {
        case .select:
            selection=p == start ? nil : dragRect(start,constrained(p,event:event)).intersection(editor.paintDocument.state.rect).integral
            needsDisplay=true
        case .lasso:
            lasso.addLine(to:p);selectionPath=lasso.copy();selection=lasso.boundingBox.intersection(editor.paintDocument.state.rect).integral;needsDisplay=true
        case .shape:
            if curveControl != nil { previewCurve(control:p) }
            else {
                let end=constrained(p,event:event,line:[.line,.curve,.arc].contains(editor.shape));current=end
                if let baseRaster { editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster=baseRaster }
                editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster.shape(editor.shape,rect:dragRect(start,end),from:start,to:end,settings:strokeSettings(),clip:selection,mask:selectionPath,selectionMask:selectionMask)
                invalidateImage()
            }
        default: paint(to:constrained(p,event:event,line:true),event:event)
        }
        autoscroll(with:event)
    }
    override func mouseUp(with event:NSEvent) {
        updateToolPreview(with:event)
        guard let editor else{return}
        if panning { panning=false;NSCursor.openHand.set();return }
        guard dragging else{return};dragging=false
        if let first=magicStroke.first {
            var points=magicStroke
            let end=point(event);if points.last != end {points.append(end)}
            magicStroke=[];needsDisplay=true
            if editor.tool == .smartRemove {editor.smartRemove(points:points,size:magicStrokeSize)}
            else if editor.tool == .smartBox { editor.magicSelect(seed:.box(dragRect(first,end).intersection(editor.paintDocument.state.rect)),modifiers:event.modifierFlags) }
            else { editor.magicSelect(seed:.scribble(points,magicStrokeSize),modifiers:event.modifierFlags) }
            return
        }
        if resizeHandle != nil { resizeHandle=nil;resizeOriginal=nil;editor.updateStatus();return }
        if moving { moving=false;editor.updateStatus();return }
        if editor.tool == .lasso { lasso.closeSubpath();selectionPath=lasso.copy();needsDisplay=true }
        if [.select,.lasso].contains(editor.tool) { if selection?.isEmpty != false{selection=nil;selectionPath=nil};editor.updateStatus();return }
        if editor.tool == .shape && editor.shape == .curve && curveControl == nil {
            curveEnds=(start,current);editor.paintDocument.commit();editor.updateStatus(L("Перетащите изгиб кривой; Enter — закончить"));return
        }
        curveEnds=nil;curveControl=nil;baseRaster=nil;editor.paintDocument.commit();editor.updateStatus()
    }
    private func strokeSettings() -> DrawingSettings {
        guard let editor else{return DrawingSettings()};var s=editor.settings
        if rightStroke { s.color=editor.settings.secondary }
        if editor.tool == .pencil { s.brush = .pixel;s.size=max(1,min(4,s.size)) }
        if editor.tool == .eraser { s.brush = .pixel;s.opacity=1 }
        return s
    }
    private func paint(to p:CGPoint,event:NSEvent) {
        guard let editor else{return}
        let pressure:CGFloat=event.subtype == .tabletPoint ? max(0.1,CGFloat(event.pressure)) : 1
        editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster.stroke(from:last,to:p,settings:strokeSettings(),erasing:editor.tool == .eraser,clip:selection,mask:selectionPath,selectionMask:selectionMask,pressure:pressure)
        last=p;invalidateImage()
    }
    private func previewCurve(control:CGPoint) {
        guard let editor,let ends=curveEnds,let baseRaster else{return}
        let path=CGMutablePath();path.move(to:ends.0);path.addQuadCurve(to:ends.1,control:control)
        editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster=baseRaster
        editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster.shape(.curve,rect:.zero,from:ends.0,to:ends.1,settings:strokeSettings(),clip:selection,mask:selectionPath,selectionMask:selectionMask,customPath:path)
        invalidateImage()
    }
    func finishPolygon() {
        guard let editor,polygonPoints.count>=2 else{polygonPoints=[];return}
        let path=CGMutablePath();path.move(to:polygonPoints[0]);for p in polygonPoints.dropFirst(){path.addLine(to:p)};path.closeSubpath()
        editor.paintDocument.perform("Многоугольник") { s in s.layers[s.activeIndex].raster.shape(.polygon,rect:.zero,from:.zero,to:.zero,settings:editor.settings,clip:selection,mask:selectionPath,selectionMask:selectionMask,customPath:path) }
        polygonPoints=[];needsDisplay=true
    }
    func liftSelection() {
        guard floating == nil,let editor,let selection,editor.ensureEditableLayer() else{return}
        editor.paintDocument.begin("Переместить выделение")
        floating=editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster.cropped(to:selection,mask:selectionPath,selectionMask:selectionMask)
        if let mask=selectionMask,!editor.transparentSelection,let floating { liftedSoftSelection=(floating,selection.origin,mask) }
        if editor.transparentSelection, var image=floating {
            let background=Pixel(color:editor.settings.secondary)
            for y in 0..<image.height { for x in 0..<image.width { if image.pixel(x:x,y:y)==background{image.setPixel(x:x,y:y,.clear)} } };floating=image
        }
        editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster.clear(rect:selection,mask:selectionPath,selectionMask:selectionMask)
        if selectionMask != nil { selectionMask=nil;selectionPath=nil }
        invalidateImage()
    }
    func commitFloating() {
        commitText();curveEnds=nil;curveControl=nil
        guard let floating,let selection,let editor else{return}
        if let lifted=liftedSoftSelection,lifted.origin == selection.origin,
           lifted.raster.width == floating.width,lifted.raster.height == floating.height,lifted.raster.bytes == floating.bytes {
            self.floating=nil;liftedSoftSelection=nil;editor.paintDocument.cancel()
            selectionMask=lifted.mask;invalidateImage();return
        }
        var blend:CGBlendMode = .normal
        var restoredMask:SelectionMask?
        if let lifted=liftedSoftSelection,lifted.origin == selection.origin,
           lifted.raster.width == floating.width,lifted.raster.height == floating.height,
           stride(from:3,to:floating.bytes.count,by:4).allSatisfy({lifted.raster.bytes[$0] == floating.bytes[$0]}) {
            // An in-place color edit recombines complementary coverage without a transparent seam.
            blend = .plusLighter;restoredMask=lifted.mask
        }
        editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster.draw(floating,at:selection.origin,blend:blend)
        self.floating=nil;liftedSoftSelection=nil;editor.paintDocument.commit();invalidateImage()
        if let restoredMask {selectionMask=restoredMask}
    }
    func finishEditing() {
        if !polygonPoints.isEmpty { finishPolygon() }
        commitFloating();selection=nil;selectionPath=nil;needsDisplay=true
    }
    func prepareForToolChange() {
        if !polygonPoints.isEmpty { finishPolygon() }
        if !magicStroke.isEmpty {magicStroke=[];dragging=false}
        commitFloating();needsDisplay=true
    }
    func cancelSelection() {
        if floating != nil { editor?.paintDocument.cancel() }
        floating=nil;liftedSoftSelection=nil;selection=nil;selectionPath=nil;polygonPoints=[];magicStroke=[];dragging=false;curveEnds=nil;curveControl=nil;resizeHandle=nil;resizeOriginal=nil
        textEditor?.removeFromSuperview();textEditor=nil;invalidateImage()
    }
    func selectAll() { commitFloating();selectionMask=nil;selection=editor?.paintDocument.state.rect;selectionPath=nil;needsDisplay=true }
    func applySelectionMask(_ mask:SelectionMask) {
        commitFloating();selectionPath=nil
        selection=mask.bounds.isNull ? nil : mask.bounds
        selectionMask=mask.bounds.isNull ? nil : mask
        needsDisplay=true;editor?.updateStatus()
    }
    func currentSelectionMask() -> SelectionMask? {
        if let selectionMask { return selectionMask }
        guard let selection,let state=editor?.paintDocument.state else { return nil }
        var coverage=Raster(width:state.width,height:state.height)
        coverage.withContext { context in
            if let selectionPath {context.addPath(selectionPath);context.clip()}
            context.setFillColor(NSColor.white.cgColor);context.fill(selection)
        }
        return try? SelectionMask(grayscaleImage:coverage.image(),width:state.width,height:state.height)
    }
    func selectedImage() -> Raster? {
        guard let editor else{return nil}
        if let floating{return floating}
        let layer=editor.paintDocument.state.layers[editor.paintDocument.state.activeIndex].raster
        return selection.map{layer.cropped(to:$0,mask:selectionPath,selectionMask:selectionMask)} ?? layer
    }
    func copySelection() {
        commitText();guard let image=selectedImage() else{return}
        NSPasteboard.general.clearContents();NSPasteboard.general.writeObjects([image.nsImage()])
    }
    func cutSelection() {
        copySelection();deleteSelection()
    }
    func deleteSelection() {
        guard let editor else{return}
        if floating != nil {
            floating=nil;liftedSoftSelection=nil;editor.paintDocument.commit();selection=nil;selectionPath=nil;invalidateImage();return
        }
        guard !editor.isBusy,editor.ensureEditableLayer() else{return}
        let r=selection ?? editor.paintDocument.state.rect,mask=selectionPath,alphaMask=selectionMask
        editor.paintDocument.perform("Удалить выделение") { s in s.layers[s.activeIndex].raster.clear(rect:r,mask:mask,selectionMask:alphaMask) }
        selection=nil;selectionPath=nil
    }
    func paste(_ raster:Raster) {
        guard let editor,editor.ensureEditableLayer() else{return}
        finishEditing();editor.setTool(.select);editor.paintDocument.begin("Вставить")
        floating=raster
        let visible=visibleRect
        let x=max(0,round((visible.midX-canvasOrigin.x)/zoom-CGFloat(raster.width)/2))
        let y=max(0,round((visible.midY-canvasOrigin.y)/zoom-CGFloat(raster.height)/2))
        selection=CGRect(x:x,y:y,width:CGFloat(raster.width),height:CGFloat(raster.height));needsDisplay=true
    }
    func transformSelection(_ transform:(Raster)->Raster) -> Bool {
        guard selection != nil else{return false}
        liftSelection();guard let image=floating,let r=selection else{return false}
        let changed=transform(image);floating=changed
        selection=CGRect(x:r.minX,y:r.minY,width:CGFloat(changed.width),height:CGFloat(changed.height));selectionPath=nil;needsDisplay=true;return true
    }
    func addText(at p:CGPoint) {
        guard let editor,editor.ensureEditableLayer() else{return}
        let w=min(440,max(80,CGFloat(editor.paintDocument.state.width)-p.x)),h=min(180,max(40,CGFloat(editor.paintDocument.state.height)-p.y))
        let view=MovableTextView(frame:CGRect(x:canvasOrigin.x+p.x*zoom,y:canvasOrigin.y+p.y*zoom,width:w*zoom,height:h*zoom))
        view.isRichText=false;view.drawsBackground=editor.textOpaque;view.backgroundColor=editor.settings.secondary
        view.textColor=editor.settings.color;view.font=editor.currentFont.scaled(by:zoom)
        view.textContainerInset=CGSize(width:4,height:4);view.isVerticallyResizable=true;view.isHorizontallyResizable=false
        view.minSize=view.frame.size;view.maxSize=CGSize(width:view.frame.width,height:CGFloat.greatestFiniteMagnitude)
        view.textContainer?.containerSize=CGSize(width:w*zoom-8,height:CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView=true;view.textContainer?.heightTracksTextView=false;view.textContainer?.lineFragmentPadding=0
        view.wantsLayer=true;view.layer?.borderWidth=2;view.layer?.borderColor=NSColor.controlAccentColor.cgColor
        view.alignment=editor.textAlignment;view.toolTip=L("Введите текст. ⌘Enter — применить, Esc — отменить.")
        addSubview(view);textEditor=view;window?.makeFirstResponder(view)
        if let layout=view.layoutManager,let container=view.textContainer {
            // Center the empty first line on the click, including font metrics and insets.
            layout.ensureLayout(for:container)
            let caretOffset=view.textContainerOrigin.y+layout.extraLineFragmentRect.midY
            view.setFrameOrigin(CGPoint(x:view.frame.minX,y:view.frame.minY-caretOffset))
        }
        editor.updateStatus(L("Текст: ⌘Enter — применить, Esc — отменить"))
    }
    func addRecognizedText(_ text:String,at point:CGPoint) {
        editor?.setTool(.text);addText(at:point);textEditor?.string=text
    }
    func commitText() {
        guard let textEditor,let editor else{return}
        let text=textEditor.string,frame=textEditor.frame
        let r=CGRect(x:(frame.minX-canvasOrigin.x)/zoom+4/zoom,y:(frame.minY-canvasOrigin.y)/zoom+4/zoom,width:frame.width/zoom-8/zoom,height:frame.height/zoom-8/zoom)
        textEditor.removeFromSuperview();self.textEditor=nil
        if !text.isEmpty {
            editor.paintDocument.perform("Текст") { s in s.layers[s.activeIndex].raster.text(text,rect:r,font:editor.currentFont,color:editor.settings.color.withAlphaComponent(editor.settings.opacity),alignment:editor.textAlignment,underline:editor.textUnderline,background:editor.textOpaque ? editor.settings.secondary : nil,clip:selection,mask:selectionPath,selectionMask:selectionMask) }
        }
        window?.makeFirstResponder(self)
    }
    func refreshTextSettings() {
        guard let editor,let textEditor else{return}
        textEditor.toolTip=L("Введите текст. ⌘Enter — применить, Esc — отменить.")
        textEditor.font=editor.currentFont.scaled(by:zoom);textEditor.textColor=editor.settings.color
        textEditor.drawsBackground=editor.textOpaque;textEditor.backgroundColor=editor.settings.secondary
        textEditor.alignment=editor.textAlignment
        textEditor.typingAttributes[.underlineStyle]=editor.textUnderline ? NSUnderlineStyle.single.rawValue : 0
        if textEditor.textStorage?.length ?? 0 > 0 {
            textEditor.textStorage?.addAttribute(.underlineStyle,value:editor.textUnderline ? NSUnderlineStyle.single.rawValue : 0,range:NSRange(location:0,length:textEditor.textStorage!.length))
        }
        textEditor.sizeToFit()
    }
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.modifierFlags.contains(.command) && event.keyCode==36 { commitText();return true }
        if event.keyCode==53 && textEditor != nil { textEditor?.removeFromSuperview();textEditor=nil;window?.makeFirstResponder(self);return true }
        return super.performKeyEquivalent(with:event)
    }
    override func keyDown(with event:NSEvent) {
        guard let editor else{return}
        if editor.isBusy { if event.keyCode==53 { editor.magicTask?.cancel() };return }
        if event.keyCode==49 { spaceDown=true;needsDisplay=true;NSCursor.openHand.set();return }
        if event.keyCode==53 {
            if !magicStroke.isEmpty {magicStroke=[];dragging=false;needsDisplay=true;editor.updateStatus();return}
            cancelSelection();return
        }
        if event.keyCode==36 { finishEditing();return }
        if event.keyCode==51 || event.keyCode==117 { deleteSelection();return }
        if [123,124,125,126].contains(event.keyCode),selection != nil {
            liftSelection();let n:CGFloat=event.modifierFlags.contains(.shift) ? 10 : 1
            let dx:CGFloat=event.keyCode==123 ? -n : event.keyCode==124 ? n : 0
            let dy:CGFloat=event.keyCode==126 ? -n : event.keyCode==125 ? n : 0
            selection=selection?.offsetBy(dx:dx,dy:dy)
            if let path=selectionPath { var t=CGAffineTransform(translationX:dx,y:dy);selectionPath=path.copy(using:&t) };needsDisplay=true;return
        }
        let physical:[UInt16:String]=[46:"m",37:"l",9:"v",35:"p",11:"b",5:"g",17:"t",14:"e",34:"i",6:"z",32:"u",7:"x",2:"d",33:"[",30:"]",31:"o",13:"w",12:"q",1:"s"]
        if let c=physical[event.keyCode] ?? event.charactersIgnoringModifiers?.lowercased() {
            if c=="[" { editor.setBrushSize(max(1,editor.settings.size-1));return }
            if c=="]" { editor.setBrushSize(min(300,editor.settings.size+1));return }
            if c=="x" { editor.swapColors();return }
            if c=="d" { editor.settings.color = .black;editor.settings.secondary = .white;editor.refreshColors();return }
            if let tool=MacPaintTool.allCases.first(where:{$0.shortcut.lowercased()==c}) { editor.setTool(tool);return }
        }
        super.keyDown(with:event)
    }
    override func keyUp(with event:NSEvent) { if event.keyCode==49{spaceDown=false;needsDisplay=true;cursorUpdate(with:event)}else{super.keyUp(with:event)} }
    override func magnify(with event:NSEvent) { editor?.setZoom(zoom*(1+event.magnification),anchor:point(event)) }
    override func scrollWheel(with event:NSEvent) {
        if event.modifierFlags.contains(.command) { editor?.setZoom(zoom*exp(event.scrollingDeltaY*0.015),anchor:point(event)) }
        else{super.scrollWheel(with:event)}
    }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation { .copy }
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        if let urls=sender.draggingPasteboard.readObjects(forClasses:[NSURL.self]) as? [URL],let url=urls.first{editor?.importImage(url);return true}
        return false
    }
}

extension NSFont {
    func scaled(by factor:CGFloat)->NSFont { NSFont(descriptor:fontDescriptor,size:pointSize*factor) ?? .systemFont(ofSize:pointSize*factor) }
}
