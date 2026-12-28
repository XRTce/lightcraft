import Foundation
import LightCraftBridge
import Observation

/// What the views show of the engine, kept current by its change events. The one place errors are reported.
@Observable
final class LibraryModel {
    private(set) var engine: Engine?
    private(set) var photos: [GridPhoto] = []
    /// The active photo's develop panel.
    private(set) var develop: Develop?
    private(set) var history = EditHistory(undo: nil, redo: nil)
    private(set) var tasks: [BackgroundTask] = []
    /// Counts the reasons to redraw each photo; views use it in `task(id:)`.
    private(set) var versions: [UInt64: Int] = [:]
    private(set) var version = 0
    var failure: String?
    /// `.pause` while the person draws or scrolls.
    var pace = Pace.normal

    private let folder: URL?

    init(folder: URL? = Engine.libraryFolder) { self.folder = folder }

    func version(of photo: UInt64) -> Int { version + versions[photo, default: 0] }

    /// Why the library did not open.
    private(set) var openFailure: Error?
    /// Of the app, not of a window: any window may close first.
    private var following: Task<Void, Never>?

    /// Open the library and follow its changes for as long as the app runs. Does nothing when that is already so.
    func start() {
        guard following == nil else { return }
        openFailure = nil
        following = Task {
            do {
                engine = try await Engine.open(folder)
                await follow()
            } catch {
                openFailure = error
                following = nil
            }
        }
    }

    private func follow() async {
        guard let engine else { return }
        await report {
            photos = try await engine.grid()
            // (selecting the photo that is active already is no change, so no event would bring this)
            develop = try await engine.develop()
            history = try await engine.history()
            let notices = try await engine.notices()
            if !notices.isEmpty { failure = notices.joined(separator: "\n\n") }
        }
        async let beat: Void = heartbeat(engine)
        for await event in engine.events {
            await report {
                switch event {
                case .changed(let changes): try await apply(changes, engine)
                case .activity: tasks = try await engine.tasks()
                }
            }
        }
        await beat
    }

    /// Put the library that does not open aside, under another name in Files, and start an empty one.
    func startNewLibrary() async {
        guard let path = folder?.path(percentEncoded: false) else { return }
        do {
            _ = try await Task.detached { try setLibraryAside(dir: path) }.value
            start()
        } catch {
            openFailure = error
        }
    }

    /// Run `work`; what it throws is shown to the person.
    func report(_ work: () async throws -> Void) async {
        do { try await work() } catch is CancellationError {} catch { failure = text(of: error) }
    }

    private func apply(_ changes: Changes, _ engine: Engine) async throws {
        if changes.allPhotos || changes.renders { version += 1 }
        for id in changes.photos { versions[id, default: 0] += 1 }
        if changes.grid || changes.allPhotos { photos = try await engine.grid() }
        if changes.develop || changes.selection { develop = try await engine.develop() }
        if changes.history { history = try await engine.history() }
    }

    private func heartbeat(_ engine: Engine) async {
        while !Task.isCancelled {
            var busy = false
            await report {
                busy = try await engine.tick(pace)
                if busy || !tasks.isEmpty { tasks = try await engine.tasks() }
            }
            try? await Task.sleep(for: busy ? .milliseconds(250) : .seconds(1))
        }
    }
}

/// An error in words for the person.
nonisolated func text(of error: any Error) -> String {
    switch error as? CoreError {
    case .Library(let message), .LibraryInUse(let message), .Command(let message), .Render(let message), .NoPhoto(let message): message
    case nil: error.localizedDescription
    }
}
