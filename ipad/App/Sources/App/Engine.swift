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
    /// Reading and importing a card takes minutes; everything else goes on meanwhile.
    private let imports = DispatchQueue(label: "engine.import", qos: .userInitiated)
    /// What commands and background work change, merged while the main actor is busy. One reader: ``LibraryModel``.
    let events: AsyncStream<EngineEvent>

    private init(core: Core) {
        self.core = core
        let (events, continuation) = AsyncStream.makeStream(of: EngineEvent.self)
        self.events = events
        core.listen(listener: Listener(events: continuation))
        thumbnails.maxConcurrentOperationCount = 3
        thumbnails.qualityOfService = .utility
    }

    /// The person's library, visible in Files. `nil` with `-demo` (UI tests, previews): a generated library in memory,
    /// which photos cannot be copied into.
    static var libraryFolder: URL? {
        ProcessInfo.processInfo.arguments.contains("-demo") ? nil : URL.documentsDirectory.appending(path: "LightCraft Library")
    }

    static func open(_ folder: URL? = libraryFolder) async throws -> Engine {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                done.resume(with: Result {
                    guard let folder else { return Engine(core: Core.demo()) }
                    return Engine(core: try Core.open(dir: folder.path(percentEncoded: false)))
                })
            }
        }
    }

    /// Run an engine command and return its JSON result.
    @discardableResult
    func run(_ command: some EngineCommand) async throws -> Data {
        let id = command.id
        let json = String(decoding: try JSONEncoder().encode(command), as: UTF8.self)
        return try await on(commands) { [core] in Data(try core.execute(command: id, params: json).utf8) }
    }

    func setControl(_ id: String, to value: Double) async throws {
        try await on(commands) { [core] in try core.setControl(id: id, value: value) }
    }

    func resetControl(_ id: String) async throws {
        try await on(commands) { [core] in try core.resetControl(id: id) }
    }

    /// The active photo's develop panel.
    func develop() async throws -> Develop? {
        try await on(commands) { [core] in core.develop() }
    }

    func history() async throws -> EditHistory {
        try await on(commands) { [core] in core.history() }
    }

    func tasks() async throws -> [BackgroundTask] {
        try await on(commands) { [core] in core.tasks() }
    }

    func cancelTask(_ id: UInt64) async throws {
        try await on(commands) { [core] in _ = core.cancelTask(id: id) }
    }

    /// Returns once every change is on disk.
    func saveAll() async throws {
        try await on(commands) { [core] in try core.saveAll() }
    }

    /// Empty the caches.
    func freeMemory() async throws {
        try await on(commands) { [core] in core.freeMemory() }
    }

    /// What opening the library had to repair, each told once.
    func notices() async throws -> [String] {
        try await on(commands) { [core] in core.notices() }
    }

    func pauseThumbnails(_ paused: Bool) { thumbnails.isSuspended = paused }

    /// Keep background work going. `true`: something is running, call again soon.
    func tick(_ pace: Pace) async throws -> Bool {
        try await on(commands) { [core] in try core.tick(pace: pace) }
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

    /// What importing `paths` would add. Cancel it through its task.
    func reviewImport(_ paths: [String]) async throws -> ImportReview {
        try await on(imports) { [core] in try core.reviewImport(paths: paths) }
    }

    func candidateThumbnail(_ review: ImportReview, _ index: Int, longEdge: Int) async throws -> CGImage {
        try await withCheckedThrowingContinuation { done in
            thumbnails.addOperation { [core] in
                done.resume(with: Result {
                    try core.candidateThumbnail(review: review, index: UInt32(index), longEdge: UInt32(longEdge)).cgImage()
                })
            }
        }
    }

    /// Returns when the last file is done; photos join the grid as they arrive. Cancel it through its task.
    func importPhotos(_ options: ImportOptions, from review: ImportReview) async throws -> ImportSummary {
        let json = String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
        return try await on(imports) { [core] in try core.importPhotos(params: json, review: review) }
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

nonisolated enum EngineEvent: Sendable {
    case changed(Changes)
    /// A background task began, ended or queued.
    case activity
}

/// Called on the engine's threads, some while it is locked: only pass the event on.
private nonisolated final class Listener: ChangeListener {
    private let events: AsyncStream<EngineEvent>.Continuation

    init(events: AsyncStream<EngineEvent>.Continuation) { self.events = events }
    deinit { events.finish() }

    func changed(changes: Changes) { events.yield(.changed(changes)) }
    func activityChanged() { events.yield(.activity) }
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
