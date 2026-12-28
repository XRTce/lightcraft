import Foundation
import LightCraftBridge
import Observation

/// The parameters of the engine's `library.import` that the app uses.
nonisolated struct ImportOptions: Encodable, Sendable {
    let paths: [String]
    /// The app's library folder keeps a verified copy; the card is never written to.
    var mode = "copy"
    var albumName: String?
}

/// One shot on a card: a RAW and the JPEG taken with it are shown and imported as one.
nonisolated struct Shot: Identifiable, Sendable {
    /// Of the file that gives the picture, in the review.
    let id: Int
    let files: [Candidate]

    var name: String { files[0].name }
    var bytes: UInt64 { files.reduce(0) { $0 + $1.bytes } }
    /// `YYYY-MM-DD`, or empty when the file does not say.
    var day: String { String((files[0].captured ?? "").prefix(10)) }
    var isRawAndJPEG: Bool { files.count > 1 }
    /// Some of its files are not in the library.
    var isNew: Bool { files.contains { $0.state == .new } }
    var problem: String? {
        for case .unreadable(let reason) in files.map(\.state) { return reason }
        return nil
    }

    static func group(_ candidates: [Candidate]) -> [Shot] {
        var order: [String] = []
        var groups: [String: [(Int, Candidate)]] = [:]
        for (index, candidate) in candidates.enumerated() {
            // (only photos: a video named like a photo is not the same shot)
            let stem = URL(filePath: candidate.path).deletingPathExtension().path(percentEncoded: false)
            let key = candidate.video ? candidate.path : stem
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append((index, candidate))
        }
        return order.compactMap { groups[$0] }.flatMap { files -> [Shot] in
            // Two files of the same kind are two photos, whatever they are called.
            let raws = files.filter { $0.1.raw }
            guard files.count == 2, raws.count == 1 else { return files.map { Shot(id: $0.0, files: [$0.1]) } }
            let ordered = raws + files.filter { !$0.1.raw }
            return [Shot(id: ordered[0].0, files: ordered.map(\.1))]
        }
    }
}

/// A folder photos were imported from before, one tap away while its card or drive is connected.
nonisolated struct ImportSource: Codable, Identifiable, Sendable {
    let name: String
    let bookmark: Data
    var id: Data { bookmark }
}

/// Importing, from choosing a source to the result. One at a time; it goes on when its sheet or window closes.
@Observable
final class ImportModel {
    private let library: LibraryModel
    /// Reading the source, and then choosing from it, in the sheet.
    private(set) var reading = false
    private(set) var review: ImportReview?
    private(set) var shots: [Shot] = []
    private(set) var incomplete = false
    private(set) var importing = false
    private(set) var sources: [ImportSource]
    var chosen: Set<Int> = []
    var albumName = ""
    /// Why the chosen photos do not fit, shown over the sheet.
    var spaceProblem: String?
    /// The last import's result, until the person has seen it.
    var result: ImportSummary?

    /// Folders and files from the picker can be read only between start and stop.
    private var opened: [URL] = []
    private var generation = 0
    private static let sourcesKey = "importSources"

    init(library: LibraryModel) {
        self.library = library
        let saved = UserDefaults.standard.data(forKey: Self.sourcesKey)
        sources = saved.flatMap { try? JSONDecoder().decode([ImportSource].self, from: $0) } ?? []
    }

    var isChoosing: Bool { reading || review != nil }
    var isBusy: Bool { isChoosing || importing }
    var readingTask: BackgroundTask? { library.tasks.first { $0.kind == "scan" } }
    var importTask: BackgroundTask? { library.tasks.first { $0.kind == "import" } }
    var chosenBytes: UInt64 { shots.reduce(0) { chosen.contains($1.id) ? $0 + $1.bytes : $0 } }

    /// Read what `urls` hold and offer it. The new photos are chosen already.
    func open(_ urls: [URL]) async {
        guard !isBusy, let engine = library.engine else { return }
        generation += 1
        let mine = generation
        reading = true
        opened = urls.filter { $0.startAccessingSecurityScopedResource() }
        remember(urls)
        let paths = urls.map { $0.path(percentEncoded: false) }
        do {
            let review = try await engine.reviewImport(paths)
            let shots = Shot.group(review.candidates())
            // (closed meanwhile)
            guard mine == generation, reading else { return }
            self.review = review
            self.shots = shots
            incomplete = review.incomplete()
            chosen = Set(shots.filter(\.isNew).map(\.id))
            reading = false
        } catch {
            guard mine == generation else { return }
            close()
            library.failure = text(of: error)
        }
    }

    func open(_ source: ImportSource) async {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: source.bookmark, bookmarkDataIsStale: &stale) else {
            library.failure = String(localized: "“\(source.name)” isn't connected. Connect it, or choose it again.")
            return
        }
        await open([url])
    }

    /// Leave without importing.
    func close() {
        guard isChoosing else { return }
        if reading { cancel(readingTask) }
        endReview()
        stopAccess()
    }

    func startImport() async {
        guard let engine = library.engine, let review, !importing else { return }
        let picked = shots.filter { chosen.contains($0.id) }
        let paths = picked.flatMap(\.files).filter { $0.state == .new }.map(\.path)
        guard !paths.isEmpty else { return }
        if let free = freeSpace(), free < Int64(clamping: chosenBytes) {
            spaceProblem = String(localized: "These photos need \(size(chosenBytes)), but only \(size(UInt64(max(free, 0)))) are free on this iPad.")
            return
        }
        let name = albumName.trimmingCharacters(in: .whitespacesAndNewlines)
        importing = true
        endReview()
        do {
            result = try await engine.importPhotos(ImportOptions(paths: paths, albumName: name.isEmpty ? nil : name), from: review)
        } catch {
            library.failure = text(of: error)
        }
        importing = false
        stopAccess()
    }

    func cancel(_ task: BackgroundTask?) {
        guard let task, let engine = library.engine else { return }
        Task { await library.report { try await engine.cancelTask(task.id) } }
    }

    private func endReview() {
        reading = false
        review = nil
        shots = []
        chosen = []
        albumName = ""
        incomplete = false
    }

    private func stopAccess() {
        opened.forEach { $0.stopAccessingSecurityScopedResource() }
        opened = []
    }

    /// Room for what the person asked for, purging caches of other apps if needed.
    private func freeSpace() -> Int64? {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    private func size(_ bytes: UInt64) -> String { Int64(clamping: bytes).formatted(.byteCount(style: .file)) }

    private func remember(_ urls: [URL]) {
        let folders = urls.filter(\.hasDirectoryPath).compactMap { url in
            (try? url.bookmarkData()).map { ImportSource(name: url.lastPathComponent, bookmark: $0) }
        }
        guard !folders.isEmpty else { return }
        let names = Set(folders.map(\.name))
        sources = Array((folders + sources.filter { !names.contains($0.name) }).prefix(5))
        UserDefaults.standard.set(try? JSONEncoder().encode(sources), forKey: Self.sourcesKey)
    }
}
