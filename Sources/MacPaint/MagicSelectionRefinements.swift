import AppKit
import MacPaintCore

/// Keeps reversible changes relative to the original soft mask, never to a previously eroded result.
struct MagicSelectionRefinements {
    private struct Edit {
        let point: CGPoint
        let including: Bool
        let coverage: [UInt8]
        var active = true
    }
    let original: SelectionMask
    private(set) var result: SelectionMask
    private var edits = [Edit]()

    init(_ mask: SelectionMask) { original = mask; result = mask }

    /// Repeated clicks are no-ops; opposite clicks restore the cached region exactly.
    mutating func cachedResult(at point: CGPoint, including: Bool) -> SelectionMask? {
        let index = pixelIndex(point)
        if (result.values[index] >= 128) == including { return result }
        let baseline = original.values[index] >= 128
        let required = baseline ? Int(original.values[index])-127 : 128-Int(original.values[index])
        let radius = max(2, CGFloat(min(original.width, original.height)) / 512)
        let matches = edits.indices.filter { i in
            edits[i].including != baseline &&
            (Int(edits[i].coverage[index]) >= required || hypot(edits[i].point.x-point.x, edits[i].point.y-point.y) <= radius)
        }
        guard !matches.isEmpty else { return baseline == including ? result : nil }
        for i in matches { edits[i].active = baseline != including }
        result = composed()
        return result
    }

    mutating func apply(_ mask: SelectionMask, at point: CGPoint, including: Bool) throws -> SelectionMask {
        precondition(mask.width == original.width && mask.height == original.height)
        // A bounded cache retains full soft edges without keeping another CGImage for every edit.
        let limit = max(1, min(13, 64_000_000 / original.values.count))
        var updatedEdits = edits
        if updatedEdits.count >= limit { updatedEdits.removeAll { !$0.active } }
        guard updatedEdits.count < limit else { throw MagicError.refinementLimit }
        // The same object inferred from another seed can differ by a few edge pixels.
        // Remove its original matte as a whole instead of leaving a faint transparent fringe.
        var sameObject = false
        if !including {
            var intersection=0,union=0
            for (base,candidate) in zip(original.values,mask.values) {
                if base>=128 || candidate>=128 {union+=1}
                if base>=128 && candidate>=128 {intersection+=1}
            }
            sameObject = union>0 && intersection*100>=union*98
        }
        let coverage = zip(original.values, mask.values).map { base, candidate -> UInt8 in
            if including { return UInt8(max(0, Int(candidate)-Int(base))) }
            if sameObject { return base }
            return min(base, candidate)
        }
        guard coverage.contains(where: { $0 > 0 }) else { throw MagicError.noSubject }
        updatedEdits.append(Edit(point:point,including:including,coverage:coverage))
        let updated = composed(updatedEdits)
        guard (updated.values[pixelIndex(point)] >= 128) == including else { throw MagicError.noSubject }
        edits = updatedEdits
        result = updated
        return result
    }

    private func pixelIndex(_ point: CGPoint) -> Int {
        min(original.height-1,max(0,Int(point.y))) * original.width + min(original.width-1,max(0,Int(point.x)))
    }

    private func composed(_ changes: [Edit]? = nil) -> SelectionMask {
        let changes = changes ?? edits
        var values = original.values
        for i in values.indices {
            var included: UInt8 = 0, excluded: UInt8 = 0
            for edit in changes where edit.active {
                if edit.including { included = max(included, edit.coverage[i]) }
                else { excluded = max(excluded, edit.coverage[i]) }
            }
            values[i] = UInt8(max(0,min(255,Int(original.values[i])+Int(included)-Int(excluded))))
        }
        return SelectionMask(width:original.width,height:original.height,values:values)
    }
}
