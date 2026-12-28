import SwiftUI

/// Where photos come from: all photos, albums, folders.
struct SidebarView: View {
    @Environment(LibraryModel.self) private var library
    var body: some View { List { Text("All Photos") }.navigationTitle("LightCraft") }
}
