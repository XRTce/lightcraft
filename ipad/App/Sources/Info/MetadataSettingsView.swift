import LightCraftBridge
import SwiftUI

/// Settings: what is written beside the photos, the keyword list, place names and faces.
struct MetadataSettingsView: View {
    @Environment(LibraryModel.self) private var library
    @State private var sidecars: Sidecars?
    @State private var names: PlaceNames?
    @State private var people: PeopleModel?
    @State private var outcome: String?
    @State private var showsSets = false

    /// `library.xmpPreferences`.
    private nonisolated struct Sidecars: Decodable, Sendable { let autoWrite: Bool; let naming: String; let regionFrame: String }
    private nonisolated struct Waiting: Decodable, Sendable { let written: Int; let waiting: Int }
    private nonisolated struct PlaceNames: Decodable, Sendable { let downloaded: Bool; let bytes: Int64?; let downloading: Bool?; let lastError: String? }

    var body: some View {
        Form {
            if let sidecars { files(sidecars) }
            Section("Keywords") {
                NavigationLink("Manage Keywords") { KeywordManagerView() }.accessibilityIdentifier("settings-keywords")
                Button("Keyword Sets…") { showsSets = true }
            }
            faces
            places
            focus
        }
        .navigationTitle("Metadata")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            sidecars = await library.ask(.sidecarSettings)
            let model = PeopleModel(library: library)
            await model.refresh()
            people = model
        }
        .task(id: names?.downloading) { await watchNames() }
        .sheet(isPresented: $showsSets) { KeywordSetsView() }
        .alert("Metadata", isPresented: Binding { outcome != nil } set: { if !$0 { outcome = nil } }) { Button("OK") {} } message: { Text(outcome ?? "") }
    }

    private func files(_ now: Sidecars) -> some View {
        Section {
            Toggle("Save Changes Automatically", isOn: Binding { now.autoWrite } set: { set("autoWrite", JSON($0)) }).accessibilityIdentifier("sidecars-auto")
            Picker("File Name", selection: Binding { now.naming } set: { set("naming", JSON($0)) }) {
                Text(verbatim: "IMG_1.xmp").tag("stem")
                Text(verbatim: "IMG_1.CR3.xmp").tag("full")
            }
            Picker("Face Boxes in Files", selection: Binding { now.regionFrame } set: { set("regionFrame", JSON($0)) }) {
                Text("Detect Rotation").tag("detect")
                Text("Never Rotated").tag("stored")
            }
            Button("Save Waiting Files Now") {
                Task {
                    guard let done = await library.ask(.writeWaitingSidecars, as: Waiting.self) else { return }
                    outcome = done.written + done.waiting == 0
                        ? String(localized: "No files are waiting.") : String(localized: "\(done.written) files were saved, \(done.waiting) still wait for their drive.")
                }
            }
        } header: {
            Text("XMP Files")
        } footer: {
            Text("Information and edits are kept in the library. An XMP file beside each original also gives them to the desktop app and other editors. Files on a drive that is away are saved when it is back.")
        }
    }

    private func set(_ key: String, _ value: JSON) {
        Task { if let new = await library.ask(.setSidecars(key, to: value), as: Sidecars.self) { sidecars = new } }
    }

    @ViewBuilder private var faces: some View {
        if let people, let models = people.models {
            Section {
                let installed = models.models.filter(\.installed)
                Toggle("Recognize Faces", isOn: Binding { models.enabled } set: { on in Task { await people.recognize(on) } })
                    .disabled(!models.enabled && !installed.contains { !$0.isDetector })
                ForEach(installed) { model in
                    LabeledContent(model.name, value: model.sizeBytes.formatted(.byteCount(style: .file)))
                        .swipeActions { Button("Delete", role: .destructive) { Task { await people.remove(model) } } }
                        .contextMenu { Button("Delete Model", systemImage: "trash", role: .destructive) { Task { await people.remove(model) } } }
                }
            } header: {
                Text("People")
            } footer: {
                Text(models.models.contains { !$0.isDetector && $0.installed } ? "All of it happens on this iPad." : "Set this up in People, where the models and their terms are shown.")
            }
        }
    }

    private var places: some View {
        Section {
            if names?.downloading == true {
                HStack { Text("Downloading…"); Spacer(); ProgressView() }
            } else if names?.downloaded == true {
                LabeledContent("Place Names", value: (names?.bytes ?? 0).formatted(.byteCount(style: .file)))
            } else {
                Button("Download Place Names (3 MB)") {
                    Task {
                        await library.run(.downloadPlaceNames).value
                        names = await library.ask(.placeNames)
                    }
                }
            }
        } header: {
            Text("Places")
        } footer: {
            Text("Towns by GeoNames, CC BY 4.0. With them Info and the map fill in town and country without sending your photos’ places anywhere.")
        }
    }

    private var focus: some View {
        Section {
            if let task = library.tasks.first(where: { $0.kind == "focus" }) {
                ProgressView(value: task.total > 0 ? Double(min(task.done, task.total)) / Double(task.total) : nil) { Text("Reading focus points…") }
            } else {
                Button("Read Focus Points") { library.run(.readFocusPoints) }
            }
        } footer: {
            Text("For photos imported before LightCraft read where the camera had focused. Only some cameras write it.")
        }
    }

    private func watchNames() async {
        names = await library.ask(.placeNames)
        while names?.downloading == true, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            names = await library.ask(.placeNames)
        }
        if let error = names?.lastError, names?.downloaded == false { library.failure = error }
    }
}
