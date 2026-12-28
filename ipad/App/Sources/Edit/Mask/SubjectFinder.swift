import CoreGraphics
import Foundation
import LightCraftBridge
import Vision

/// Finds what stands out in a photo with the system's own recognition, on the iPad, and hands it to the engine as a stored
/// segmentation, which it renders at any size.
nonisolated enum SubjectFinder {
    private static let side = 512

    /// `point`: of the picture; the object there, or `nil`: all that stands out.
    @concurrent static func find(_ picture: CGImage, _ map: PhotoMap, at point: Position?) async throws -> JSON? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: picture)
        try handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty else { return nil }
        var instances = found.allInstances
        if let point {
            let label = Int(Grid<UInt8>(found.instanceMask)?.at(point) ?? 0)
            guard label > 0, instances.contains(label) else { return nil }
            instances = [label]
        }
        let mask = try found.generateScaledMaskForImage(forInstances: instances, from: handler)
        guard let grid = Grid<Float32>(mask) else { return nil }
        return try stored(grid, map)
    }

    /// The engine's form: logits in eighths over the photo stretched to a square, deflated (`SegMask`).
    private static func stored(_ grid: Grid<Float32>, _ map: PhotoMap) throws -> JSON {
        let steps = (0..<side).map { (Double($0) + 0.5) / Double(side) }
        // (the picture has the lens corrected, the photo under the mask has not)
        let places = map.fromPhoto(space: .mask, points: steps.flatMap { y in steps.map { Position(x: $0, y: y) } })
        let logits = Data(
            places.map { place in
                let coverage = Double(place.flatMap { grid.at($0) } ?? 0).clamped(to: 1e-7...1 - 1e-7)
                return UInt8(bitPattern: Int8((log(coverage / (1 - coverage)) * 8).rounded().clamped(to: -127...127)))
            })
        // (Apple's `zlib` is a bare deflate stream)
        let packed = try (logits as NSData).compressed(using: .zlib) as Data
        return ["side": JSON(side), "data": JSON(packed.base64EncodedString())]
    }

    /// A one-channel picture, copied out of its buffer.
    private struct Grid<Value> {
        let width: Int, height: Int
        let values: [Value]

        init?(_ buffer: CVPixelBuffer) {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
            let (w, h, stride) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), CVPixelBufferGetBytesPerRow(buffer))
            guard w > 0, h > 0, stride >= w * MemoryLayout<Value>.size else { return nil }
            (width, height) = (w, h)
            values = (0..<h).flatMap { row in
                UnsafeBufferPointer(start: (base + row * stride).assumingMemoryBound(to: Value.self), count: w)
            }
        }

        func at(_ p: Position) -> Value? {
            guard p.x >= 0, p.y >= 0, p.x <= 1, p.y <= 1 else { return nil }
            return values[min(height - 1, Int(p.y * Double(height))) * width + min(width - 1, Int(p.x * Double(width)))]
        }
    }
}
