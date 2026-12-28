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
                        ThumbnailCell(photo: photo)
                    }
                }
            }
            .overlay {
                if model.engine != nil, model.photos.isEmpty {
                    ContentUnavailableView("No Photos", systemImage: "photo.on.rectangle", description: Text("Import photos from a card, a drive or Files."))
                }
            }
            .navigationTitle("Library")
            .navigationDestination(for: UInt64.self) { EditorView(photo: $0) }
            .importsPhotos()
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
    @State private var failure: String?

    var body: some View {
        NavigationLink(value: photo.id) {
            Color(.secondarySystemBackground)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                    } else if failure != nil {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                    }
                }
                .clipped()
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(photo.name)
        .accessibilityValue(failure ?? "")
        .accessibilityIdentifier(image == nil ? "photo-cell-empty" : "photo-cell")
        .task(id: model.version(of: photo.id)) { await load() }
    }

    private func load() async {
        guard let engine = model.engine else { return }
        do {
            image = try await engine.thumbnail(photo.id, longEdge: 384)
            failure = nil
        } catch {
            failure = text(of: error)
        }
    }
}
