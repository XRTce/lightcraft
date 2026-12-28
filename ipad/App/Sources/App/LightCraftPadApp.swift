import SwiftUI

@main
struct LightCraftPadApp: App {
    @State private var model = LibraryModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let error = model.openFailure { LibraryUnavailableView(error: error) } else { LibraryView() }
            }
            .environment(model)
            .task { model.start() }
            .followsLifecycle(of: model, phase: phase)
        }
    }
}
