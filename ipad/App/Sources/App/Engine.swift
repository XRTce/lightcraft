import CoreGraphics
import Foundation
import LightCraftBridge

/// The app's only way to the Rust engine. `Core` calls block, so they run on queues of their own, never on the
/// main actor or Swift's cooperative pool.
nonisolated final class Engine: Sendable {
    private let core: Core
    /// Serial: commands apply in the order the UI issued them.
    private let commands = DispatchQueue(label: "engine.commands", qos: .userInitiated)
    private let loupes = DispatchQueue(label: "engine.loupe", qos: .userInteractive)
    private let thumbnails = OperationQueue()

    private init(core: Core) {
        self.core = core
        thumbnails.maxConcurrentOperationCount = 3
        thumbnails.qualityOfService = .utility
    }

    /// `-demo` (UI tests, previews) opens the generated in-memory library instead of the person's own.
    static func open() async throws -> Engine {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                done.resume(with: Result {
                    if ProcessInfo.processInfo.arguments.contains("-demo") { return Engine(core: Core.demo()) }
                    let folder = URL.documentsDirectory.appending(path: "LightCraft Library")
                    return Engine(core: try Core.open(dir: folder.path(percentEncoded: false)))
                })
            }
        }
    }

    /// Run an engine command (docs/control-protocol.md) and return its JSON result.
    @discardableResult
    func execute(_ command: String, _ params: some Encodable & Sendable = [String: String]()) async throws -> Data {
        let json = String(decoding: try JSONEncoder().encode(params), as: UTF8.self)
        return try await on(commands) { [core] in Data(try core.execute(command: command, params: json).utf8) }
    }

    func grid() async throws -> [GridPhoto] {
        try await on(commands) { [core] in core.grid() }
    }

    func thumbnail(_ id: UInt64, longEdge: Int) async throws -> CGImage {
        try await withCheckedThrowingContinuation { done in
            thumbnails.addOperation { [core] in
                done.resume(with: Result { try core.thumbnail(id: id, longEdge: UInt32(longEdge)).cgImage() })
            }
        }
    }

    func loupe(_ id: UInt64, fitting size: CGSize, draft: Bool) async throws -> CGImage {
        try await on(loupes) { [core] in
            try core.loupe(id: id, maxWidth: UInt32(size.width), maxHeight: UInt32(size.height), draft: draft).cgImage()
        }
    }

    private func on<T: Sendable>(_ queue: DispatchQueue, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in
            queue.async { done.resume(with: Result(catching: work)) }
        }
    }
}

nonisolated extension Pixels {
    func cgImage() throws -> CGImage {
        guard
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let provider = CGDataProvider(data: rgba as CFData),
            let image = CGImage(
                width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Int(width) * 4,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw CoreError.Render(message: "the engine returned an empty image") }
        return image
    }
}
