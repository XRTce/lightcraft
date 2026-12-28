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
    private let exports = DispatchQueue(label: "engine.export", qos: .userInitiated)
    private let merges = DispatchQueue(label: "engine.merge", qos: .userInitiated)
    private let imports = DispatchQueue(label: "engine.import", qos: .userInitiated)
    /// Previews of exports and pages, and slides.
    private let output = DispatchQueue(label: "engine.output", qos: .userInitiated)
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
    func run(_ call: Call) async throws -> Data {
        let json = String(decoding: try JSONEncoder().encode(call.parameters), as: UTF8.self)
        return try await on(commands) { [core] in Data(try core.execute(command: call.id, params: json).utf8) }
    }

    /// Run an engine command and decode its result.
    func ask<T: Decodable & Sendable>(_ call: Call, as type: T.Type = T.self) async throws -> T {
        try JSONDecoder().decode(type, from: try await run(call))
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
    /// `options` are `library.import`'s.
    func importPhotos(_ options: JSON, from review: ImportReview) async throws -> ImportSummary {
        let json = String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
        return try await on(imports) { [core] in try core.importPhotos(params: json, review: review) }
    }

    /// The editor's picture of a photo, in Display P3.
    func view(_ request: ViewRequest) async throws -> (image: CGImage, histogram: [Float]) {
        try await on(loupes) { [core] in
            let view = try core.view(request: request)
            return (try view.pixels.cgImage(space: CGColorSpace.displayP3), view.histogram)
        }
    }

    /// Where points of a photo's picture are on the photo, as its crop and geometry are now.
    func photoMap(_ photo: UInt64, cropped: Bool) async throws -> PhotoMap {
        try await on(commands) { [core] in try core.photoMap(photo: photo, cropped: cropped) }
    }

    /// Returns when the last file is written. `options` are `app.export`'s (docs/control-protocol.md) without a target.
    /// Cancel it through its task.
    func export(_ photos: [UInt64], options: JSON, to folder: URL) async throws -> ExportSummary {
        let json = String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
        let path = folder.path(percentEncoded: false)
        return try await on(exports) { [core] in try core.exportPhotos(ids: photos, params: json, folder: path) }
    }

    /// Merge photos into a new one and select it. Cancel it through its task.
    func merge(_ call: Call, photos: [UInt64], availableMemory: UInt64) async throws -> UInt64 {
        let json = String(decoding: try JSONEncoder().encode(call.parameters), as: UTF8.self)
        return try await on(merges) { [core] in
            try core.mergePhotos(command: call.id, ids: photos, params: json, availableMemory: availableMemory)
        }
    }

    func mergePreview(_ call: Call, photos: [UInt64]) async throws -> CGImage {
        let json = String(decoding: try JSONEncoder().encode(call.parameters), as: UTF8.self)
        return try await on(merges) { [core] in try core.mergePreview(command: call.id, ids: photos, params: json).cgImage() }
    }

    /// The first photo as `options` would export it, small, and how large all files will be.
    func exportSample(_ photos: [UInt64], options: JSON) async throws -> ExportSample {
        let json = String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
        return try await on(output) { [core] in try core.exportSample(ids: photos, params: json) }
    }

    func bracketSets(_ photos: [UInt64]) async throws -> [[UInt64]] {
        try await on(commands) { [core] in core.bracketSets(ids: photos) }
    }

    /// A PDF of `photos` as the print settings lay them out. `preview`: the first page only, coarse.
    func printPDF(_ photos: [UInt64], to file: URL, preview: Bool) async throws {
        let path = file.path(percentEncoded: false)
        try await on(output) { [core] in try core.printPdf(ids: photos, path: path, preview: preview) }
    }

    /// `options` are `export.contactSheet`'s, without photos and path.
    func contactSheetPDF(_ photos: [UInt64], options: JSON, to file: URL) async throws {
        let json = String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
        let path = file.path(percentEncoded: false)
        try await on(output) { [core] in try core.contactSheetPdf(ids: photos, params: json, path: path) }
    }

    func slide(_ photo: UInt64, width: Int, height: Int) async throws -> CGImage {
        try await on(output) { [core] in try core.slide(id: photo, width: UInt32(width), height: UInt32(height)).cgImage() }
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
    func cgImage(space name: CFString = CGColorSpace.sRGB) throws -> CGImage {
        guard
            let space = CGColorSpace(name: name),
            let provider = CGDataProvider(data: rgba as CFData),
            let image = CGImage(
                width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Int(width) * 4,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw CoreError.Render(message: "the engine returned an empty image") }
        return image
    }
}
