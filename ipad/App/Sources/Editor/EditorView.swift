import LightCraftBridge
import SwiftUI

/// The walking skeleton's editor: one photo, one slider, through the whole stack. The E tasks replace it.
struct EditorView: View {
    let photo: UInt64
    @Environment(LibraryModel.self) private var model
    @State private var image: CGImage?
    @State private var dragging = false
    @State private var dragged: Double?

    private struct Render: Equatable { let value: Double?; let version: Int; let draft: Bool }

    private var exposure: DevelopControl? {
        guard let develop = model.develop, develop.photo == photo else { return nil }
        return develop.controls.first { $0.id == "light.exposure" }
    }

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
                if let exposure {
                    Text(exposure.label).font(.headline)
                    Slider(value: value(of: exposure), in: exposure.min...exposure.max) { drag($0) }
                        .accessibilityLabel(exposure.label)
                }
                Spacer()
            }
            .padding()
            .frame(width: 320)
        }
        .task { await model.report { try await model.engine?.run(Select(ids: [photo])) } }
        // A newer state cancels the wait of the older one, so a drag never queues stale renders.
        .task(id: Render(value: exposure?.value, version: model.version(of: photo), draft: dragging)) { await render() }
    }

    private func value(of control: DevelopControl) -> Binding<Double> {
        Binding {
            dragged ?? control.value
        } set: { value in
            dragged = value
            Task { await model.report { try await model.engine?.setControl(control.id, to: value) } }
        }
    }

    private func drag(_ active: Bool) {
        dragging = active
        Task {
            await model.report { try await model.engine?.run(active ? Command.beginInteraction : .endInteraction) }
            if !active { dragged = nil }
        }
    }

    private func render() async {
        try? await Task.sleep(for: .milliseconds(8))
        guard !Task.isCancelled else { return }
        await model.report {
            let new = try await model.engine?.loupe(photo, fitting: CGSize(width: 2048, height: 2048), draft: dragging)
            if !Task.isCancelled, let new { image = new }
        }
    }
}
