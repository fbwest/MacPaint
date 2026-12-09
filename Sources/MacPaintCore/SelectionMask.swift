import AppKit

/// A soft selection in document coordinates. Rows, like Raster, start at the top.
public struct SelectionMask {
    public let width: Int
    public let height: Int
    public let values: [UInt8]
    public let bounds: CGRect
    private let grayscaleImage: CGImage

    public init(width: Int, height: Int, values: [UInt8]) {
        precondition(Raster.validSize(width, height) && values.count == width * height)
        self.width = width; self.height = height; self.values = values
        var x0 = width, y0 = height, x1 = -1, y1 = -1
        for y in 0..<height { for x in 0..<width where values[y * width + x] > 0 {
            x0 = min(x0, x); y0 = min(y0, y); x1 = max(x1, x); y1 = max(y1, y)
        } }
        bounds = x1 < x0 ? .null : CGRect(x: x0, y: y0, width: x1-x0+1, height: y1-y0+1)
        grayscaleImage = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8,
            bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
            provider: CGDataProvider(data: Data(values) as CFData)!, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)!
    }

    public init(grayscaleImage: CGImage, width: Int, height: Int) throws {
        guard Raster.validSize(width, height) else { throw RasterError.invalidSize }
        var values = [UInt8](repeating: 0, count: width * height)
        values.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress!, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            context.interpolationQuality = .high
            context.draw(grayscaleImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        self.init(width: width, height: height, values: values)
    }

    public func image() -> CGImage { grayscaleImage }
    public func contains(_ point: CGPoint) -> Bool {
        guard point.x >= 0, point.y >= 0, point.x < CGFloat(width), point.y < CGFloat(height) else { return false }
        return values[Int(point.y) * width + Int(point.x)] > 0
    }

    public func clip(in context: CGContext) {
        // CGContext draws image masks bottom-up, while editing coordinates start at the top.
        context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: 1, y: -1)
        context.clip(to: CGRect(x: 0, y: 0, width: width, height: height), mask: grayscaleImage)
        context.scaleBy(x: 1, y: -1); context.translateBy(x: 0, y: -CGFloat(height))
    }

    public func combining(_ other: SelectionMask, subtract: Bool) -> SelectionMask {
        precondition(width == other.width && height == other.height)
        let combined = zip(values, other.values).map { a, b in
            subtract ? UInt8(Int(a) * (255-Int(b)) / 255) : max(a, b)
        }
        return SelectionMask(width: width, height: height, values: combined)
    }

    /// A bounded-resolution outline is only a display aid; edits always use the full soft mask.
    public func outline() -> CGPath {
        let path = CGMutablePath(), step = max(1, max(width, height) / 640)
        func selected(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && y >= 0 && x < width && y < height && values[y * width + x] >= 128
        }
        guard !bounds.isNull else { return path }
        for y in stride(from: 0, to: height, by: step) { for x in stride(from: 0, to: width, by: step) where selected(x, y) {
            let x1 = min(width, x+step), y1 = min(height, y+step)
            for (outside, a, b) in [
                (!selected(x, y-step), CGPoint(x:x,y:y), CGPoint(x:x1,y:y)),
                (!selected(x, y+step), CGPoint(x:x,y:y1), CGPoint(x:x1,y:y1)),
                (!selected(x-step, y), CGPoint(x:x,y:y), CGPoint(x:x,y:y1)),
                (!selected(x+step, y), CGPoint(x:x1,y:y), CGPoint(x:x1,y:y1))
            ] where outside { path.move(to: a); path.addLine(to: b) }
        } }
        return path
    }
}

public extension Raster {
    /// Connected color selection. Transparent pixels compare by alpha, not hidden RGB values.
    func colorSelection(at point: CGPoint, tolerance: Int) -> SelectionMask? {
        guard point.x >= 0, point.y >= 0, point.x < CGFloat(width), point.y < CGFloat(height) else { return nil }
        let x = Int(point.x), y = Int(point.y), target = pixel(x: x, y: y), tolerance = max(0, min(255, tolerance))
        var values = [UInt8](repeating: 0, count: width * height)
        var queue: [Int32] = [Int32(y * width + x)], cursor = 0
        values[y * width + x] = 1
        while cursor < queue.count {
            let n = Int(queue[cursor]); cursor += 1
            let px = n % width, py = n / width, p = pixel(x: px, y: py)
            guard abs(Int(p.r)-Int(target.r)) <= tolerance, abs(Int(p.g)-Int(target.g)) <= tolerance,
                  abs(Int(p.b)-Int(target.b)) <= tolerance, abs(Int(p.a)-Int(target.a)) <= tolerance else { continue }
            values[n] = 255
            for next in [px > 0 ? n-1 : -1, px+1 < width ? n+1 : -1, py > 0 ? n-width : -1, py+1 < height ? n+width : -1] {
                if next >= 0 && values[next] == 0 { values[next] = 1; queue.append(Int32(next)) }
            }
        }
        for i in values.indices where values[i] == 1 { values[i] = 0 }
        return SelectionMask(width: width, height: height, values: values)
    }
}
