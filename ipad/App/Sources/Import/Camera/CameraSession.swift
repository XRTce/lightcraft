import Foundation
import Observation

/// A photo or video on a camera.
nonisolated struct CameraFile: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    /// On the camera.
    let folder: String
    let bytes: UInt64
    let taken: Date?
}

/// A connected camera. The app's is ``USBCamera``; tests have their own.
protocol Camera: AnyObject {
    var name: String { get }
    /// Connect and read what is on it.
    func open() async throws -> [CameraFile]
    func thumbnail(_ file: CameraFile) async -> Data?
    /// Throws when the camera is unplugged meanwhile.
    func download(_ file: CameraFile, into folder: URL) async throws
    func close()
}

protocol CameraFinder: AnyObject {
    /// Look for cameras until ``stop()``. `false`: the person does not allow it.
    func start(_ found: @escaping (any Camera) -> Void, _ lost: @escaping (any Camera) -> Void) async -> Bool
    func stop()
}

/// From looking for a camera to its files.
@Observable
final class CameraSession {
    enum State: Equatable {
        case looking, denied
        case opening(String)
        case choosing
        /// In words. Goes on when a camera is connected.
        case failed(String)
    }

    private(set) var state = State.looking
    private(set) var files: [CameraFile] = []
    private(set) var camera: (any Camera)?
    var chosen: Set<Int> = []
    private let finder: any CameraFinder

    init(finder: any CameraFinder) { self.finder = finder }

    func start() async {
        state = .looking
        let allowed = await finder.start { [weak self] in self?.found($0) } _: { [weak self] in self?.lost($0) }
        if !allowed { state = .denied }
    }

    /// The camera stays connected while a download runs.
    func stop() {
        finder.stop()
        camera?.close()
        camera = nil
    }

    private func found(_ camera: any Camera) {
        guard self.camera == nil else { return }
        self.camera = camera
        state = .opening(camera.name)
        Task {
            do {
                let files = try await camera.open()
                guard self.camera === camera else { return }
                self.files = files
                chosen = Set(files.map(\.id))
                state = .choosing
            } catch {
                guard self.camera === camera else { return }
                self.camera = nil
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func lost(_ camera: any Camera) {
        guard self.camera === camera else { return }
        self.camera = nil
        files = []
        chosen = []
        state = .failed(String(localized: "“\(camera.name)” was disconnected."))
    }

    /// Copy the chosen files into `folder`. Returns what did not arrive, in words. Stops when the camera is gone: what is
    /// there by then is complete and can be imported.
    func download(into folder: URL, copied: (Int) -> Void) async throws -> [String] {
        let wanted = files.filter { chosen.contains($0.id) }
        guard let camera else { throw Problem(String(localized: "The camera is not connected.")) }
        var problems: [String] = []
        for (index, file) in wanted.enumerated() {
            try Task.checkCancellation()
            do {
                let place = folder.appending(path: file.folder.isEmpty ? "0" : file.folder, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                try await camera.download(file, into: place)
            } catch {
                guard self.camera === camera else {
                    // (a part of a file must not look like a photo)
                    try? FileManager.default.removeItem(at: folder.appending(path: file.folder.isEmpty ? "0" : file.folder).appending(path: file.name))
                    guard index > problems.count else { throw Problem(String(localized: "The camera was disconnected.")) }
                    return [String(localized: "The camera was disconnected: \(wanted.count - index) photos are missing. Connect it and import again.")] + problems
                }
                problems.append("\(file.name): \(error.localizedDescription)")
            }
            copied(index + 1)
        }
        return problems
    }
}
