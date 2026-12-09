import AppKit

public struct MacPaintLayer {
    public var id = UUID()
    public var name: String
    public var visible = true
    public var opacity: CGFloat = 1
    public var raster: Raster
    public init(name: String, raster: Raster) { self.name = name; self.raster = raster }
}

public struct MacPaintState {
    public var width, height: Int
    public var layers: [MacPaintLayer]
    public var activeIndex = 0
    public var revision = UUID()
    public init(width: Int = 1152, height: Int = 720, transparent: Bool = false) {
        self.width = width; self.height = height
        layers = [MacPaintLayer(name: L("Фон"), raster: Raster(width: width, height: height, fill: transparent ? .clear : .white))]
    }
    public var rect: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }
    public func composite() -> Raster {
        var image = Raster(width: width, height: height)
        for layer in layers where layer.visible { image.draw(layer.raster, opacity: layer.opacity) }
        return image
    }
    public mutating func crop(to rect: CGRect) {
        let r = rect.integral.intersection(self.rect)
        guard !r.isEmpty else { return }
        layers = layers.map { layer in var l = layer; l.raster = l.raster.cropped(to: r); return l }
        width = Int(r.width); height = Int(r.height)
    }
    public mutating func resize(width w: Int, height h: Int, scale: Bool, smooth: Bool = true) {
        for i in layers.indices {
            if scale { layers[i].raster = layers[i].raster.resized(width: w, height: h, smooth: smooth) }
            else { layers[i].raster = layers[i].raster.cropped(to: CGRect(x: 0, y: 0, width: w, height: h)) }
        }
        width = w; height = h
    }
    public mutating func rotate(clockwise: Bool) {
        for i in layers.indices { layers[i].raster = layers[i].raster.rotated(clockwise: clockwise) }
        swap(&width, &height)
    }
}

private struct StoredLayer: Codable {
    var id: UUID
    var name: String
    var visible: Bool
    var opacity: Double
    var png: Data
}
private struct StoredProject: Codable {
    var format = "MacPaint"
    var version = 1
    var width, height, activeIndex: Int
    var layers: [StoredLayer]
}

public enum ProjectCodec {
    public static let fileExtension = "macpaint"
    public static let supportedExtensions = ["macpaint", "paintmac"]
    public static func encode(_ state: MacPaintState) throws -> Data {
        let stored = try StoredProject(width: state.width, height: state.height, activeIndex: state.activeIndex,
            layers: state.layers.map { try StoredLayer(id: $0.id, name: $0.name, visible: $0.visible,
                opacity: Double($0.opacity), png: $0.raster.encoded(type: "png")) })
        return try JSONEncoder().encode(stored)
    }
    public static func decode(_ data: Data) throws -> MacPaintState {
        let stored = try JSONDecoder().decode(StoredProject.self, from: data)
        guard ["MacPaint", "PaintMac"].contains(stored.format), stored.version == 1, Raster.validSize(stored.width, stored.height),
              !stored.layers.isEmpty, stored.layers.count <= 64,
              stored.width * stored.height * stored.layers.count <= 64_000_000,
              stored.layers.indices.contains(stored.activeIndex) else { throw RasterError.invalidProject }
        var state = MacPaintState(width: stored.width, height: stored.height, transparent: true)
        state.layers = try stored.layers.map { saved in
            guard saved.opacity.isFinite, (0...1).contains(saved.opacity),
                  let rep = NSBitmapImageRep(data: saved.png), let image = rep.cgImage,
                  image.width == stored.width, image.height == stored.height else { throw RasterError.invalidProject }
            var layer = MacPaintLayer(name: saved.name, raster: try Raster(cgImage: image))
            layer.id = saved.id; layer.opacity = saved.opacity; layer.visible = saved.visible
            return layer
        }
        state.activeIndex = stored.activeIndex
        return state
    }
}

