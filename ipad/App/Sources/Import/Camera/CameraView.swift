import SwiftUI
import UIKit

/// Choose photos on a connected camera. Import copies them here first and then goes on as every import does.
struct CameraView: View {
    @State private var session: CameraSession
    @Environment(ImportModel.self) private var importer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(finder: any CameraFinder = USBCameraFinder()) { _session = State(initialValue: CameraSession(finder: finder)) }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(session.camera?.name ?? String(localized: "Camera"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            session.stop()
                            dismiss()
                        }
                    }
                    if session.state == .choosing {
                        ToolbarItem(placement: .primaryAction) {
                            let all = session.chosen.count == session.files.count
                            Button(all ? "Choose None" : "Choose All") { session.chosen = all ? [] : Set(session.files.map(\.id)) }
                        }
                        ToolbarItem(placement: .confirmationAction) { Button("Copy \(session.chosen.count)", action: copy).disabled(session.chosen.isEmpty) }
                    }
                }
        }
        .interactiveDismissDisabled()
        .task { await session.start() }
    }

    private func copy() {
        let session = session
        importer.gather(from: session.camera?.name ?? "Camera", total: session.chosen.count) { folder, copied in
            defer { session.stop() }
            return try await session.download(into: folder, copied: copied)
        }
        dismiss()
    }

    @ViewBuilder private var content: some View {
        switch session.state {
        case .looking:
            ContentUnavailableView(
                "Connect a Camera", systemImage: "cable.connector",
                description: Text("Connect it with a USB cable and turn it on. If it asks, choose photo transfer (PTP). Cards in a reader are under “Choose a Card, Drive or Folder”."))
        case .denied:
            ContentUnavailableView {
                Label("LightCraft May Not Use Cameras", systemImage: "camera.badge.ellipsis")
            } description: {
                Text("Allow access to cameras in Settings to import from them.")
            } actions: {
                Button("Open Settings") { URL(string: UIApplication.openSettingsURLString).map { openURL($0) } }
            }
        case .opening(let name): ProgressView("Reading “\(name)”…")
        case .failed(let why):
            ContentUnavailableView("No Camera", systemImage: "cable.connector.slash", description: Text(why))
        case .choosing:
            if session.files.isEmpty {
                ContentUnavailableView("No Photos Here", systemImage: "photo.on.rectangle")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                        ForEach(session.files) { CameraCell(session: session, file: $0) }
                    }
                    .padding()
                }
            }
        }
    }
}

private struct CameraCell: View {
    let session: CameraSession
    let file: CameraFile
    @State private var image: UIImage?

    var body: some View {
        let chosen = session.chosen.contains(file.id)
        Button {
            if chosen { session.chosen.remove(file.id) } else { session.chosen.insert(file.id) }
        } label: {
            Color(.secondarySystemBackground)
                .aspectRatio(1, contentMode: .fit)
                .overlay { if let image { Image(uiImage: image).resizable().scaledToFit() } }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, chosen ? Color.accentColor : .white)
                        .shadow(radius: 2).padding(6)
                }
                .clipShape(.rect(cornerRadius: 6))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(file.name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .task { if image == nil { image = await session.camera?.thumbnail(file).flatMap(UIImage.init(data:)) } }
    }
}
