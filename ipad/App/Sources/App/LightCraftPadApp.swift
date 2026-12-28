import AppIntents
import SwiftUI

@main
struct LightCraftPadApp: App {
    @State private var model: LibraryModel
    @State private var importer: ImportModel
    @State private var exporter: ExportModel
    @State private var merger: MergeModel
    @Environment(\.scenePhase) private var phase

    init() {
        let model = LibraryModel()
        _model = State(initialValue: model)
        _importer = State(initialValue: ImportModel(library: model))
        let exporter = ExportModel(library: model)
        _exporter = State(initialValue: exporter)
        _merger = State(initialValue: MergeModel(library: model))
        Staging.removeAll()
        AppDependencyManager.shared.add(dependency: model)
        AppDependencyManager.shared.add(dependency: exporter)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let error = model.openFailure { LibraryUnavailableView(error: error) } else { ShellView() }
            }
            .environment(model)
            .environment(importer)
            .environment(exporter)
            .environment(merger)
            .task { model.start() }
            .followsLifecycle(of: model, phase: phase)
        }
    }
}
