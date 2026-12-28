import SwiftUI

/// Where one window is. Views change it instead of holding navigation state of their own.
@Observable
final class Router {
    /// The photo open in the editor, on top of the grid.
    var path: [UInt64] = []
    var sidebar = NavigationSplitViewVisibility.automatic
    /// Metadata beside the grid.
    var showsInfo = false

    func edit(_ photo: UInt64) { path = [photo] }
}

/// A window: sidebar, grid, and the editor on top.
struct ShellView: View {
    @Environment(LibraryModel.self) private var library
    @State private var router = Router()

    var body: some View {
        NavigationSplitView(columnVisibility: $router.sidebar) {
            SidebarView()
        } detail: {
            NavigationStack(path: $router.path) {
                LibraryView()
                    .navigationDestination(for: UInt64.self) { EditorView(photo: $0, library: library) }
            }
        }
        .environment(router)
        .onChange(of: router.path.isEmpty) { _, isGrid in router.sidebar = isGrid ? .automatic : .detailOnly }
        .alert("Something went wrong", isPresented: Binding { library.failure != nil } set: { if !$0 { library.failure = nil } }) {
            Button("OK") {}
        } message: {
            Text(library.failure ?? "")
        }
    }
}
