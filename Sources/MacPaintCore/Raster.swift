import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public struct Pixel: Equatable {
    public var r, g, b, a: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }
    public static let clear = Pixel(0, 0, 0, 0)
    public static let white = Pixel(255, 255, 255)
    public var color: NSColor { NSColor(srgbRed: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, alpha: Double(a)/255) }
    public init(color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? .black
        self.init(UInt8((c.redComponent * 255).rounded()), UInt8((c.greenComponent * 255).rounded()),
                  UInt8((c.blueComponent * 255).rounded()), UInt8((c.alphaComponent * 255).rounded()))
    }
}

public enum RasterError: LocalizedError {
    case invalidSize, unreadableImage, encodingFailed, invalidProject
    public var errorDescription: String? {
        switch self {
        case .invalidSize: return L("Недопустимый размер. Максимум 8192 × 8192 и 24 миллиона пикселей.")
        case .unreadableImage: return L("Не удалось прочитать изображение.")
        case .encodingFailed: return L("Не удалось сохранить изображение в выбранном формате.")
        case .invalidProject: return L("Файл проекта повреждён или имеет неподдерживаемый формат.")
        }
    }
}

/// RGBA8 premultiplied sRGB. Rows are stored from the top of the image.
public struct Raster {
    public let width: Int
    public let height: Int
    public var bytes: [UInt8]
    public static func validSize(_ w: Int, _ h: Int) -> Bool {
        w > 0 && h > 0 && w <= 8192 && h <= 8192 && w * h <= 24_000_000
    }
    public init(width: Int, height: Int, fill: Pixel = .clear) {
        precondition(Self.validSize(width, height))
        self.width = width; self.height = height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        if fill != .clear {
            let a = Int(fill.a)
            for i in stride(from: 0, to: bytes.count, by: 4) {
                bytes[i] = UInt8(Int(fill.r) * a / 255); bytes[i+1] = UInt8(Int(fill.g) * a / 255)
                bytes[i+2] = UInt8(Int(fill.b) * a / 255); bytes[i+3] = fill.a
            }
        }
    }
    public init(cgImage: CGImage) throws {
        guard Self.validSize(cgImage.width, cgImage.height) else { throw RasterError.invalidSize }
        self.init(width: cgImage.width, height: cgImage.height)
        let w = cgImage.width, h = cgImage.height
        withContext(flipped: false) { c in c.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    }
    public init(contentsOf url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { throw RasterError.unreadableImage }
        guard Self.validSize(w, h) else { throw RasterError.invalidSize }
        // The thumbnail path applies EXIF orientation without reducing the original resolution.
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: max(w, h)]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw RasterError.unreadableImage }
        try self.init(cgImage: image)
    }
    public init?(pasteboard: NSPasteboard) throws {
        // Finder supplies a file URL alongside an image of the file's icon.
        // Read the original file first, preserving its pixels and EXIF orientation.
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let url = urls.first {
            try self.init(contentsOf: url)
            return
        }
        guard let image = NSImage(pasteboard: pasteboard),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        try self.init(cgImage: cgImage)
    }
    public func image() -> CGImage {
        let data = Data(bytes) as CFData
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
    public func nsImage() -> NSImage { NSImage(cgImage: image(), size: NSSize(width: width, height: height)) }
    public mutating func withContext(flipped: Bool = true, _ draw: (CGContext) -> Void) {
        let w = width, h = height
        bytes.withUnsafeMutableBytes { raw in
            let c = CGContext(data: raw.baseAddress!, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            if flipped { c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1) }
            draw(c)
        }
    }
    public func pixel(x: Int, y: Int) -> Pixel {
        guard x >= 0, y >= 0, x < width, y < height else { return .clear }
        let i = (y * width + x) * 4, a = Int(bytes[i+3])
        guard a > 0 else { return .clear }
        return Pixel(UInt8(min(255, Int(bytes[i])*255/a)), UInt8(min(255, Int(bytes[i+1])*255/a)),
                     UInt8(min(255, Int(bytes[i+2])*255/a)), UInt8(a))
    }
    public mutating func setPixel(x: Int, y: Int, _ color: Pixel) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        let i = (y * width + x) * 4, a = Int(color.a)
        bytes[i] = UInt8(Int(color.r)*a/255); bytes[i+1] = UInt8(Int(color.g)*a/255)
        bytes[i+2] = UInt8(Int(color.b)*a/255); bytes[i+3] = color.a
    }
    public mutating func draw(_ other: Raster, at p: CGPoint = .zero, opacity: CGFloat = 1, blend: CGBlendMode = .normal) {
        let image = other.image()
        withContext { c in
            c.setAlpha(opacity); c.setBlendMode(blend)
            c.translateBy(x: p.x, y: p.y + CGFloat(other.height)); c.scaleBy(x: 1, y: -1)
            c.draw(image, in: CGRect(x: 0, y: 0, width: other.width, height: other.height))
        }
    }
    public mutating func clear(rect: CGRect, mask: CGPath? = nil, selectionMask: SelectionMask? = nil) {
        withContext { c in
            if let mask { c.addPath(mask); c.clip() }
            selectionMask?.clip(in: c)
            c.clear(rect)
        }
    }
    public func cropped(to rect: CGRect, mask: CGPath? = nil, selectionMask: SelectionMask? = nil) -> Raster {
        let r = rect.integral
        var result = Raster(width: max(1, Int(r.width)), height: max(1, Int(r.height)))
        let source = image()
        result.withContext { c in
            c.translateBy(x: -r.minX, y: -r.minY)
            if let mask { c.addPath(mask); c.clip() }
            selectionMask?.clip(in: c)
            c.translateBy(x: 0, y: CGFloat(height)); c.scaleBy(x: 1, y: -1)
            c.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return result
    }
    public func resized(width w: Int, height h: Int, smooth: Bool = true) -> Raster {
        var result = Raster(width: w, height: h)
        let img = image()
        result.withContext(flipped: false) { c in
            c.interpolationQuality = smooth ? .high : .none
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return result
    }
    public func rotated(clockwise: Bool) -> Raster {
        var result = Raster(width: height, height: width)
        for y in 0..<height { for x in 0..<width {
            let sx = (y * width + x) * 4
            let dx = clockwise ? height - 1 - y : y
            let dy = clockwise ? x : width - 1 - x
            let d = (dy * result.width + dx) * 4
            result.bytes[d..<d+4] = bytes[sx..<sx+4]
        } }
        return result
    }
    public func flipped(horizontal: Bool) -> Raster {
        var result = Raster(width: width, height: height)
        for y in 0..<height { for x in 0..<width {
            let s = (y * width + x) * 4
            let d = ((horizontal ? y : height - y - 1) * width + (horizontal ? width - x - 1 : x)) * 4
            result.bytes[d..<d+4] = bytes[s..<s+4]
        } }
        return result
    }
    public func rotated(degrees: Double) -> Raster {
        let a = degrees * .pi / 180
        let w = max(1, Int(ceil(abs(Double(width)*cos(a)) + abs(Double(height)*sin(a)) - 1e-8)))
        let h = max(1, Int(ceil(abs(Double(width)*sin(a)) + abs(Double(height)*cos(a)) - 1e-8)))
        var result = Raster(width: w, height: h)
        let img = image()
        result.withContext { c in
            c.translateBy(x: CGFloat(w)/2, y: CGFloat(h)/2); c.rotate(by: a)
            c.translateBy(x: -CGFloat(width)/2, y: CGFloat(height)/2); c.scaleBy(x: 1, y: -1)
            c.interpolationQuality = .high
            c.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return result
    }
    /// Iterative fill with an explicit visited map, avoiding recursion and stack overflows.
    public mutating func floodFill(x: Int, y: Int, color: Pixel, tolerance: Int = 0, clip: CGRect? = nil, mask: CGPath? = nil, selectionMask: SelectionMask? = nil) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        let target = pixel(x: x, y: y)
        if target == color { return }
        var visited = [UInt8](repeating: 0, count: width * height)
        var queue = [y * width + x]; visited[queue[0]] = 1
        var cursor = 0
        while cursor < queue.count {
            let n = queue[cursor]; cursor += 1
            let px = n % width, py = n / width, point = CGPoint(x: CGFloat(px)+0.5, y: CGFloat(py)+0.5)
            if let clip, !clip.contains(point) { continue }
            if let mask, !mask.contains(point) { continue }
            if let selectionMask, !selectionMask.contains(point) { continue }
            let p = pixel(x: px, y: py)
            guard abs(Int(p.r)-Int(target.r)) <= tolerance, abs(Int(p.g)-Int(target.g)) <= tolerance,
                  abs(Int(p.b)-Int(target.b)) <= tolerance, abs(Int(p.a)-Int(target.a)) <= tolerance else { continue }
            if let selectionMask {
                let coverage = Int(selectionMask.values[n]), inverse = 255-coverage, i = n*4, alpha = Int(color.a)
                for (offset, channel) in [color.r, color.g, color.b].enumerated() {
                    bytes[i+offset] = UInt8((Int(channel)*alpha/255*coverage + Int(bytes[i+offset])*inverse)/255)
                }
                bytes[i+3] = UInt8((alpha*coverage + Int(bytes[i+3])*inverse)/255)
            } else { setPixel(x: px, y: py, color) }
            for next in [px > 0 ? n-1 : -1, px+1 < width ? n+1 : -1, py > 0 ? n-width : -1, py+1 < height ? n+width : -1] {
                if next >= 0 && visited[next] == 0 { visited[next] = 1; queue.append(next) }
            }
        }
    }
    public mutating func colorFilter(_ mode: String) {
        for i in stride(from: 0, to: bytes.count, by: 4) {
            switch mode {
            case "invert":
                bytes[i] = bytes[i+3] - bytes[i]; bytes[i+1] = bytes[i+3] - bytes[i+1]; bytes[i+2] = bytes[i+3] - bytes[i+2]
            case "grayscale":
                let gray = UInt8(min(255, Int(Double(bytes[i])*0.2126 + Double(bytes[i+1])*0.7152 + Double(bytes[i+2])*0.0722)))
                bytes[i] = gray; bytes[i+1] = gray; bytes[i+2] = gray
            default: break
            }
        }
    }
    public func encoded(type: String) throws -> Data {
        let mapping: [String: CFString] = ["png": UTType.png.identifier as CFString, "jpg": UTType.jpeg.identifier as CFString,
            "jpeg": UTType.jpeg.identifier as CFString, "tiff": UTType.tiff.identifier as CFString,
            "tif": UTType.tiff.identifier as CFString, "bmp": UTType.bmp.identifier as CFString,
            "gif": UTType.gif.identifier as CFString, "heic": UTType.heic.identifier as CFString]
        guard let uti = mapping[type.lowercased()] else { throw RasterError.encodingFailed }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, uti, 1, nil) else { throw RasterError.encodingFailed }
        var source = self
        if ["jpg", "jpeg", "bmp", "heic"].contains(type.lowercased()) {
            source = Raster(width: width, height: height, fill: .white); source.draw(self)
        }
        CGImageDestinationAddImage(destination, source.image(), [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw RasterError.encodingFailed }
        return data as Data
    }
}
