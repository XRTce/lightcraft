import CoreGraphics
import Foundation
import Observation

/// How many of the next photos are made ready before the person gets there, and the work of it while editing.
/// (Going through photos keeps finished pictures itself: ``CullModel``.)
@Observable
final class Ahead {
    /// Fewer than on the desktop until the person chooses: each is a picture as large as the screen.
    private(set) var culling = 2
    private(set) var editing = 2

    /// `prefs.backgroundPrep`, the part that does something here.
    private nonisolated struct Answer: Decodable, Sendable {
        nonisolated struct Mode: Decodable, Sendable { let ahead: Int }
        nonisolated struct Settings: Decodable, Sendable { let library: Mode; let develop: Mode }
        let own: Bool
        let settings: Settings
    }

    func load(_ library: LibraryModel) async {
        guard let answer = await library.ask(Call("prefs.backgroundPrep"), as: Answer.self), answer.own else { return }
        (culling, editing) = (answer.settings.library.ahead, answer.settings.develop.ahead)
    }

    /// Saved with the library.
    func set(culling: Int? = nil, editing: Int? = nil, _ library: LibraryModel) async {
        let wanted: JSON = ["library": ["ahead": JSON(culling ?? self.culling)], "develop": ["ahead": JSON(editing ?? self.editing)]]
        let call = Call("prefs.setBackgroundPrep", ["settings": wanted, "library": JSON(Engine.libraryFolder != nil)])
        guard let answer = await library.ask(call, as: Answer.self) else { return }
        (self.culling, self.editing) = (answer.settings.library.ahead, answer.settings.develop.ahead)
        last = nil
    }

    // MARK: Editing

    private nonisolated struct Place: Equatable, Sendable { let photo: UInt64; let backward: Bool; let pixels: CGSize }
    @ObservationIgnored private var last: Place?
    @ObservationIgnored private var wanted: Place?
    @ObservationIgnored private var work: Task<Void, Never>?

    /// Call once `photo` is on screen. Does it once for each photo, and stops by itself when the person goes on.
    func prepare(after photo: UInt64, backward: Bool, pixels: CGSize, _ engine: Engine) {
        let place = Place(photo: photo, backward: backward, pixels: pixels)
        guard editing > 0, place != last else { return }
        (last, wanted) = (place, place)
        guard work == nil else { return }
        work = Task {
            while let next = wanted {
                wanted = nil
                await engine.prepareAhead(next.photo, backward: next.backward, width: Int(next.pixels.width), height: Int(next.pixels.height))
            }
            work = nil
        }
    }
}
