#if DEBUG
import SwiftUI

/// What UI tests cannot reach through the system: a folder as if it had been picked (`-importFrom <path>`), and a file to
/// drag as if from another app (`-dragFile <path>`).
struct TestSources: ViewModifier {
    @Environment(ImportModel.self) private var importer
    @Environment(LibraryModel.self) private var library

    private static var opened = false
    private var folder: String? { UserDefaults.standard.string(forKey: "importFrom") }
    private var file: String? { UserDefaults.standard.string(forKey: "dragFile") }

    func body(content: Content) -> some View {
        content
            .task(id: library.engine == nil) {
                guard library.engine != nil, let folder, !Self.opened else { return }
                Self.opened = true
                await importer.open([URL(filePath: folder, directoryHint: .isDirectory)])
            }
            .toolbar {
                if let folder {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Test Card", systemImage: "sdcard") { Task { await importer.open([URL(filePath: folder, directoryHint: .isDirectory)]) } }
                            .accessibilityIdentifier("test-card")
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let file {
                    Image(systemName: "photo.fill").font(.largeTitle).padding().background(.regularMaterial).padding(.bottom, 200)
                        .onDrag { NSItemProvider(contentsOf: URL(filePath: file)) ?? NSItemProvider() }
                        .accessibilityElement().accessibilityLabel("Test File").accessibilityIdentifier("test-file")
                }
            }
    }
}
#endif
