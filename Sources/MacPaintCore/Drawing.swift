import AppKit

public enum MacPaintTool: String, CaseIterable {
    case select, lasso, move, pencil, brush, fill, text, eraser, eyedropper, magnifier, shape
    case objectSelect, magicWand, smartBox, smartBrush, smartRemove
    public var isSelection: Bool { [.select, .lasso, .move, .objectSelect, .magicWand, .smartBox, .smartBrush].contains(self) }
    public var title:String {L(titleKey)}
    public var titleKey: String {
        switch self {
        case .select: return "Прямоугольное выделение"; case .lasso: return "Произвольное выделение"
        case .move: return "Перемещение"; case .pencil: return "Карандаш"; case .brush: return "Кисть"
        case .fill: return "Заливка"; case .text: return "Текст"; case .eraser: return "Ластик"
        case .eyedropper: return "Пипетка"; case .magnifier: return "Лупа"; case .shape: return "Фигура"
        case .objectSelect: return "Выделить объект"; case .magicWand: return "Волшебная палочка"
        case .smartBox: return "Умная рамка"; case .smartBrush: return "Умная кисть"
        case .smartRemove: return "Умное удаление"
        }
    }
    public var symbol: String {
        switch self {
        case .select: return "rectangle.dashed"; case .lasso: return "lasso"; case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        case .pencil: return "pencil"; case .brush: return "paintbrush.pointed"; case .fill: return "drop.halffull"
        case .text: return "textformat"; case .eraser: return "eraser"; case .eyedropper: return "eyedropper"
        case .magnifier: return "plus.magnifyingglass"; case .shape: return "square.on.circle"
        case .objectSelect: return "cursorarrow.click.2"; case .magicWand: return "wand.and.stars"
        case .smartBox: return "rectangle.dashed.badge.record"; case .smartBrush: return "paintbrush.pointed"
        case .smartRemove: return "eraser"
        }
    }
    public var shortcut: String {
        switch self {
        case .select: return "M"; case .lasso: return "L"; case .move: return "V"; case .pencil: return "P"
        case .brush: return "B"; case .fill: return "G"; case .text: return "T"; case .eraser: return "E"
        case .eyedropper: return "I"; case .magnifier: return "Z"; case .shape: return "U"
        case .objectSelect: return "O"; case .magicWand: return "W"; case .smartBox: return "Q"; case .smartBrush: return "S"
        case .smartRemove: return "R"
        }
    }
}
public enum BrushStyle: String, CaseIterable {
    case round = "Круглая", calligraphy = "Каллиграфия", marker = "Маркер", airbrush = "Аэрограф"
    case oil = "Масляная", watercolor = "Акварель", crayon = "Восковой мелок", pixel = "Пиксельная", natural = "Щетина"
    public var title:String {L(rawValue)}
}
public enum MacPaintShape: String, CaseIterable {
    case line = "Линия", curve = "Кривая", rectangle = "Прямоугольник", rounded = "Скруглённый", ellipse = "Овал"
    case triangle = "Треугольник", rightTriangle = "Прямоугольный треугольник", diamond = "Ромб", pentagon = "Пятиугольник", hexagon = "Шестиугольник"
    case arrowRight = "Стрелка вправо", arrowLeft = "Стрелка влево", arrowUp = "Стрелка вверх", arrowDown = "Стрелка вниз"
    case star4 = "Звезда 4", star5 = "Звезда 5", star6 = "Звезда 6", heart = "Сердце", lightning = "Молния"
    case speech = "Выноска", cloud = "Облако", plus = "Крест", polygon = "Многоугольник", arc = "Дуга"
    public var title:String {L(rawValue)}
    public func path(in r: CGRect, from start: CGPoint? = nil, to end: CGPoint? = nil) -> CGPath {
        let p = CGMutablePath(), x = r.minX, y = r.minY, w = r.width, h = r.height
        func polygon(_ points: [(CGFloat, CGFloat)], close: Bool = true) {
            guard let first = points.first else { return }
            p.move(to: CGPoint(x: x + first.0*w, y: y + first.1*h))
            for v in points.dropFirst() { p.addLine(to: CGPoint(x: x+v.0*w, y: y+v.1*h)) }
            if close { p.closeSubpath() }
        }
        switch self {
        case .line: p.move(to: start ?? r.origin); p.addLine(to: end ?? CGPoint(x: r.maxX, y: r.maxY))
        case .curve:
            let a = start ?? r.origin, b = end ?? CGPoint(x: r.maxX, y: r.maxY)
            p.move(to: a); p.addCurve(to: b, control1: CGPoint(x: a.x+(b.x-a.x)*0.25, y: b.y), control2: CGPoint(x: a.x+(b.x-a.x)*0.75, y: a.y))
        case .rectangle: p.addRect(r)
        case .rounded: p.addRoundedRect(in: r, cornerWidth: min(w,h)*0.18, cornerHeight: min(w,h)*0.18)
        case .ellipse: p.addEllipse(in: r)
        case .triangle: polygon([(0.5,0),(1,1),(0,1)])
        case .rightTriangle: polygon([(0,0),(1,1),(0,1)])
        case .diamond: polygon([(0.5,0),(1,0.5),(0.5,1),(0,0.5)])
        case .pentagon, .hexagon, .polygon:
            let count = self == .pentagon ? 5 : self == .hexagon ? 6 : 8
            polygon((0..<count).map { i in let a = CGFloat(i)*2 * .pi / CGFloat(count) - .pi/2; return (0.5+cos(a)*0.5, 0.5+sin(a)*0.5) })
        case .arrowRight: polygon([(0,0.3),(0.62,0.3),(0.62,0),(1,0.5),(0.62,1),(0.62,0.7),(0,0.7)])
        case .arrowLeft: polygon([(1,0.3),(0.38,0.3),(0.38,0),(0,0.5),(0.38,1),(0.38,0.7),(1,0.7)])
        case .arrowUp: polygon([(0.3,1),(0.3,0.38),(0,0.38),(0.5,0),(1,0.38),(0.7,0.38),(0.7,1)])
        case .arrowDown: polygon([(0.3,0),(0.3,0.62),(0,0.62),(0.5,1),(1,0.62),(0.7,0.62),(0.7,0)])
        case .star4, .star5, .star6:
            let count = self == .star4 ? 4 : self == .star5 ? 5 : 6
            polygon((0..<count*2).map { i in let a = CGFloat(i) * .pi / CGFloat(count) - .pi/2; let t: CGFloat = i % 2 == 0 ? 0.5 : 0.22; return (0.5+cos(a)*t, 0.5+sin(a)*t) })
        case .heart:
            p.move(to: CGPoint(x: x+w/2, y: y+h))
            p.addCurve(to: CGPoint(x: x, y: y+h*0.28), control1: CGPoint(x: x+w*0.4, y: y+h*0.8), control2: CGPoint(x: x-w*0.02,y:y+h*0.55))
            p.addCurve(to: CGPoint(x:x+w/2,y:y+h*0.2), control1: CGPoint(x:x,y:y-h*0.12), control2: CGPoint(x:x+w*0.4,y:y-h*0.08))
            p.addCurve(to: CGPoint(x:x+w,y:y+h*0.28), control1: CGPoint(x:x+w*0.6,y:y-h*0.08), control2: CGPoint(x:x+w,y:y-h*0.12))
            p.addCurve(to: CGPoint(x:x+w/2,y:y+h), control1: CGPoint(x:x+w*1.02,y:y+h*0.55), control2: CGPoint(x:x+w*0.6,y:y+h*0.8)); p.closeSubpath()
        case .lightning: polygon([(0.45,0),(0.95,0),(0.62,0.4),(0.9,0.4),(0.1,1),(0.36,0.55),(0.05,0.55)])
        case .speech: polygon([(0,0),(1,0),(1,0.75),(0.5,0.75),(0.25,1),(0.3,0.75),(0,0.75)])
        case .cloud:
            let bez = NSBezierPath()
            bez.move(to: CGPoint(x:x+w*0.18,y:y+h*0.75))
            bez.curve(to: CGPoint(x:x+w*0.2,y:y+h*0.25), controlPoint1: CGPoint(x:x-w*0.15,y:y+h*0.75), controlPoint2: CGPoint(x:x-w*0.05,y:y+h*0.25))
            bez.curve(to: CGPoint(x:x+w*0.7,y:y+h*0.18), controlPoint1: CGPoint(x:x+w*0.15,y:y-h*0.05), controlPoint2: CGPoint(x:x+w*0.7,y:y-h*0.05))
            bez.curve(to: CGPoint(x:x+w*0.9,y:y+h*0.7), controlPoint1: CGPoint(x:x+w*1.15,y:y+h*0.02), controlPoint2: CGPoint(x:x+w*1.2,y:y+h*0.6))
            bez.curve(to: CGPoint(x:x+w*0.18,y:y+h*0.75), controlPoint1: CGPoint(x:x+w*0.85,y:y+h*1.05), controlPoint2: CGPoint(x:x+w*0.3,y:y+h*1.02)); bez.close()
            for i in 0..<bez.elementCount {
                var points = [NSPoint](repeating: .zero, count: 3)
                switch bez.element(at: i, associatedPoints: &points) {
                case .moveTo: p.move(to: points[0]); case .lineTo: p.addLine(to: points[0])
                case .curveTo: p.addCurve(to: points[2], control1: points[0], control2: points[1])
                case .closePath: p.closeSubpath(); default: break
                }
            }
        case .plus: polygon([(0.35,0),(0.65,0),(0.65,0.35),(1,0.35),(1,0.65),(0.65,0.65),(0.65,1),(0.35,1),(0.35,0.65),(0,0.65),(0,0.35),(0.35,0.35)])
        case .arc: p.addArc(center: CGPoint(x:r.midX,y:r.maxY), radius: min(w/2,h), startAngle: .pi, endAngle: 0, clockwise: false)
        }
        return p
    }
}

