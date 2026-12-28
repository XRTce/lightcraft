import SwiftUI

/// Where one window is. Views change it instead of holding navigation state of their own.
@Observable
final class Router {
    /// The photo open in the editor, on top of the grid.
    var path: [UInt64] = []
    var sidebar = NavigationSplitViewVisibility.automatic
    enum Place: String { case photos, people, map }
    /// People and the map have a stack of their own. One that takes over while the photos' stack still shows an editor
    /// inherits a path it cannot read, and SwiftUI stops the app: so the editor closes first, whoever changes this.
    var place = Place.photos {
        willSet { if newValue != .photos, !path.isEmpty { path = [] } }
    }
    /// A photo the map shows when it opens.
    var mapped: UInt64?
    /// Metadata beside the grid.
    var showsInfo = false
    /// Export, print or merge, over the window.
    var output: OutputSheet?
    var slideshow: Slideshow?

    func edit(_ photo: UInt64) {
        place = .photos
        path = [photo]
    }
}

/// A window: sidebar, grid, and the editor on top.
struct ShellView: View {
    @Environment(LibraryModel.self) private var library
    @State private var router = Router()
    @State private var showsSettings = false
    @Namespace private var zoom

    var body: some View {
        NavigationSplitView(columnVisibility: $router.sidebar) {
            SidebarView()
                .toolbar {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Settings", systemImage: "gearshape") { showsSettings = true }.accessibilityIdentifier("settings")
                    }
                }
                .sheet(isPresented: $showsSettings) { SettingsView() }
        } detail: {
            switch router.place {
            case .photos:
                NavigationStack(path: $router.path) {
                    LibraryView(zoom: zoom)
                        .navigationDestination(for: UInt64.self) { EditorView(photo: $0, library: library).zoomsFromGrid(in: zoom) }
                }
            case .people: NavigationStack { PeopleView(library: library) { router.place = .photos } }
            case .map: NavigationStack { PhotoMapView { router.place = .photos } }
            }
        }
        .outputsPhotos(router)
        .environment(router)
        .task(id: library.albums) { if library.engine != nil { await Spotlight.show(library.albums) } }
        .onChange(of: router.path.isEmpty) { _, isGrid in router.sidebar = isGrid ? .automatic : .detailOnly }
    }
}
