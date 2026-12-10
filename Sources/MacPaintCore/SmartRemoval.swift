import AppKit

public enum SmartRemovalError: LocalizedError {
    case invalidMask, noBackground, regionTooLarge
    public var errorDescription: String? {
        switch self {
        case .invalidMask: return L("Не удалось создать маску удаления.")
        case .noBackground: return L("Недостаточно фона для восстановления. Закрасьте меньшую область на слое с изображением.")
        case .regionTooLarge: return L("Область удаления слишком велика. Удалите детали несколькими небольшими мазками.")
        }
    }
}

public extension SelectionMask {
    /// Round, continuous footprint in top-left document coordinates; independent of paint style/color.
    static func removalStroke(width: Int, height: Int, points: [CGPoint], size: CGFloat,
                              clipping: SelectionMask? = nil) throws -> SelectionMask {
        guard Raster.validSize(width,height), size.isFinite, size > 0,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              clipping == nil || (clipping!.width == width && clipping!.height == height) else {
            throw SmartRemovalError.invalidMask
        }
        var coverage = Raster(width:width,height:height)
        coverage.withContext { c in
            c.setFillColor(NSColor.white.cgColor);c.setStrokeColor(NSColor.white.cgColor)
            c.setLineWidth(size);c.setLineCap(.round);c.setLineJoin(.round)
            if let first = points.first {
                c.fillEllipse(in:CGRect(x:first.x-size/2,y:first.y-size/2,width:size,height:size))
                c.move(to:first)
                for point in points.dropFirst() { c.addLine(to:point) }
                c.strokePath()
            }
        }
        let values = (0..<width*height).map { i in
            UInt8(Int(coverage.bytes[i*4+3]) * Int(clipping?.values[i] ?? 255) / 255)
        }
        return SelectionMask(width:width,height:height,values:values)
    }
}

public extension Raster {
    /// Local, deterministic patch synthesis followed by a multiscale Poisson reconstruction.
    /// Sources never include painted pixels. Only mask-covered bytes are changed in the result.
    func removingDetails(mask: SelectionMask, checkCancellation: () throws -> Void = {}) throws -> Raster {
        guard mask.width == width && mask.height == height else { throw SmartRemovalError.invalidMask }
        try checkCancellation()
        guard !mask.bounds.isNull else { return self }
        let margin = max(32, min(160, Int(max(mask.bounds.width,mask.bounds.height))))
        let rect = mask.bounds.insetBy(dx:-CGFloat(margin),dy:-CGFloat(margin))
            .intersection(CGRect(x:0,y:0,width:width,height:height)).integral
        let x0=Int(rect.minX), y0=Int(rect.minY), w=Int(rect.width), h=Int(rect.height)
        guard w*h <= 4_000_000 else {throw SmartRemovalError.regionTooLarge}
        var pixels=[SIMD4<Float>](), holes=[Bool]()
        pixels.reserveCapacity(w*h);holes.reserveCapacity(w*h)
        for y in 0..<h {
            if y % 32 == 0 { try checkCancellation() }
            for x in 0..<w {
                let i=(y+y0)*width+x+x0, b=i*4
                pixels.append(SIMD4(Float(bytes[b]),Float(bytes[b+1]),Float(bytes[b+2]),Float(bytes[b+3])))
                holes.append(mask.values[i] > 0)
            }
        }
        guard holes.lazy.filter({$0}).prefix(300_001).count <= 300_000 else {throw SmartRemovalError.regionTooLarge}
        var levels=[RemovalLevel(width:w,height:h,pixels:pixels,holes:holes)]
        // Conservative max-pooling keeps even a one-pixel detail out of every source pyramid.
        while let last=levels.last, max(last.width,last.height)>40, min(last.width,last.height)>8 {
            let small=last.downsampled()
            guard small.hasSources else { break }
            levels.append(small)
        }
        guard levels[0].hasSources else { throw SmartRemovalError.noBackground }
        var coarse: RemovalLevel?
        for index in levels.indices.reversed() {
            try checkCancellation()
            var level=levels[index]
            // Drop old pyramid storage as it is consumed; document pixels remain immutable.
            levels[index]=RemovalLevel(width:1,height:1,pixels:[.zero],holes:[false])
            try level.restore(from:coarse,checkCancellation:checkCancellation)
            coarse=level
        }
        guard let restored=coarse else { return self }
        var result=self
        for y in 0..<h {
            if y % 32 == 0 { try checkCancellation() }
            for x in 0..<w where holes[y*w+x] {
                let i=(y+y0)*width+x+x0, b=i*4, alpha=Float(mask.values[i])/255
                let p=restored.output[y*w+x]
                let a=max(0,min(255,p.w))
                for channel in 0..<4 {
                    let value=max(0,min(channel == 3 ? 255 : a,p[channel]))
                    result.bytes[b+channel]=UInt8(max(0,min(255,(Float(bytes[b+channel])*(1-alpha)+value*alpha).rounded())))
                }
            }
        }
        try checkCancellation()
        return result
    }
}

