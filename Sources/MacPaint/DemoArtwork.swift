import AppKit
import MacPaintCore

enum DemoArtwork{
    static func make()->MacPaintState{
        let w=1152,h=720
        var s=MacPaintState(width:w,height:h,transparent:true)
        var sky=Raster(width:w,height:h,fill:Pixel(231,241,247))
        sky.withContext{c in
            let colors=[NSColor(srgbRed:0.65,green:0.82,blue:0.92,alpha:1).cgColor,NSColor(srgbRed:0.9,green:0.94,blue:0.93,alpha:1).cgColor]
            if let g=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:[0,1]){c.drawLinearGradient(g,start:.zero,end:CGPoint(x:0,y:620),options:[])}
            c.setFillColor(NSColor(srgbRed:1,green:0.8,blue:0.34,alpha:1).cgColor);c.fillEllipse(in:CGRect(x:795,y:110,width:130,height:130))
        }
        s.layers=[MacPaintLayer(name:L("Небо и солнце"),raster:sky)]
        var mountains=Raster(width:w,height:h)
        mountains.withContext{c in
            func poly(_ points:[CGPoint],_ color:NSColor){c.setFillColor(color.cgColor);c.beginPath();c.addLines(between:points);c.closePath();c.fillPath()}
            poly([CGPoint(x:0,y:490),CGPoint(x:225,y:230),CGPoint(x:400,y:440),CGPoint(x:612,y:170),CGPoint(x:905,y:505),CGPoint(x:1152,y:360),CGPoint(x:1152,y:720),CGPoint(x:0,y:720)],NSColor(srgbRed:0.39,green:0.58,blue:0.68,alpha:1))
            poly([CGPoint(x:150,y:315),CGPoint(x:225,y:230),CGPoint(x:305,y:327),CGPoint(x:248,y:304),CGPoint(x:212,y:326),CGPoint(x:196,y:299)],NSColor(srgbRed:0.92,green:0.96,blue:0.97,alpha:1))
            poly([CGPoint(x:519,y:280),CGPoint(x:612,y:170),CGPoint(x:720,y:294),CGPoint(x:648,y:267),CGPoint(x:606,y:292),CGPoint(x:582,y:253),CGPoint(x:562,y:278)],NSColor(srgbRed:0.95,green:0.98,blue:0.98,alpha:1))
            poly([CGPoint(x:0,y:560),CGPoint(x:334,y:350),CGPoint(x:580,y:575),CGPoint(x:842,y:337),CGPoint(x:1152,y:579),CGPoint(x:1152,y:720),CGPoint(x:0,y:720)],NSColor(srgbRed:0.2,green:0.4,blue:0.44,alpha:1))
            poly([CGPoint(x:334,y:350),CGPoint(x:580,y:575),CGPoint(x:440,y:548)],NSColor(srgbRed:0.16,green:0.33,blue:0.38,alpha:1))
            poly([CGPoint(x:842,y:337),CGPoint(x:1152,y:579),CGPoint(x:920,y:525)],NSColor(srgbRed:0.15,green:0.31,blue:0.36,alpha:1))
        }
        s.layers.append(MacPaintLayer(name:L("Горные вершины"),raster:mountains))
        var land=Raster(width:w,height:h)
        land.withContext{c in
            c.setFillColor(NSColor(srgbRed:0.13,green:0.3,blue:0.3,alpha:1).cgColor)
            let path=CGMutablePath();path.move(to:CGPoint(x:0,y:570));path.addCurve(to:CGPoint(x:1152,y:570),control1:CGPoint(x:360,y:760),control2:CGPoint(x:870,y:435));path.addLine(to:CGPoint(x:1152,y:720));path.addLine(to:CGPoint(x:0,y:720));path.closeSubpath();c.addPath(path);c.fillPath()
            for i in 0..<18{
                let x=CGFloat(i)*73-20,y=CGFloat(590+Int(sin(Double(i)*0.7)*40)),height=CGFloat(60+(i*37)%85)
                c.setFillColor(NSColor(srgbRed:0.09,green:0.23,blue:0.25,alpha:1).cgColor)
                c.move(to:CGPoint(x:x,y:y-height));c.addLine(to:CGPoint(x:x-24,y:y));c.addLine(to:CGPoint(x:x+24,y:y));c.closePath();c.fillPath()
            }
        }
        s.layers.append(MacPaintLayer(name:L("Лес на переднем плане"),raster:land))
        var lettering=Raster(width:w,height:h)
        lettering.text(L("Дальше — только горы."),rect:CGRect(x:64,y:55,width:850,height:58),font:NSFont.systemFont(ofSize:44,weight:.semibold),color:NSColor(srgbRed:0.08,green:0.22,blue:0.3,alpha:1))
        lettering.text(L("Нарисовано в MacPaint"),rect:CGRect(x:67,y:114,width:600,height:35),font:NSFont.systemFont(ofSize:20),color:NSColor(srgbRed:0.25,green:0.4,blue:0.47,alpha:1))
        s.layers.append(MacPaintLayer(name:L("Текст"),raster:lettering));s.activeIndex=2;return s
    }
}