public struct DrawingSettings {
    public var color = NSColor.black
    public var secondary = NSColor.white
    public var size: CGFloat = 6
    public var opacity: CGFloat = 1
    public var brush: BrushStyle = .round
    public var fillShape = false
    public var outlineShape = true
    public init() {}
}

public extension Raster {
    mutating func stroke(from a: CGPoint, to b: CGPoint, settings s: DrawingSettings, erasing: Bool = false, clip: CGRect? = nil, mask: CGPath? = nil, selectionMask: SelectionMask? = nil, pressure: CGFloat = 1) {
        withContext { c in
            if let clip { c.clip(to: clip) }; if let mask { c.addPath(mask); c.clip() }
            selectionMask?.clip(in: c)
            renderStroke(in:c,from:a,to:b,settings:s,erasing:erasing,pressure:pressure)
        }
    }
    mutating func shape(_ shape: MacPaintShape, rect: CGRect, from: CGPoint, to: CGPoint, settings s: DrawingSettings, clip: CGRect? = nil, mask: CGPath? = nil, selectionMask: SelectionMask? = nil, customPath: CGPath? = nil) {
        withContext { c in
            if let clip { c.clip(to: clip) }; if let mask { c.addPath(mask); c.clip() }
            selectionMask?.clip(in: c)
            c.setAlpha(s.opacity); c.setLineWidth(s.size); c.setLineJoin(.round); c.setLineCap(.round)
            let path = customPath ?? shape.path(in: rect, from: from, to: to)
            if s.fillShape && ![.line,.curve,.arc].contains(shape) { c.setFillColor(s.secondary.cgColor); c.addPath(path); c.fillPath() }
            if s.outlineShape || [.line,.curve,.arc].contains(shape) { c.setStrokeColor(s.color.cgColor); c.addPath(path); c.strokePath() }
        }
    }
    mutating func text(_ text: String, rect: CGRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left, underline: Bool = false, background: NSColor? = nil, clip: CGRect? = nil, mask: CGPath? = nil, selectionMask: SelectionMask? = nil) {
        withContext { c in
            if let clip { c.clip(to: clip) }; if let mask { c.addPath(mask); c.clip() }
            selectionMask?.clip(in: c)
            let old = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
            defer { NSGraphicsContext.current = old }
            if let background { background.setFill(); NSBezierPath(rect: rect).fill() }
            let style = NSMutableParagraphStyle(); style.alignment = alignment
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style,
                .underlineStyle: underline ? NSUnderlineStyle.single.rawValue : 0]
            (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
        }
    }
}

