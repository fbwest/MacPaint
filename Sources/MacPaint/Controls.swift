import AppKit
import MacPaintCore

enum AppRunMode {
    static var isVerification: Bool {
        CommandLine.arguments.contains("--smoke") || CommandLine.arguments.contains("--visual-checks") || CommandLine.arguments.contains("--localization-checks") || CommandLine.arguments.contains("--scroll-checks") || CommandLine.arguments.contains("--magic-checks") || CommandLine.arguments.contains("--object-checks")
    }
}

enum UI {
    static weak var actionAnchor: NSView?
    /// One semantic surface color for app chrome and native dialogs in both themes.
    static var surfaceColor: NSColor { .windowBackgroundColor }
    static func prepareDialog(_ window: NSWindow) {
        window.backgroundColor = surfaceColor
        window.titlebarAppearsTransparent = true
    }
    static func alert(error: Error? = nil) -> NSAlert {
        let alert = error.map { NSAlert(error: $0) } ?? NSAlert()
        prepareDialog(alert.window)
        return alert
    }
    static let blue = NSColor(srgbRed:0.02,green:0.38,blue:0.82,alpha:1)
    static func label(_ text:String,size:CGFloat=11,color:NSColor = .secondaryLabelColor,weight:NSFont.Weight = .regular)->NSTextField {
        let l=NSTextField(labelWithString:text);l.font = .systemFont(ofSize:size,weight:weight);l.textColor=color;l.lineBreakMode = .byTruncatingTail;return l
    }
    static func row(_ views:[NSView],spacing:CGFloat=6)->NSStackView {
        let stack=NSStackView(views:views);stack.orientation = .horizontal;stack.alignment = .centerY;stack.spacing=spacing;return stack
    }
    static func column(_ views:[NSView],spacing:CGFloat=6)->NSStackView {
        let stack=NSStackView(views:views);stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=spacing;return stack
    }
    static func divider(vertical:Bool=true)->NSBox {
        let box=NSBox();box.boxType = .separator
        if vertical { box.widthAnchor.constraint(equalToConstant:1).isActive=true }
        else { box.heightAnchor.constraint(equalToConstant:1).isActive=true }
        return box
    }
    static func spacer()->NSView { let v=NSView();v.setContentHuggingPriority(.init(1),for:.horizontal);return v }
    static func formRow(_ title: String, _ control: NSView, labelWidth: CGFloat = 110) -> NSStackView {
        let caption = label(title, size: 12, color: .labelColor)
        caption.alignment = .right
        caption.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true
        caption.setContentCompressionResistancePriority(.required, for: .horizontal)
        return row([caption, control], spacing: 12)
    }
    static func symbol(_ name:String,size:CGFloat=17)->NSImage? {
        NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:size,weight:.regular))
    }
    static func brushSample(_ brush:BrushStyle)->NSImage {
        var settings=DrawingSettings();settings.brush=brush;settings.color = .black
        settings.size=20;settings.opacity=1
        // Use the real renderer at 2× resolution, independent of the current paint settings.
        var sample=Raster(width:72,height:40)
        if [.round,.calligraphy,.pixel].contains(brush) {
            let center=CGPoint(x:36,y:20)
            sample.stroke(from:center,to:center,settings:settings)
        } else {
            sample.stroke(from:CGPoint(x:20,y:20),to:CGPoint(x:52,y:20),settings:settings)
        }
        // Keep the brush texture while giving template rendering a full-opacity ink sample.
        let peak=stride(from:3,to:sample.bytes.count,by:4).map{sample.bytes[$0]}.max() ?? 0
        if peak>0 && peak<255 {
            for i in stride(from:3,to:sample.bytes.count,by:4) {sample.bytes[i]=UInt8(Int(sample.bytes[i])*255/Int(peak))}
        }
        let image=NSImage(cgImage:sample.image(),size:NSSize(width:36,height:20))
        image.isTemplate=true
        return image
    }
}

