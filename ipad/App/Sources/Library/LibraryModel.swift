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

    func version(of photo: UInt64) -> Int { version + versions[photo, default: 0] }

    /// Open the library and follow its changes until the task ends.
    func run() async {
        guard engine == nil else { return }
        await report {
            let engine = try await Engine.open()
            self.engine = engine
            photos = try await engine.grid()
            history = try await engine.history()
        }
        guard let engine else { return }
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

    /// Run `work`; what it throws is shown to the person.
    func report(_ work: () async throws -> Void) async {
        do { try await work() } catch is CancellationError {} catch { failure = error.localizedDescription }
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