public final class MacPaintDocument {
    public var state: MacPaintState
    public var fileURL: URL?
    public var onChange: (() -> Void)?
    private var savedRevision: UUID
    private struct Entry { var state: MacPaintState; var name: String }
    private var past: [Entry] = []
    private var future: [Entry] = []
    private var transaction: Entry?
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public var undoName: String { past.last?.name ?? "" }
    public var redoName: String { future.last?.name ?? "" }
    public var isDirty: Bool { state.revision != savedRevision }
    public init(state: MacPaintState = MacPaintState()) { self.state = state; savedRevision = state.revision }
    public func begin(_ name: String) {
        guard transaction == nil else { return }
        transaction = Entry(state: state, name: name)
    }
    public func commit() {
        guard let entry = transaction else { return }
        past.append(entry); future.removeAll(); transaction = nil; state.revision = UUID()
        trimHistory(); onChange?()
    }
    public func cancel() {
        if let transaction { state = transaction.state; self.transaction = nil; onChange?() }
    }
    public func perform(_ name: String, _ edit: (inout MacPaintState) -> Void) {
        begin(name); edit(&state); commit()
    }
    public func undo() {
        cancel()
        guard let entry = past.popLast() else { return }
        future.append(Entry(state: state, name: entry.name)); state = entry.state; onChange?()
    }
    public func redo() {
        guard let entry = future.popLast() else { return }
        past.append(Entry(state: state, name: entry.name)); state = entry.state; onChange?()
    }
    public func markSaved(url: URL? = nil) {
        if let url { fileURL = url }; savedRevision = state.revision; onChange?()
    }
    public func markRecovered() { state.revision = UUID() }
    public func canAddLayer() -> Bool {
        state.layers.count < 64 && state.width * state.height * (state.layers.count + 1) <= 64_000_000
    }
    public func addLayer(raster: Raster? = nil, name: String? = nil, expandingCanvas: Bool = false) {
        guard canAddLayer() else { return }
        perform("Новый слой") { s in
            if expandingCanvas, let raster {
                let width = max(s.width, raster.width), height = max(s.height, raster.height)
                if (width != s.width || height != s.height) && Raster.validSize(width, height)
                    && width * height * (s.layers.count + 1) <= 64_000_000 {
                    s.resize(width: width, height: height, scale: false)
                }
            }
            var layerRaster = Raster(width: s.width, height: s.height)
            if let raster { layerRaster.draw(raster) }
            s.layers.insert(MacPaintLayer(name: name ?? L("Слой %d",s.layers.count + 1), raster: layerRaster), at: s.activeIndex + 1)
            s.activeIndex += 1
        }
    }
    public func duplicateLayer() {
        guard canAddLayer() else { return }
        perform("Дублировать слой") { s in
            var layer = s.layers[s.activeIndex]; layer.id = UUID(); layer.name += L(" — копия")
            s.layers.insert(layer, at: s.activeIndex+1); s.activeIndex += 1
        }
    }
    public func deleteLayer() {
        perform("Удалить слой") { s in
            if s.layers.count == 1 { s.layers[0].raster = Raster(width: s.width, height: s.height) }
            else { s.layers.remove(at: s.activeIndex); s.activeIndex = min(s.activeIndex, s.layers.count - 1) }
        }
    }
    public func mergeDown() {
        guard state.activeIndex > 0 else { return }
        perform("Объединить слои") { s in
            let i = s.activeIndex, lower = s.layers[i-1], upper = s.layers[i]
            var raster = Raster(width: s.width, height: s.height)
            if lower.visible { raster.draw(lower.raster, opacity: lower.opacity) }
            if upper.visible { raster.draw(upper.raster, opacity: upper.opacity) }
            s.layers[i-1].raster = raster; s.layers[i-1].opacity = 1; s.layers[i-1].visible = true
            s.layers.remove(at: i); s.activeIndex -= 1
        }
    }
    private func trimHistory() {
        var cost = 0
        var keep = 0
        for entry in past.reversed() {
            let size = entry.state.width * entry.state.height * 4 * entry.state.layers.count
            if keep > 0 && cost + size > 256_000_000 { break }
            cost += size; keep += 1
            if keep >= 60 { break }
        }
        if past.count > keep { past.removeFirst(past.count - keep) }
    }
}
