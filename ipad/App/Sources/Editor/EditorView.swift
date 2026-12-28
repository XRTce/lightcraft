import SwiftUI

/// The walking skeleton's editor: one photo, one slider, through the whole stack. EDIT-* tasks replace it.
struct EditorView: View {
    let photo: UInt64
    @Environment(LibraryModel.self) private var model
    @State private var image: CGImage?
    @State private var exposure = 0.0
    @State private var dragging = false

    private nonisolated struct Selection: Encodable { let ids: [UInt64] }
    private nonisolated struct Setting: Encodable { let control: String; let value: Double }
    private struct Render: Equatable { let exposure: Double; let draft: Bool }

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Color.black
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .accessibilityElement().accessibilityIdentifier("loupe")
                }
            }
            VStack(alignment: .leading) {
                Text("Exposure").font(.headline)
                Slider(value: $exposure, in: -5...5) { dragging = $0 }
                    .accessibilityLabel("Exposure")
                Spacer()
            }
            .padding()
            .frame(width: 320)
        }
        .task { await select() }
        // A newer value cancels the wait of the older one, so a drag never queues stale renders.
        .task(id: Render(exposure: exposure, draft: dragging)) { await render() }
    }

    private func select() async {
        do { try await model.engine?.execute("library.select", Selection(ids: [photo])) } catch { model.failure = error.localizedDescription }
    }

    private func render() async {
        try? await Task.sleep(for: .milliseconds(8))
        guard !Task.isCancelled, let engine = model.engine else { return }
        do {
            if exposure != 0 || image != nil {
                try await engine.execute("develop.set", Setting(control: "light.exposure", value: exposure))
            }
            let new = try await engine.loupe(photo, fitting: CGSize(width: 2048, height: 2048), draft: dragging)
            if !Task.isCancelled { image = new }
        } catch {
            model.failure = error.localizedDescription
        }
    }
}