private struct RemovalLevel {
    let width: Int, height: Int
    let pixels: [SIMD4<Float>]
    let holes: [Bool]
    var output=[SIMD4<Float>]()
    var field=[Int]()
    private var randomState: UInt64 = 0x4d61635061696e74

    init(width:Int,height:Int,pixels:[SIMD4<Float>],holes:[Bool]) {
        self.width=width;self.height=height;self.pixels=pixels;self.holes=holes
    }
    var hasSources: Bool { zip(pixels,holes).contains { !$0.1 && $0.0.w > 0 } }
    func at(_ x:Int,_ y:Int)->Int { min(height-1,max(0,y))*width+min(width-1,max(0,x)) }
    mutating func random(_ limit:Int)->Int {
        randomState = randomState &* 6364136223846793005 &+ 1442695040888963407
        return Int((randomState >> 32) % UInt64(max(1,limit)))
    }
    func downsampled()->RemovalLevel {
        let w=(width+1)/2,h=(height+1)/2
        var p=[SIMD4<Float>](repeating:.zero,count:w*h),m=[Bool](repeating:false,count:w*h)
        for y in 0..<h {for x in 0..<w {
            var count:Float=0
            for dy in 0..<2 {for dx in 0..<2 where x*2+dx<width && y*2+dy<height {
                let i=(y*2+dy)*width+x*2+dx
                m[y*w+x] = m[y*w+x] || holes[i]
                if !holes[i] {p[y*w+x] += pixels[i];count += 1}
            }}
            if count>0 {p[y*w+x] /= count}
        }}
        return RemovalLevel(width:w,height:h,pixels:p,holes:m)
    }

