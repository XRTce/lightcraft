import SwiftUI

@main
struct LightCraftPadApp: App {
    @State private var model = LibraryModel()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(model)
                .task { await model.open() }
        }
    }
}
