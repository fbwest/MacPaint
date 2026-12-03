import AppKit
import PaintCore

enum UI {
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
    static func symbol(_ name:String,size:CGFloat=17)->NSImage? {
        NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:size,weight:.regular))
    }
}

final class SurfaceView:NSView {
    let fillColor:NSColor
    init(_ color:NSColor = .windowBackgroundColor){fillColor=color;super.init(frame:.zero);wantsLayer=true;clipsToBounds=true}
    required init?(coder:NSCoder){fatalError()}
    override var isOpaque:Bool{true}
    override func draw(_ dirtyRect:NSRect){fillColor.setFill();bounds.fill()}
    override func viewDidChangeEffectiveAppearance(){super.viewDidChangeEffectiveAppearance();needsDisplay=true}
}

final class ActionButton:NSButton {
    var actionBlock:(()->Void)?
    init(_ title:String="",symbol:String?=nil,tip:String?=nil,width:CGFloat?=nil,action:@escaping()->Void) {
        super.init(frame:.zero);self.title=title;actionBlock=action
        bezelStyle = .recessed;isBordered=false;target=self;self.action=#selector(invoke)
        font = .systemFont(ofSize:12);imagePosition=title.isEmpty ? .imageOnly : .imageLeading
        if let symbol { image=UI.symbol(symbol) };toolTip=tip ?? title
        setAccessibilityLabel(tip ?? title)
        heightAnchor.constraint(equalToConstant:30).isActive=true
        if let width{widthAnchor.constraint(equalToConstant:width).isActive=true}
    }
    required init?(coder:NSCoder){fatalError()}
    @objc private func invoke(){actionBlock?()}
    override func draw(_ dirtyRect:NSRect) {
        if state == .on {
            UI.blue.withAlphaComponent(0.13).setFill();NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:5,yRadius:5).fill()
        }
        super.draw(dirtyRect)
    }
}

final class Swatch:NSControl {
    var color:NSColor {
        didSet { let p=Pixel(color:color);setAccessibilityLabel(String(format:"Цвет #%02X%02X%02X",p.r,p.g,p.b));needsDisplay=true }
    }
    var primary=false
    var secondary=false
    var onPick:((Bool)->Void)?
    init(color:NSColor,size:CGFloat=22){self.color=color;super.init(frame:.zero);widthAnchor.constraint(equalToConstant:size).isActive=true;heightAnchor.constraint(equalToConstant:size).isActive=true;setAccessibilityElement(true);setAccessibilityRole(.button);let p=Pixel(color:color);setAccessibilityLabel(String(format:"Цвет #%02X%02X%02X",p.r,p.g,p.b))}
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
    let shape:PaintShape
    var onPick:(()->Void)?
    init(_ shape:PaintShape){self.shape=shape;super.init(frame:.zero);title="";isBordered=false;target=self;action=#selector(pick);toolTip=shape.rawValue;setAccessibilityLabel(shape.rawValue);widthAnchor.constraint(equalToConstant:25).isActive=true;heightAnchor.constraint(equalToConstant:25).isActive=true}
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

final class LayerRow:NSView {
    var select:(()->Void)?
    var rename:(()->Void)?
    override func mouseDown(with event:NSEvent){if event.clickCount==2{rename?()}else{select?()}}
}

final class TopStackView:NSStackView {
    override var isFlipped:Bool{true}
}

final class ThumbnailView:NSView {
    var raster:Raster?
    override func draw(_ dirtyRect:NSRect){
        NSColor.white.setFill();bounds.fill()
        NSColor(calibratedWhite:0.86,alpha:1).setFill()
        for y in 0..<8 {for x in 0..<12 where (x+y)%2==0{CGRect(x:CGFloat(x)*6,y:CGFloat(y)*6,width:6,height:6).fill()}}
        if let raster{
            let ratio=min(bounds.width/CGFloat(raster.width),bounds.height/CGFloat(raster.height))
            let size=CGSize(width:CGFloat(raster.width)*ratio,height:CGFloat(raster.height)*ratio)
            raster.nsImage().draw(in:CGRect(x:(bounds.width-size.width)/2,y:(bounds.height-size.height)/2,width:size.width,height:size.height))
        }
        NSColor.separatorColor.setStroke();NSBezierPath(rect:bounds.insetBy(dx:0.5,dy:0.5)).stroke()
    }
}

final class CanvasScrollView:NSScrollView {
    var onResize:(()->Void)?
    override func layout(){super.layout();onResize?()}
}
