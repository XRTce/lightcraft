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
    /// The active photo's settings that are no sliders: crop, masks, spots, curves.
    private(set) var edits: Edits?
    private(set) var state = LibraryState()
    private(set) var albums: [Album] = []
    private(set) var folders: [LibraryFolder] = []
    /// Date headers of the grid.
    private(set) var groups: [PhotoGroup] = []
    private(set) var history = EditHistory(undo: nil, redo: nil)
    private(set) var tasks: [BackgroundTask] = []
    /// Counts the reasons to redraw each photo; views use it in `task(id:)`.
    private(set) var versions: [UInt64: Int] = [:]
    private(set) var version = 0
    var failure: String?
    /// `.pause` while the person draws or scrolls.
    var pace = Pace.normal
    /// Slows background work down when the battery is low or the iPad is hot.
    var limitPace: (Pace) -> Pace = { $0 }

    private let folder: URL?

    init(folder: URL? = Engine.libraryFolder) { self.folder = folder }

    func version(of photo: UInt64) -> Int { version + versions[photo, default: 0] }
    /// Pictures can have changed without the engine: a drive came back.
    func redrawAll() { version += 1 }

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
            try await refreshLibrary(engine)
            // (selecting the photo that is active already is no change, so no event would bring this)
            try await refreshDevelop(engine)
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

    /// Run a command from a button or gesture; a failure is shown. Commands run in the order they are given.
    @discardableResult
    func run(_ call: Call) -> Task<Void, Never> {
        let engine = engine, previous = last
        let task = Task {
            await previous?.value
            await report { try await engine?.run(call) }
        }
        last = task
        return task
    }
    private var last: Task<Void, Never>?

    /// Ask the engine; `nil` after a failure, which is shown.
    func ask<T: Decodable & Sendable>(_ call: Call, as type: T.Type = T.self) async -> T? {
        var answer: T?
        await report { answer = try await engine?.ask(call, as: type) }
        return answer
    }

    // MARK: Drags

    /// A slider or handle is being dragged: renders are drafts, and all changes make one undo step.
    private(set) var isDragging = false
    /// Between ``beginDrag()`` and ``endDrag()``; ``isDragging`` lasts until the engine has taken in the end.
    private var isHeld = false
    /// Not yet sent. A slider that moves faster than the engine answers skips values instead of queueing them.
    /// Each drag has its own, so a value never slips into the drag before it.
    private final class Values {
        var waiting: [String: Double] = [:]
        var sending: Task<Void, Never>?
    }
    private var values = Values()

    /// The grid and the sidebar were not brought up to date during the drag.
    private var libraryIsStale = false

    @discardableResult
    func beginDrag() -> Task<Void, Never> {
        guard !isHeld else { return Task {} }
        (isHeld, isDragging) = (true, true)
        return run(.beginInteraction)
    }

    @discardableResult
    func endDrag() -> Task<Void, Never> {
        guard isHeld else { return Task {} }
        isHeld = false
        // (in line like any command, so a drag that follows at once begins after this one's end)
        let previous = last, values = values, engine = engine
        self.values = Values()
        let end = Task {
            await previous?.value
            await values.sending?.value
            await report { try await engine?.run(.endInteraction) }
        }
        last = end
        return Task {
            await end.value
            guard !isHeld else { return }
            isDragging = false
            guard libraryIsStale, let engine else { return }
            libraryIsStale = false
            await report { try await refreshLibrary(engine) }
        }
    }

    /// Move a develop slider.
    func set(_ control: String, to value: Double) {
        let values = values
        values.waiting[control] = value
        guard values.sending == nil else { return }
        let begun = last
        values.sending = Task {
            // (not before the drag it belongs to has begun, or the first value is an undo step of its own)
            await begun?.value
            while let (id, value) = values.waiting.popFirst() {
                await report { try await engine?.setControl(id, to: value) }
            }
            values.sending = nil
        }
    }

    func reset(_ control: String) { Task { await report { try await engine?.resetControl(control) } } }

    // MARK: Following the engine

    private func apply(_ changes: Changes, _ engine: Engine) async throws {
        if changes.allPhotos || changes.renders { version += 1 }
        for id in changes.photos { versions[id, default: 0] += 1 }
        if isDragging {
            libraryIsStale = true
            state = try await engine.ask(.libraryState)
        } else if changes.grid || changes.allPhotos || !changes.photos.isEmpty {
            try await refreshLibrary(engine)
        } else if changes.selection || changes.history {
            // (every library change is an undo step, also one that shows only in the sidebar)
            state = try await engine.ask(.libraryState)
            if changes.history { albums = try await engine.ask(Call("albums.list")) }
        }
        if changes.develop || changes.selection { try await refreshDevelop(engine) }
        if changes.history { history = try await engine.history() }
    }

    private func refreshLibrary(_ engine: Engine) async throws {
        let photos = try await engine.grid()
        let groups: [PhotoGroup] = try await engine.ask(Call("library.groups"))
        let state: LibraryState = try await engine.ask(.libraryState)
        // (together, so the grid never sees headers that are not its photos')
        (self.photos, self.groups, self.state) = (photos, groups, state)
        albums = try await engine.ask(Call("albums.list"))
        folders = try await engine.ask(Call("library.folders"))
    }

    private func refreshDevelop(_ engine: Engine) async throws {
        develop = try await engine.develop()
        edits = develop == nil ? nil : try await engine.ask(.develop)
    }

    private func heartbeat(_ engine: Engine) async {
        while !Task.isCancelled {
            var busy = false
            await report {
                busy = try await engine.tick(limitPace(pace))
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
