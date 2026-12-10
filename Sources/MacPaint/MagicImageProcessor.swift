import AppKit
import Vision
import CoreImage
import CoreVideo
import MacPaintCore

enum MagicSeed {
    case point(CGPoint), box(CGRect), scribble([CGPoint], CGFloat)
}
enum MagicRefinement { case replace, add, subtract }
enum MagicBackground { case transparent, blur(Double), color(Pixel), image(Raster), erase }

struct MagicSourceKey: Equatable {
    let document: ObjectIdentifier
    let revision: UUID
    let layer: UUID
}

enum MagicError: LocalizedError {
    case noSubject, noText, requiresNewSystem, modelDownloading, refinementLimit, invalidMask
    var errorDescription: String? {
        switch self {
        case .noSubject: return L("Не удалось выделить объект. Попробуйте фотографию с хорошо различимым передним планом.")
        case .noText: return L("Текст не найден. Попробуйте более крупное и чёткое изображение.")
        case .requiresNewSystem: return L("Умная рамка и умная кисть доступны в macOS 27 и новее.")
        case .modelDownloading: return L("Модель выделения ещё загружается. Повторите попытку после завершения загрузки.")
        case .refinementLimit: return L("Достигнут предел уточнений. Начните новое выделение обычным щелчком.")
        case .invalidMask: return L("Не удалось создать маску выделения.")
        }
    }
}

