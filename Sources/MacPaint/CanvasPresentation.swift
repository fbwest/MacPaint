import AppKit
import QuartzCore
import MacPaintCore

/// Original pixels live in image layers. Scrolling/zooming changes geometry, not
/// a viewport-sized CPU bitmap. AppKit continues to own the view's backing layer.
final class CanvasPresentation {
    let paper = CALayer()
    let clipped = CALayer()
    let checker = CALayer()
    let image = CALayer()
    let floating = CALayer()
    private(set) var imageUpdates = 0
    private var compositeImage:CGImage?
    private var floatingImage:CGImage?
    private var checkerSize = CGSize.zero
    private var checkerScale: CGFloat = 0

    init() {
        paper.backgroundColor = NSColor.white.cgColor
        paper.borderWidth=1;paper.borderColor=NSColor.black.withAlphaComponent(0.16).cgColor
        paper.shadowRadius = 9; paper.shadowOffset = CGSize(width:0,height:2)
        clipped.masksToBounds = true
        for layer in [checker,image,floating] {
            layer.contentsGravity = .resize
            clipped.addSublayer(layer)
        }
    }

    func update(in root: CALayer, rect: CGRect, viewport: CGRect, zoom: CGFloat,
                scale: CGFloat, dark: Bool, composite: CGImage?, selectionImage: CGImage?, selection: CGRect?) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if paper.superlayer !== root { root.insertSublayer(paper,at:0); root.insertSublayer(clipped,at:1) }
        root.backgroundColor = (dark ? NSColor(calibratedWhite:0.13,alpha:1) : NSColor(srgbRed:0.895,green:0.906,blue:0.922,alpha:1)).cgColor
        let resized=paper.bounds.size != rect.size
        paper.frame = rect; clipped.frame = rect
        paper.shadowColor = NSColor.black.cgColor; paper.shadowOpacity = dark ? 0.4 : 0.16
        if resized { paper.shadowPath = CGPath(rect:CGRect(origin:.zero,size:rect.size),transform:nil) }
        image.frame = CGRect(origin:.zero,size:rect.size)
        if compositeImage !== composite { image.contents=composite;compositeImage=composite;imageUpdates += 1 }
        image.magnificationFilter = zoom > 1 ? .nearest : .linear
        image.minificationFilter = .trilinear
        floating.isHidden = selectionImage == nil || selection == nil
        if floatingImage !== selectionImage { floating.contents=selectionImage;floatingImage=selectionImage;imageUpdates += 1 }
        if let selection {
            floating.frame = CGRect(x:selection.minX*zoom,y:selection.minY*zoom,width:selection.width*zoom,height:selection.height*zoom)
        }
        floating.magnificationFilter = image.magnificationFilter
        floating.minificationFilter = .trilinear
        updateViewport(rect:rect,viewport:viewport,scale:scale)
    }

    func updateViewport(rect:CGRect,viewport:CGRect,scale:CGFloat) {
        guard !viewport.isEmpty else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // A reusable screen-sized checker texture with a scrolling margin, aligned to document tiles.
        // Moving it in 20-point steps preserves its phase without repainting it.
        let size=CGSize(width:ceil(viewport.width/20)*20+280,height:ceil(viewport.height/20)*20+280)
        if checkerSize != size || checkerScale != scale {
            let w=Int(ceil(size.width*scale)),h=Int(ceil(size.height*scale))
            if Raster.validSize(w,h) {
                var raster=Raster(width:w,height:h,fill:.white)
                raster.withContext { c in
                    c.scaleBy(x:scale,y:scale)
                    c.setFillColor(NSColor(calibratedWhite:0.87,alpha:1).cgColor)
                    for y in 0..<Int(size.height/10) { for x in 0..<Int(size.width/10) where (x+y)%2==0 {
                        c.fill(CGRect(x:x*10,y:y*10,width:10,height:10))
                    } }
                }
                checker.contents=raster.image()
            }
            checkerSize=size;checkerScale=scale
            checker.magnificationFilter = .nearest; checker.minificationFilter = .nearest
        }
        checker.frame=CGRect(x:floor((viewport.minX-rect.minX-120)/20)*20,
                             y:floor((viewport.minY-rect.minY-120)/20)*20,width:size.width,height:size.height)
    }

}

/// Only small editing overlays are rasterized, bounded by the visible viewport.
final class CanvasOverlayView:NSView {
    weak var canvas:CanvasView?
    override var isFlipped:Bool { true }
    override func hitTest(_ point:NSPoint)->NSView? { nil }
    override func draw(_ dirtyRect:NSRect) {
        guard let c=NSGraphicsContext.current?.cgContext else { return }
        canvas?.drawOverlays(dirtyRect,context:c)
    }
}
