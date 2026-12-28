import SwiftUI

@main
struct LightCraftPadApp: App {
    @State private var model: LibraryModel
    @State private var importer: ImportModel
    @State private var backup: BackupModel
    @State private var storage: StorageModel
    @Environment(\.scenePhase) private var phase

    init() {
        let model = LibraryModel()
        model.limitPace = DeviceLimit.now
        _model = State(initialValue: model)
        _importer = State(initialValue: ImportModel(library: model))
        _backup = State(initialValue: BackupModel(library: model))
        _storage = State(initialValue: StorageModel(library: model))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let error = model.openFailure { LibraryUnavailableView(error: error) } else { ShellView() }
            }
            .environment(model)
            .environment(importer)
            .environment(backup)
            .environment(storage)
            .task {
                // (the engine reads originals by path, so their folders are opened first)
                await storage.openFolders()
                model.start()
            }
            .task(id: phase) { if phase == .active { await storage.watch() } }
            .debugOverlay()
            .followsLifecycle(of: model, phase: phase)
        }
    }
}
