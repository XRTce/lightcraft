import CoreImage
import LightCraftBridge
import Vision

/// Finds the subject or the people of a photo with the system's own models: nothing to download, nothing leaves the iPad.
nonisolated enum FindSubject {
    struct NothingFound: LocalizedError {
        let kind: FoundKind
        var errorDescription: String? {
            kind == .people ? String(localized: "No people were found in this photo.") : String(localized: "No clear subject was found in this photo.")
        }
    }

    /// What is selected of `image`, soft at the edges.
    static func coverage(of image: CGImage, _ kind: FoundKind) async throws -> Coverage {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try find(image, kind) }) }
        }
    }

    private static func find(_ image: CGImage, _ kind: FoundKind) throws -> Coverage {
        let handler = VNImageRequestHandler(cgImage: image)
        if kind == .people {
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .accurate
            request.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try handler.perform([request])
            guard let mask = request.results?.first?.pixelBuffer else { throw NothingFound(kind: kind) }
            return try read(CIImage(cvPixelBuffer: mask), kind)
        }
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty else { throw NothingFound(kind: kind) }
        return try read(CIImage(cvPixelBuffer: try found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler)), kind)
    }

    private static func read(_ mask: CIImage, _ kind: FoundKind) throws -> Coverage {
        let width = Int(mask.extent.width), height = Int(mask.extent.height)
        var values = Data(count: width * height)
        // (a mask is numbers, not colours: no colour management)
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        values.withUnsafeMutableBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            context.render(mask, toBitmap: start, rowBytes: width, bounds: mask.extent, format: .R8, colorSpace: nil)
        }
        guard values.contains(where: { $0 > 127 }) else { throw NothingFound(kind: kind) }
        return Coverage(width: UInt32(width), height: UInt32(height), values: values)
    }
}