/// AppKit owns the outer frame of a panel accessory. Only its content uses Auto Layout.
/// Passing a frame-only NSStackView directly leaves its outer position unconstrained.
final class PanelAccessoryView: NSView {
    let content: NSView
    init(content: NSView, minimumWidth: CGFloat = 360, horizontalInset: CGFloat = 24) {
        self.content = content
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = true
        autoresizingMask = [.width]
        clipsToBounds = true
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalInset),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalInset),
            content.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
        let size = content.fittingSize
        setFrameSize(NSSize(width: max(minimumWidth, ceil(size.width + horizontalInset * 2)),
                            height: max(52, ceil(size.height + 24))))
        layoutSubtreeIfNeeded()
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class AppIconView:NSImageView {
    override func draw(_ dirtyRect:NSRect) {
        let context=NSGraphicsContext.current
        let interpolation=context?.imageInterpolation
        context?.imageInterpolation = .none
        defer { if let interpolation { context?.imageInterpolation=interpolation } }
        super.draw(dirtyRect)
    }
}

final class SurfaceView:NSView {
    let fillColor:NSColor
    init(_ color:NSColor = UI.surfaceColor){fillColor=color;super.init(frame:.zero);wantsLayer=true;clipsToBounds=true}
    required init?(coder:NSCoder){fatalError()}
    override var isOpaque:Bool{true}
    override func draw(_ dirtyRect:NSRect){fillColor.setFill();bounds.fill()}
    override func viewDidChangeEffectiveAppearance(){super.viewDidChangeEffectiveAppearance();needsDisplay=true}
}

private final class OffsetTitleButtonCell:NSButtonCell {
    var titleOffsetY:CGFloat=0
    override func drawTitle(_ title:NSAttributedString,withFrame frame:NSRect,in controlView:NSView)->NSRect {
        var titleFrame=frame
        titleFrame.origin.y += controlView.isFlipped ? titleOffsetY : -titleOffsetY
        return super.drawTitle(title,withFrame:titleFrame,in:controlView)
    }
}

final class ActionButton:NSButton {
    var actionBlock:(()->Void)?
    private let isMomentary:Bool
    init(_ title:String="",symbol:String?=nil,tip:String?=nil,width:CGFloat?=nil,height:CGFloat=30,isMomentary:Bool=false,titleOffsetY:CGFloat=0,action:@escaping()->Void) {
        self.isMomentary=isMomentary
        super.init(frame:.zero)
        if titleOffsetY != 0 {
            let titleCell=OffsetTitleButtonCell(textCell:title)
            titleCell.titleOffsetY=titleOffsetY
            cell=titleCell
        }
        self.title=title;actionBlock=action
        bezelStyle = .recessed;isBordered=false;target=self;self.action=#selector(invoke)
        font = .systemFont(ofSize:12);imagePosition=title.isEmpty ? .imageOnly : .imageLeading
        if let symbol { image=UI.symbol(symbol) };toolTip=tip ?? title
        setAccessibilityLabel(tip ?? title)
        heightAnchor.constraint(equalToConstant:height).isActive=true
        if let width{widthAnchor.constraint(equalToConstant:width).isActive=true}
    }
    required init?(coder:NSCoder){fatalError()}
    func alignTitleToIconColumn() {
        alignment = .left
        guard let symbol=image else{return}
        // Keep a shared icon column plus a separate gap before every title.
        let columnWidth:CGFloat=24, gap:CGFloat=6, size=symbol.size
        let icon=NSImage(size:NSSize(width:columnWidth+gap,height:size.height),flipped:false) { rect in
            symbol.draw(in:NSRect(x:rect.minX+(columnWidth-size.width)/2,y:rect.minY,width:size.width,height:size.height),from:.zero,operation:.sourceOver,fraction:1)
            return true
        }
        // SF Symbols carry baseline metrics; preserve them so titles stay at their native height.
        icon.alignmentRect=NSRect(x:0,y:symbol.alignmentRect.minY,width:columnWidth+gap,height:symbol.alignmentRect.height)
        icon.isTemplate=true
        image=icon
    }
    @objc private func invoke(){
        // AppKit leaves the state on even for momentary buttons. Only tools keep selection.
        if isMomentary { state = .off;needsDisplay=true }
        UI.actionAnchor = self
        defer { UI.actionAnchor = nil }
        actionBlock?()
    }
    override func draw(_ dirtyRect:NSRect) {
        if state == .on {
            UI.blue.withAlphaComponent(0.13).setFill();NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:5,yRadius:5).fill()
        }
        super.draw(dirtyRect)
    }
}

