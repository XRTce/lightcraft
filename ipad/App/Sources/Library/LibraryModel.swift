import LightCraftBridge
import Observation

@Observable
final class LibraryModel {
    private(set) var engine: Engine?
    private(set) var photos: [GridPhoto] = []
    var failure: String?

    func open() async {
        guard engine == nil else { return }
        do {
            engine = try await Engine.open()
            await reload()
        } catch {
            failure = error.localizedDescription
        }
    }

    func reload() async {
        guard let engine else { return }
        do { photos = try await engine.grid() } catch { failure = error.localizedDescription }
    }
}
