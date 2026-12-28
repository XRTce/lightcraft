import Foundation
import LightCraftBridge
import Observation

/// One shot on a card: a RAW and the JPEG taken with it are shown and imported as one.
nonisolated struct Shot: Identifiable, Sendable {
    /// Of the file that gives the picture, in the review.
    let id: Int
    let files: [Candidate]

    var name: String { files[0].name }
    var bytes: UInt64 { files.reduce(0) { $0 + $1.bytes } }
    /// `YYYY-MM-DD`, or empty when the file does not say.
    var day: String { String((files[0].captured ?? "").prefix(10)) }
    var isVideo: Bool { files[0].video }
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
    private(set) var sources: [SavedFolder]
    var chosen: Set<Int> = []
    var choices = ImportChoices()
    /// A new album for these photos, instead of the one in `choices`.
    var albumName = ""
    /// Why the import does not start, shown over the sheet.
    var problem: String?
    /// The last import's result in words, until the person has seen it.
    var result: String?
    /// Exposure brackets among the photos of the last import.
    private(set) var brackets: [[UInt64]] = []
    /// Files on their way from another app, Photos or a camera, before they are read.
    private(set) var gathered: (done: Int, total: Int)?
    private var gathering: Task<Void, Never>?
    /// Holds our own copies of the files, removed at the end.
    private var staging: URL?
    var isStaged: Bool { staging != nil }
    private(set) var sourceName = ""

    /// Folders and files from the picker can be read only between start and stop.
    private var opened: [URL] = []
    private var arrived: [URL] = []
    private var generation = 0
    private static let sourcesKey = "importSources"

    init(library: LibraryModel) {
        self.library = library
        let saved = UserDefaults.standard.data(forKey: Self.sourcesKey)
        sources = saved.flatMap { try? JSONDecoder().decode([SavedFolder].self, from: $0) } ?? []
    }

    var isChoosing: Bool { gathered != nil || reading || review != nil }
    var isBusy: Bool { isChoosing || importing }
    var readingTask: BackgroundTask? { library.tasks.first { $0.kind == "scan" } }
    var importTask: BackgroundTask? { library.tasks.first { $0.kind == "import" } }
    var chosenBytes: UInt64 { shots.reduce(0) { chosen.contains($1.id) ? $0 + $1.bytes : $0 } }

    /// Read what `urls` hold and offer it. The new photos are chosen already.
    func open(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        guard !isBusy, let engine = library.engine else {
            library.failure = String(localized: "Another import is still going on. Try again when it has ended.")
            return
        }
        if !isStaged { sourceName = urls[0].hasDirectoryPath ? urls[0].lastPathComponent : "Files" }
        choices = .remembered(for: sourceName)
        generation += 1
        let mine = generation
        reading = true
        opened = urls.filter { $0.startAccessingSecurityScopedResource() }
        if !isStaged { remember(urls) }
        let paths = urls.map { $0.path(percentEncoded: false) }
        await fetch(urls, mine)
        guard mine == generation, reading else { return }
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

    /// Bring what a file provider (iCloud Drive, a server…) has not put on this iPad yet: the engine reads files by path.
    private func fetch(_ urls: [URL], _ mine: Int) async {
        let away = await ProviderFiles.away(in: urls)
        guard !away.isEmpty else { return }
        for (index, file) in away.enumerated() {
            guard mine == generation, reading else { return }
            gathered = (index, away.count)
            // (one that does not come is unreadable in the review)
            try? await ProviderFiles.fetch(file)
        }
        if mine == generation { gathered = nil }
    }

    /// Files opened together in another app arrive one by one.
    func received(_ url: URL) {
        arrived.append(url)
        guard arrived.count == 1 else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            // (opening a photo may have started the app)
            while library.engine == nil, library.openFailure == nil { try? await Task.sleep(for: .milliseconds(100)) }
            let urls = arrived
            arrived = []
            await open(urls)
        }
    }

    func open(_ source: SavedFolder) async {
        do { await open([try source.url()]) } catch { library.failure = text(of: error) }
    }

    /// Let `copy` put files into a folder of ours, then offer what is in it. `copy` tells how many are there and returns
    /// what it could not get, in words. `name`: whose options are used.
    func gather(from name: String, total: Int, _ copy: @escaping (URL, @escaping @MainActor (Int) -> Void) async throws -> [String]) {
        guard !isBusy else {
            library.failure = String(localized: "Another import is still going on. Try again when it has ended.")
            return
        }
        gathered = (0, total)
        gathering = Task {
            var folder: URL?
            do {
                let new = try Staging.make()
                folder = new
                let problems = try await copy(new) { done in self.gathered?.done = done }
                try Task.checkCancellation()
                gathered = nil
                staging = new
                sourceName = name
                await open([new])
                if !problems.isEmpty { problem = problems.prefix(5).joined(separator: "\n") }
            } catch {
                // (closed: another may have begun)
                if !Task.isCancelled { gathered = nil }
                Staging.remove(folder)
                if !(error is CancellationError) { library.failure = text(of: error) }
            }
        }
    }

    /// Leave without importing.
    func close() {
        gathering?.cancel()
        gathered = nil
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
        problem = choices.problem
        guard problem == nil else { return }
        do {
            try URL.documentsDirectory.checkSpace(for: isStaged ? 0 : chosenBytes)
            let backup = try choices.backup?.url()
            if let backup, backup.startAccessingSecurityScopedResource() { opened.append(backup) }
            try backup?.checkSpace(for: chosenBytes)
            choices.remember(for: sourceName)
            let parameters = choices.parameters(
                paths: paths, newAlbum: albumName, staged: isStaged, backup: backup?.path(percentEncoded: false))
            let backupName = choices.backup?.name
            importing = true
            endReview()
            defer {
                importing = false
                stopAccess()
            }
            let summary = try await BackgroundWork.run(
                String(localized: "Importing Photos"), progress: { [self] in importProgress }, cancel: { [self] in cancel(importTask) }
            ) {
                try await engine.importPhotos(.object(parameters), from: review)
            }
            // (a bracket is found by its times and exposures, which the engine has read by now)
            brackets = (try? await engine.bracketSets(summary.imported)) ?? []
            result = summary.message(backup: backupName)
        } catch {
            // (over the sheet while it is there)
            if isChoosing { problem = text(of: error) } else { library.failure = text(of: error) }
        }
    }

    private var importProgress: (part: Double, text: String) {
        guard let task = importTask, task.total > 0 else { return (0, "") }
        return (Double(task.done) / Double(task.total), String(localized: "\(Int(task.done)) of \(Int(task.total))"))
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
        Staging.remove(staging)
        staging = nil
    }

    private func remember(_ urls: [URL]) {
        let folders = urls.filter(\.hasDirectoryPath).compactMap(SavedFolder.init)
        guard !folders.isEmpty else { return }
        let names = Set(folders.map(\.name))
        sources = Array((folders + sources.filter { !names.contains($0.name) }).prefix(5))
        UserDefaults.standard.set(try? JSONEncoder().encode(sources), forKey: Self.sourcesKey)
    }
}

