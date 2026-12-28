import LightCraftBridge
import SwiftUI

struct LibraryView: View {
    @Environment(LibraryModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 4)], spacing: 4) {
                    ForEach(model.photos, id: \.id) { photo in
                        NavigationLink(value: photo.id) { ThumbnailCell(photo: photo) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("photo-cell")
                    }
                }
            }
            .overlay {
                if model.engine != nil, model.photos.isEmpty {
                    ContentUnavailableView("No Photos", systemImage: "photo.on.rectangle", description: Text("Import isn't built yet."))
                }
            }
            .navigationTitle("Library")
            .navigationDestination(for: UInt64.self) { EditorView(photo: $0) }
        }
        .alert("Something went wrong", isPresented: .constant(model.failure != nil)) {
            Button("OK") { model.failure = nil }
        } message: {
            Text(model.failure ?? "")
        }
    }
}

private struct ThumbnailCell: View {
    let photo: GridPhoto
    @Environment(LibraryModel.self) private var model
    @State private var image: CGImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
            }
            .clipped()
            .contentShape(.rect)
            .accessibilityLabel(photo.name)
            .task(id: model.version(of: photo.id)) { image = try? await model.engine?.thumbnail(photo.id, longEdge: 384) }
    }
}