final class Swatch:NSControl {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    var color:NSColor {
        didSet { let p=Pixel(color:color);setAccessibilityLabel(String(format:L("Цвет #%02X%02X%02X"),p.r,p.g,p.b));needsDisplay=true }
    }
    var primary=false
    var secondary=false
    var onPick:((Bool)->Void)?
    init(color:NSColor,size:CGFloat=22){self.color=color;super.init(frame:.zero);widthAnchor.constraint(equalToConstant:size).isActive=true;heightAnchor.constraint(equalToConstant:size).isActive=true;setAccessibilityElement(true);setAccessibilityRole(.button);let p=Pixel(color:color);setAccessibilityLabel(String(format:L("Цвет #%02X%02X%02X"),p.r,p.g,p.b))}
    required init?(coder:NSCoder){fatalError()}
    override func draw(_ dirtyRect:NSRect) {
        let outer=bounds.insetBy(dx:1.5,dy:1.5)
        if primary || secondary {
            (primary ? UI.blue : NSColor.secondaryLabelColor).setStroke();let border=NSBezierPath(ovalIn:outer);border.lineWidth=2;border.stroke()
        }
        let r=bounds.insetBy(dx:primary || secondary ? 5 : 3,dy:primary || secondary ? 5 : 3)
        color.setFill();NSBezierPath(ovalIn:r).fill();NSColor.black.withAlphaComponent(0.13).setStroke();let p=NSBezierPath(ovalIn:r);p.lineWidth=0.7;p.stroke()
    }
    override func mouseDown(with event:NSEvent){onPick?(event.modifierFlags.contains(.control));needsDisplay=true}
    override func rightMouseDown(with event:NSEvent){onPick?(true);needsDisplay=true}
    override func accessibilityPerformPress()->Bool{onPick?(false);needsDisplay=true;return true}
}

final class ShapeButton:NSButton {
    override var isFlipped:Bool{true}
    let shape:MacPaintShape
    var onPick:(()->Void)?
    init(_ shape:MacPaintShape){self.shape=shape;super.init(frame:.zero);title="";isBordered=false;target=self;action=#selector(pick);toolTip=shape.title;setAccessibilityLabel(shape.title);widthAnchor.constraint(equalToConstant:25).isActive=true;heightAnchor.constraint(equalToConstant:25).isActive=true}
    required init?(coder:NSCoder){fatalError()}
    @objc private func pick(){onPick?()}
    override func draw(_ dirtyRect:NSRect){
        if state == .on{UI.blue.withAlphaComponent(0.14).setFill();NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:4,yRadius:4).fill()}
        guard let c=NSGraphicsContext.current?.cgContext else{return}
        c.saveGState()
        c.setStrokeColor((state == .on ? UI.blue : NSColor.labelColor).cgColor);c.setLineWidth(1.35);c.setLineJoin(.round)
        c.addPath(shape.path(in:bounds.insetBy(dx:5,dy:5)));c.strokePath();c.restoreGState()
    }
}