nonisolated extension ImportSummary {
    /// The result in words. Problems name their files, the first few of them. `backup`: where the second copies went.
    func message(backup: String? = nil) -> String {
        let count = imported.count + restored.count
        var lines = [count == 1 ? String(localized: "1 item imported.") : String(localized: "\(count) items imported.")]
        if let backup, backedUp > 0 { 
            lines.append(
                backedUp == 1
                    ? String(localized: "1 second copy is on “\(backup)”, checked against its original.")
                    : String(localized: "\(Int(backedUp)) second copies are on “\(backup)”, checked against the originals."))
        }
        if cancelled { lines.append(String(localized: "Stopped before the end.")) }
        if let stopped { lines.append(stopped) }
        if duplicates > 0 { lines.append(String(localized: "\(Int(duplicates)) were in the library already.")) }
        func list(_ failures: [ImportFailure]) {
            lines += failures.prefix(5).map { "\(URL(filePath: $0.path).lastPathComponent): \($0.reason)" }
        }
        if !failed.isEmpty {
            lines.append(String(localized: "\(failed.count) could not be imported:"))
            list(failed)
        }
        if !noBackup.isEmpty {
            lines.append(String(localized: "\(noBackup.count) were imported, but have no second copy:"))
            list(noBackup)
        }
        // (an original that stays because its second copy failed is told above)
        let named = Set(noBackup.map(\.path))
        let left = kept.filter { !named.contains($0.path) }
        if !left.isEmpty {
            lines.append(String(localized: "\(left.count) were imported, and are still on the source:"))
            list(left)
        } else if !kept.isEmpty {
            lines.append(String(localized: "Their originals were not removed from the source."))
        }
        return lines.joined(separator: "\n")
    }
}