    mutating func restore(from coarse:RemovalLevel?,checkCancellation:()throws->Void) throws {
        let count=width*height
        var donors=[Int](),valid=[Bool](repeating:false,count:count)
        // Whole source patches must be intact. Smaller patches handle narrow images/edge strokes.
        var radius=2
        while donors.isEmpty && radius>=0 {
            for y in 0..<height {
                if y % 32 == 0 {try checkCancellation()}
                for x in 0..<width where !holes[y*width+x] && pixels[y*width+x].w>0 {
                var intact=true
                for dy in -radius...radius {for dx in -radius...radius {
                    if holes[at(x+dx,y+dy)] {intact=false}
                }}
                if intact {valid[y*width+x]=true;donors.append(y*width+x)}
            }}
            if donors.isEmpty {radius -= 1}
        }
        guard !donors.isEmpty else {throw SmartRemovalError.noBackground}
        output=pixels;field=Array(0..<count)
        let targets=holes.indices.filter {holes[$0]}
        for i in targets {
            let x=i%width,y=i/width
            var source=donors[random(donors.count)]
            if let coarse {
                let ci=coarse.at(x/2,y/2),s=coarse.field[ci]
                let candidate=at((s%coarse.width)*2+x%2,(s/coarse.width)*2+y%2)
                if valid[candidate] {source=candidate}
                output[i]=coarse.output[ci]
            } else {output[i]=pixels[source]}
            field[i]=source
        }
        // Match at bounded resolution, then propagate source offsets to original-resolution pixels.
        // The last stage still copies full-resolution texture and solves against full-resolution edges.
        if max(width,height)<=512 {
            for pass in 0..<4 {
                try checkCancellation()
                for reverse in [false,true] {
                    for n in targets.indices {
                        if n % 512 == 0 {try checkCancellation()}
                        let i=targets[reverse ? targets.count-1-n : n],x=i%width,y=i/width
                        var best=field[i],score=distance(i,best,radius:radius,limit:.greatestFiniteMagnitude)
                        func consider(_ candidate:Int) {
                            guard valid[candidate] else {return}
                            let d=distance(i,candidate,radius:radius,limit:score)
                            if d<score {score=d;best=candidate}
                        }
                        let step=reverse ? 1 : -1
                        if x+step>=0 && x+step<width {
                            let s=field[i+step];consider(at(s%width-step,s/width))
                        }
                        if y+step>=0 && y+step<height {
                            let s=field[i+step*width];consider(at(s%width,s/width-step))
                        }
                        consider(donors[random(donors.count)])
                        var window=max(width,height)
                        while window>1 {
                            let cx=best%width+random(window*2+1)-window,cy=best/width+random(window*2+1)-window
                            consider(at(cx,cy));window /= 2
                        }
                        field[i]=best
                    }
                }
                // Patch voting reduces seams between independently matched neighborhoods.
                var next=output
                for i in targets {
                    let x=i%width,y=i/width
                    var sum=SIMD4<Float>.zero,weight:Float=0
                    for dy in -radius...radius {for dx in -radius...radius {
                        let cx=x+dx,cy=y+dy
                        guard cx>=0 && cy>=0 && cx<width && cy<height else {continue}
                        let center=cy*width+cx
                        guard holes[center] else {continue}
                        let s=field[center],sample=at(s%width-dx,s/width-dy)
                        sum += pixels[sample];weight += 1
                    }}
                    next[i]=weight>0 ? sum/weight : pixels[field[i]]
                }
                output=next
                if pass==0 && coarse==nil {try solve(targets:targets,iterations:40,texture:false,checkCancellation:checkCancellation)}
            }
        }
        // Reconstruct source-patch gradients with fixed original boundaries. Smooth backgrounds
        // stay smooth instead of turning into cloned color bands; texture survives as gradients.
        try solve(targets:targets,iterations:coarse == nil ? 160 : 60,texture:true,checkCancellation:checkCancellation)
    }

    private func distance(_ target:Int,_ source:Int,radius:Int,limit:Float)->Float {
        let x=target%width,y=target/width,sx=source%width,sy=source/width
        var total:Float=0
        for dy in -radius...radius {for dx in -radius...radius {
            let ti=at(x+dx,y+dy),si=at(sx+dx,sy+dy)
            let d=output[ti]-pixels[si]
            total += (d.x*d.x+d.y*d.y+d.z*d.z+d.w*d.w) * (holes[ti] ? 0.15 : 1)
            if total>limit {return total}
        }}
        return total
    }

    private mutating func solve(targets:[Int],iterations:Int,texture:Bool,checkCancellation:()throws->Void) throws {
        var laplacian=[SIMD4<Float>](repeating:.zero,count:targets.count)
        if texture {
            for (n,i) in targets.enumerated() {
                let s=field[i],x=s%width,y=s/width
                laplacian[n]=pixels[s]*4-pixels[at(x-1,y)]-pixels[at(x+1,y)]-pixels[at(x,y-1)]-pixels[at(x,y+1)]
            }
        }
        for iteration in 0..<iterations {
            if iteration % 4 == 0 {try checkCancellation()}
            // Red-black Gauss-Seidel; no extra full-image buffer for every solver iteration.
            for parity in 0..<2 {
                for (n,i) in targets.enumerated() where ((i%width+i/width)&1)==parity {
                    let x=i%width,y=i/width
                    var sum=laplacian[n],degree:Float=0
                    if x>0 {sum += output[i-1];degree += 1}
                    if x+1<width {sum += output[i+1];degree += 1}
                    if y>0 {sum += output[i-width];degree += 1}
                    if y+1<height {sum += output[i+width];degree += 1}
                    if degree>0 {output[i]=sum/degree}
                }
            }
        }
    }
}