final class ShapeStyleButton:NSButton {
    override var isFlipped:Bool{true}
    enum Kind {case outline,fill}
    let kind:Kind
    var onToggle:(()->Void)?
    init(_ kind:Kind,applied:Bool) {
        self.kind=kind
        super.init(frame:.zero)
        title="";isBordered=false;setButtonType(.toggle)
        target=self;action=#selector(toggle)
        widthAnchor.constraint(equalToConstant:48).isActive=true
        heightAnchor.constraint(equalToConstant:34).isActive=true
        update(applied:applied)
    }
    required init?(coder:NSCoder){fatalError()}
    func update(applied:Bool) {
        state=applied ? .on : .off
        let label=kind == .outline ? L(applied ? "Контур" : "Без контура") : L(applied ? "Сплошная заливка" : "Без заливки")
        toolTip=label;setAccessibilityLabel(label);needsDisplay=true
    }
    @objc private func toggle(){onToggle?()}
    override func draw(_ dirtyRect:NSRect) {
        if isHighlighted {
            UI.blue.withAlphaComponent(0.13).setFill()
            NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:5,yRadius:5).fill()
        }
        guard let c=NSGraphicsContext.current?.cgContext else{return}
        c.saveGState();defer{c.restoreGState()}
        c.setStrokeColor(NSColor.labelColor.cgColor);c.setFillColor(NSColor.labelColor.cgColor)
        c.setLineWidth(1.5);c.setLineJoin(.round)
        let rect=CGRect(x:bounds.midX-16,y:bounds.midY-11,width:32,height:22)
        let outer=MacPaintShape.rounded.path(in:rect)
        if kind == .outline {
            if state == .off {c.setLineDash(phase:0,lengths:[4,2.5])}
            c.addPath(outer);c.strokePath()
        } else {
            c.addPath(outer);c.strokePath()
            let innerRect=rect.insetBy(dx:3,dy:3)
            let inner=MacPaintShape.rounded.path(in:innerRect)
            c.addPath(inner)
            if state == .on {c.fillPath()}
            else {
                c.strokePath();c.addPath(inner);c.clip()
                c.move(to:CGPoint(x:innerRect.minX,y:innerRect.maxY));c.addLine(to:CGPoint(x:innerRect.maxX,y:innerRect.minY));c.strokePath()
            }
        }
    }
}

final class MovableTextView:NSTextView {
    private let dragBorderWidth:CGFloat=4
    private let dragBorderOutset:CGFloat=10
    private var dragStart:CGPoint?
    private var dragOrigin=CGPoint.zero
    func isOnDragBorder(_ point:CGPoint)->Bool {
        bounds.insetBy(dx:-dragBorderOutset,dy:-dragBorderOutset).contains(point) && !bounds.insetBy(dx:dragBorderWidth,dy:dragBorderWidth).contains(point)
    }
    override func hitTest(_ point:NSPoint)->NSView? {
        if !isHidden,alphaValue>0,isOnDragBorder(convert(point,from:superview)) {return self}
        return super.hitTest(point)
    }
    override func resetCursorRects(){
        super.resetCursorRects()
        let w=min(dragBorderWidth,bounds.width/2),h=min(dragBorderWidth,bounds.height/2)
        for rect in [CGRect(x:bounds.minX,y:bounds.minY,width:bounds.width,height:h),
                     CGRect(x:bounds.minX,y:bounds.maxY-h,width:bounds.width,height:h),
                     CGRect(x:bounds.minX,y:bounds.minY,width:w,height:bounds.height),
                     CGRect(x:bounds.maxX-w,y:bounds.minY,width:w,height:bounds.height)] {
            let visible=rect.intersection(visibleRect)
            if !visible.isEmpty {addCursorRect(visible,cursor:.openHand)}
        }
    }
    override func cursorUpdate(with event:NSEvent){
        if dragStart != nil {NSCursor.closedHand.set()}
        else if isOnDragBorder(convert(event.locationInWindow,from:nil)) {NSCursor.openHand.set()}
        else {NSCursor.iBeam.set()}
    }
    override func mouseMoved(with event:NSEvent){
        super.mouseMoved(with:event);cursorUpdate(with:event)
    }
    override func mouseDown(with event:NSEvent){
        guard isOnDragBorder(convert(event.locationInWindow,from:nil)),let superview else {super.mouseDown(with:event);return}
        dragStart=superview.convert(event.locationInWindow,from:nil);dragOrigin=frame.origin
        window?.makeFirstResponder(self);NSCursor.closedHand.set()
    }
    override func mouseDragged(with event:NSEvent){
        guard let dragStart,let superview else {super.mouseDragged(with:event);return}
        let point=superview.convert(event.locationInWindow,from:nil)
        setFrameOrigin(CGPoint(x:dragOrigin.x+point.x-dragStart.x,y:dragOrigin.y+point.y-dragStart.y))
    }
    override func mouseUp(with event:NSEvent){
        guard dragStart != nil else {super.mouseUp(with:event);return}
        dragStart=nil;window?.invalidateCursorRects(for:self);NSCursor.openHand.set()
    }
}

