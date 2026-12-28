import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Pictures and clips taken from a video, by the system. The original is only read.
nonisolated enum VideoFrames {
    static func image(of file: URL, at time: CMTime = .zero, longEdge: Int? = nil) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        if let longEdge {
            generator.maximumSize = CGSize(width: longEdge, height: longEdge)
        } else {
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
        }
        return try await generator.image(at: time).image
    }

    /// The frame at `time` as a HEIC in a folder of its own, dated when it was filmed.
    static func saveFrame(of file: URL, at time: CMTime, name: String) async throws -> URL {
        let image = try await image(of: file, at: time)
        let to = try temporary(name, "heic")
        guard let target = CGImageDestinationCreateWithURL(to as CFURL, UTType.heic.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        var exif: [CFString: Any] = [:]
        if let start = try? await AVURLAsset(url: file).load(.creationDate)?.load(.dateValue) {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyy:MM:dd HH:mm:ss"
            exif[kCGImagePropertyExifDateTimeOriginal] = format.string(from: start.addingTimeInterval(time.seconds))
        }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.95, kCGImagePropertyExifDictionary: exif] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
        return to
    }

    /// The part `range` as a new clip, without compressing it again.
    static func saveClip(of file: URL, range: CMTimeRange, name: String) async throws -> URL {
        let asset = AVURLAsset(url: file)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileReadUnsupportedScheme) }
        session.timeRange = range
        let to = try temporary(name, "mov")
        try await session.export(to: to, as: .mov)
        return to
    }

    private static func temporary(_ name: String, _ type: String) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: name).appendingPathExtension(type)
    }
}