/// Keeps Vision requests and its single-image cache off the main thread.
actor MagicImageProcessor {
    private var foregroundKey: MagicSourceKey?
    private var foregroundHandler: VNImageRequestHandler?
    private var foregroundObservation: VNInstanceMaskObservation?
    private struct SelectionSession {
        let key: MagicSourceKey
        var refinements: MagicSelectionRefinements
    }
    private var selectionSession: SelectionSession?
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    static var supportsIterativeSelection: Bool {
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) { return true }
        #endif
        return false
    }

    func foregroundMask(image: CGImage, key: MagicSourceKey, point: CGPoint? = nil) throws -> SelectionMask {
        if foregroundKey != key {
            foregroundKey = nil; foregroundHandler = nil; foregroundObservation = nil
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            let request = VNGenerateForegroundInstanceMaskRequest()
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else { throw MagicError.noSubject }
            foregroundKey = key; foregroundHandler = handler; foregroundObservation = observation
        }
        guard let handler = foregroundHandler, let observation = foregroundObservation else { throw MagicError.noSubject }
        var instances = observation.allInstances
        if let point {
            let buffer = observation.instanceMask
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
            let x = min(width-1, max(0, Int(point.x / CGFloat(image.width) * CGFloat(width))))
            let y = min(height-1, max(0, Int(point.y / CGFloat(image.height) * CGFloat(height))))
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw MagicError.invalidMask }
            let instance = Int(base.load(fromByteOffset: y * CVPixelBufferGetBytesPerRow(buffer) + x, as: UInt8.self))
            guard instance > 0 else { throw MagicError.noSubject }
            instances = IndexSet(integer: instance)
        }
        let buffer = try observation.generateScaledMaskForImage(forInstances: instances, from: handler)
        let maskImage = CIImage(cvPixelBuffer: buffer)
        guard let cg = context.createCGImage(maskImage, from: maskImage.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray()) else { throw MagicError.invalidMask }
        return try SelectionMask(grayscaleImage: cg, width: image.width, height: image.height)
    }

    func selection(image: CGImage, key: MagicSourceKey, seed: MagicSeed, refinement: MagicRefinement, baseMask: SelectionMask? = nil) async throws -> SelectionMask {
        if case let .point(point) = seed, refinement != .replace {
            let session = baseMask.map { SelectionSession(key:key,refinements:MagicSelectionRefinements($0)) }
                ?? selectionSession.flatMap { $0.key == key ? $0 : nil }
            if var current = session {
                let including = refinement == .add
                if let cached = current.refinements.cachedResult(at:point,including:including) {
                    try Task.checkCancellation();selectionSession=current;return cached
                }
                let candidate = try await modelSelection(image:image,key:key,seed:seed)
                let mask = try current.refinements.apply(candidate,at:point,including:including)
                try Task.checkCancellation();selectionSession=current;return mask
            }
        }
        let mask = try await modelSelection(image:image,key:key,seed:seed)
        try Task.checkCancellation()
        selectionSession = SelectionSession(key:key,refinements:MagicSelectionRefinements(mask))
        return mask
    }

    private func modelSelection(image: CGImage, key: MagicSourceKey, seed: MagicSeed) async throws -> SelectionMask {
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            return try await iterativeSelection(image:image,seed:seed)
        }
        #endif
        guard case let .point(point) = seed else { throw MagicError.requiresNewSystem }
        return try foregroundMask(image: image, key: key, point: point)
    }

    func colorSelection(raster: Raster, point: CGPoint, tolerance: Int) throws -> SelectionMask {
        guard let mask = raster.colorSelection(at: point, tolerance: tolerance) else { throw MagicError.noSubject }
        return mask
    }

    func removeDetails(raster: Raster, points: [CGPoint], size: CGFloat, clipping: SelectionMask?) throws -> Raster {
        try Task.checkCancellation()
        let mask=try SelectionMask.removalStroke(width:raster.width,height:raster.height,points:points,size:size,clipping:clipping)
        return try raster.removingDetails(mask:mask,checkCancellation:{try Task.checkCancellation()})
    }

    func background(raster: Raster, key: MagicSourceKey, mask selectedMask: SelectionMask?, effect: MagicBackground) throws -> Raster {
        let mask = try selectedMask ?? foregroundMask(image: raster.image(), key: key)
        return try renderBackground(raster: raster, mask: mask, effect: effect)
    }

    func renderBackground(raster: Raster, mask: SelectionMask, effect: MagicBackground) throws -> Raster {
        let rect = CGRect(x: 0, y: 0, width: raster.width, height: raster.height)
        guard mask.width == raster.width, mask.height == raster.height else { throw MagicError.invalidMask }
        switch effect {
        case .transparent: return raster.cropped(to: rect, selectionMask: mask)
        case .erase:
            var result = raster; result.clear(rect: rect, selectionMask: mask); return result
        default: break
        }
        let original = CIImage(cgImage: raster.image())
        let background: CIImage
        switch effect {
        case let .blur(radius):
            background = original.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius]).cropped(to: rect)
        case let .color(pixel):
            background = CIImage(color: CIColor(color: pixel.color)!).cropped(to: rect)
        case let .image(replacement):
            var fitted = Raster(width: raster.width, height: raster.height)
            let ratio = max(CGFloat(raster.width)/CGFloat(replacement.width), CGFloat(raster.height)/CGFloat(replacement.height))
            let size = CGSize(width: CGFloat(replacement.width)*ratio, height: CGFloat(replacement.height)*ratio)
            fitted.withContext(flipped: false) { c in
                c.interpolationQuality = .high
                c.draw(replacement.image(), in: CGRect(x:(CGFloat(raster.width)-size.width)/2, y:(CGFloat(raster.height)-size.height)/2, width:size.width, height:size.height))
            }
            background = CIImage(cgImage: fitted.image())
        default: throw MagicError.invalidMask
        }
        let output = original.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: background, kCIInputMaskImageKey: CIImage(cgImage: mask.image())
        ])
        guard let image = context.createCGImage(output, from: rect) else { throw MagicError.invalidMask }
        return try Raster(cgImage: image)
    }

    func recognizeText(image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate; request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let supported = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["ru-RU", "en-US"].filter { supported.contains($0) }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let observations = (request.results ?? []).sorted {
            if abs($0.boundingBox.midY - $1.boundingBox.midY) > min($0.boundingBox.height, $1.boundingBox.height)*0.5 {
                return $0.boundingBox.midY > $1.boundingBox.midY
            }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }
        let text = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        guard !text.isEmpty else { throw MagicError.noText }
        return text
    }

    #if compiler(>=6.4)
    @available(macOS 27.0, *)
    private func iterativeSelection(image: CGImage, seed: MagicSeed) async throws -> SelectionMask {
        if case let .scribble(points,size) = seed {
            var mask: SelectionMask?
            // Independent object requests cannot suppress earlier objects along the brush stroke.
            for point in Self.scribblePoints(points,size:size,width:image.width,height:image.height) {
                try Task.checkCancellation()
                if let mask,mask.values[Int(point.y)*image.width+Int(point.x)] >= 128 {continue}
                do {
                    let part=try await iterativeSelection(image:image,seed:.point(point))
                    mask = mask.map {$0.combining(part,subtract:false)} ?? part
                } catch MagicError.noSubject {continue}
            }
            guard let mask else {throw MagicError.noSubject}
            return mask
        }
        let request: GenerateIterativeSegmentationRequest
        switch seed {
        case let .point(point):
            request = GenerateIterativeSegmentationRequest(seedPoint:NormalizedPoint(x:min(1,max(0,point.x/CGFloat(image.width))),y:min(1,max(0,1-point.y/CGFloat(image.height)))))
        case let .box(rect):
            guard !rect.isEmpty else { throw MagicError.noSubject }
            request = GenerateIterativeSegmentationRequest(seedBox:NormalizedRect(x:rect.minX/CGFloat(image.width),y:1-rect.maxY/CGFloat(image.height),width:rect.width/CGFloat(image.width),height:rect.height/CGFloat(image.height)))
        case .scribble: throw MagicError.invalidMask
        }
        request.qualityLevel = .accurate
        switch await request.assetStatus {
        case .ready: break
        case .notReady: try await request.downloadAssets()
        case .downloading: throw MagicError.modelDownloading
        case let .error(error): throw error
        @unknown default: throw MagicError.invalidMask
        }
        try Task.checkCancellation()
        // Vision requires a fresh handler when isolating a different object.
        guard let observation = try await ImageRequestHandler(image).perform(request) else { throw MagicError.noSubject }
        try Task.checkCancellation()
        let mask = try SelectionMask(grayscaleImage: observation.cgImage, width: image.width, height: image.height)
        guard !mask.bounds.isNull else { throw MagicError.noSubject }
        return mask
    }
    #endif

    /// Bounded arc-length samples plus brush-width samples, all in top-left document coordinates.
    static func scribblePoints(_ points: [CGPoint], size: CGFloat, width: Int, height: Int) -> [CGPoint] {
        guard let first=points.first,let last=points.last else {return []}
        var distances=[CGFloat](repeating:0,count:points.count)
        for i in points.indices.dropFirst() {distances[i]=distances[i-1]+hypot(points[i].x-points[i-1].x,points[i].y-points[i-1].y)}
        let length=distances.last ?? 0,count=length>0 ? 9:1
        var samples=[CGPoint](),segment=1
        for i in 0..<count {
            let distance=length*CGFloat(i)/CGFloat(max(1,count-1))
            while segment<points.count-1 && distances[segment]<distance {segment+=1}
            if segment<points.count,distances[segment]>distances[segment-1] {
                let t=(distance-distances[segment-1])/(distances[segment]-distances[segment-1])
                samples.append(CGPoint(x:points[segment-1].x+(points[segment].x-points[segment-1].x)*t,y:points[segment-1].y+(points[segment].y-points[segment-1].y)*t))
            } else {samples.append(first)}
        }
        let middleIndex=samples.count/2,middle=samples[middleIndex],radius=max(0,size/2)
        let before=samples[max(0,middleIndex-1)],after=samples[min(samples.count-1,middleIndex+1)]
        let dx=after.x-before.x,dy=after.y-before.y,n=hypot(dx,dy),tx=n>0 ? dx/n:1,ty=n>0 ? dy/n:0
        samples += [CGPoint(x:middle.x-ty*radius,y:middle.y+tx*radius),CGPoint(x:middle.x+ty*radius,y:middle.y-tx*radius),CGPoint(x:first.x-tx*radius,y:first.y-ty*radius),CGPoint(x:last.x+tx*radius,y:last.y+ty*radius)]
        var result=[CGPoint]()
        for point in samples {
            let p=CGPoint(x:min(CGFloat(width-1),max(0,floor(point.x))),y:min(CGFloat(height-1),max(0,floor(point.y))))
            if !result.contains(p) {result.append(p)}
        }
        return result
    }
}
