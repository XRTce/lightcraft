import SwiftUI

@main
struct LightCraftPadApp: App {
    @State private var model: LibraryModel
    @State private var importer: ImportModel
    @Environment(\.scenePhase) private var phase

    init() {
        let model = LibraryModel()
        _model = State(initialValue: model)
        _importer = State(initialValue: ImportModel(library: model))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let error = model.openFailure { LibraryUnavailableView(error: error) } else { LibraryView() }
            }
            .environment(model)
            .environment(importer)
            .task { model.start() }
            .followsLifecycle(of: model, phase: phase)
        }
    }
}