// Both the document and hover stamp use document coordinates, including procedural textures.
private func renderStroke(in c:CGContext,from a:CGPoint,to b:CGPoint,settings s:DrawingSettings,erasing:Bool=false,pressure:CGFloat=1) {
    let size=max(1,s.size*pressure)
    c.setBlendMode(erasing ? .clear : .normal); c.setAlpha(s.opacity)
    c.setStrokeColor(s.color.cgColor); c.setFillColor(s.color.cgColor)
    c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(size)
    let dx = b.x-a.x, dy = b.y-a.y, distance = hypot(dx,dy)
    switch s.brush {
    case .round, .marker:
        if s.brush == .marker { c.setAlpha(s.opacity*0.3); c.setLineCap(.square) }
        if distance < 0.01 { c.fillEllipse(in: CGRect(x:a.x-size/2,y:a.y-size/2,width:size,height:size)) }
        else { c.move(to: a); c.addLine(to: b); c.strokePath() }
    case .pixel:
        c.setShouldAntialias(false)
        let steps = max(1,Int(distance))
        for i in 0...steps { let t = CGFloat(i)/CGFloat(steps); c.fill(CGRect(x:round(a.x+dx*t-size/2),y:round(a.y+dy*t-size/2),width:ceil(size),height:ceil(size))) }
    case .calligraphy:
        let steps = max(1,Int(distance/2))
        for i in 0...steps {
            let t = CGFloat(i)/CGFloat(steps), p = CGPoint(x:a.x+dx*t,y:a.y+dy*t)
            c.setLineWidth(max(1,size*0.2)); c.move(to: CGPoint(x:p.x-size*0.35,y:p.y+size*0.35)); c.addLine(to: CGPoint(x:p.x+size*0.35,y:p.y-size*0.35)); c.strokePath()
        }
    case .watercolor:
        for j in (1...5).reversed() {
            c.setAlpha(s.opacity*0.035); c.setLineWidth(size * CGFloat(j)/3)
            c.move(to: a); c.addLine(to: b); c.strokePath()
            c.fillEllipse(in: CGRect(x:b.x-size*CGFloat(j)/6,y:b.y-size*CGFloat(j)/6,width:size*CGFloat(j)/3,height:size*CGFloat(j)/3))
        }
    case .oil, .natural:
        for j in 0..<max(3,Int(size)) {
            let offset = CGFloat(j) - size/2
            c.setAlpha(s.opacity * (s.brush == .oil ? 0.5 : 0.24)); c.setLineWidth(s.brush == .oil ? 2 : 0.7)
            c.move(to: CGPoint(x:a.x+offset,y:a.y+offset*0.22)); c.addLine(to: CGPoint(x:b.x+offset,y:b.y+offset*0.22+0.1)); c.strokePath()
        }
    case .airbrush, .crayon:
        let steps = max(1,Int(distance/2))
        for i in 0...steps {
            let t = CGFloat(i)/CGFloat(steps), p = CGPoint(x:a.x+dx*t,y:a.y+dy*t)
            let dots = min(150, max(10, Int(size*1.5)))
            for j in 0..<dots {
                let hash = abs(sin(Double(i*793+j*331)+Double(p.x*3.1+p.y*7.7))*43758.5453)
                let angle = (hash-floor(hash))*2 * Double.pi
                let rr = abs(sin(hash*0.31))
                let radius = sqrt(rr) * Double(size)/2
                let d: CGFloat = s.brush == .crayon ? 1.1 : 0.8
                c.setAlpha(s.opacity * (s.brush == .crayon ? 0.38 : 0.13))
                c.fillEllipse(in: CGRect(x:p.x+cos(angle)*radius,y:p.y+sin(angle)*radius,width:d,height:d))
            }
        }
    }
}

public extension DrawingSettings {
    /// A small, disposable stamp; creating it never changes the document or its history.
    func stampPreview(at point:CGPoint)->(raster:Raster,rect:CGRect) {
        // Watercolor extends beyond the nominal brush diameter; keep that feathering.
        let radius=max(1,size)+2
        let rect=CGRect(x:point.x-radius,y:point.y-radius,width:radius*2,height:radius*2).integral
        var raster=Raster(width:Int(rect.width),height:Int(rect.height))
        raster.withContext { c in
            c.translateBy(x:-rect.minX,y:-rect.minY)
            renderStroke(in:c,from:point,to:point,settings:self)
        }
        return (raster,rect)
    }
}