final class LayerRow:NSView {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    override func hitTest(_ point:NSPoint)->NSView? {
        guard let hit=super.hitTest(point) else{return nil}
        return hit is NSButton ? hit : self
    }
    var isSelected=false {didSet{needsDisplay=true}}
    var select:(()->Void)?
    var rename:(()->Void)?
    override func draw(_ dirtyRect:NSRect){
        let path=NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:7,yRadius:7)
        UI.surfaceColor.setFill();path.fill()
        if isSelected {UI.blue.withAlphaComponent(0.12).setFill();path.fill()}
        else {NSColor.separatorColor.setStroke();path.lineWidth=0.5;path.stroke()}
        if isSelected {UI.blue.withAlphaComponent(0.4).setStroke();path.lineWidth=1;path.stroke()}
    }
    override func viewDidChangeEffectiveAppearance(){super.viewDidChangeEffectiveAppearance();needsDisplay=true}
    override func mouseDown(with event:NSEvent){if event.clickCount==2{rename?()}else{select?()}}
}

final class TopStackView:NSStackView {
    override var isFlipped:Bool{true}
}

final class ThumbnailView:NSView {
    var raster:Raster?
    override func draw(_ dirtyRect:NSRect){
        guard let raster,bounds.width>0,bounds.height>0,
              let context=NSGraphicsContext.current?.cgContext else{return}
        let ratio=min(bounds.width/CGFloat(raster.width),bounds.height/CGFloat(raster.height))
        let size=CGSize(width:CGFloat(raster.width)*ratio,height:CGFloat(raster.height)*ratio)
        let rect=CGRect(x:bounds.midX-size.width/2,y:bounds.midY-size.height/2,width:size.width,height:size.height)
        // Padding around the fitted canvas belongs to the row, not to the layer's transparency.
        context.saveGState();defer{context.restoreGState()}
        context.clip(to:rect)
        NSColor.white.setFill();rect.fill()
        NSColor(calibratedWhite:0.86,alpha:1).setFill()
        for y in 0..<Int(ceil(rect.height/6)) {for x in 0..<Int(ceil(rect.width/6)) where (x+y)%2==0{CGRect(x:rect.minX+CGFloat(x)*6,y:rect.minY+CGFloat(y)*6,width:6,height:6).fill()}}
        raster.nsImage().draw(in:rect)
        let border=NSBezierPath(rect:rect.insetBy(dx:min(0.5,rect.width/2),dy:min(0.5,rect.height/2)))
        NSColor.separatorColor.setStroke();border.stroke()
    }
}

final class CanvasScrollView:NSScrollView {
    var onResize:(()->Void)?
    private var previousContentSize=CGSize.zero
    override func layout(){
        super.layout()
        guard contentSize != previousContentSize else { return }
        previousContentSize=contentSize;onResize?()
    }
}
