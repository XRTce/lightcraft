import SwiftUI

/// Switching face recognition on: what it does, which models it needs, and their terms before anything is downloaded.
struct FaceSetup: View {
    let models: FaceModels
    @Environment(PeopleModel.self) private var people
    @Environment(LibraryModel.self) private var library
    @State private var choosing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Find People", systemImage: "person.2.crop.square.stack").font(.title3.bold())
            Text("LightCraft can find the faces in your photos and group those that look alike. All of this happens on this iPad: no photo and no face leaves it.")
            if let download = people.downloads.first(where: { $0.state == "running" }) {
                ProgressView(value: download.total.map { min(1, Double(download.bytes ?? 0) / Double(max($0, 1))) }) { Text("Downloading…") }
                Button("Stop") { people.cancelDownload() }
            } else if models.models.contains(where: { !$0.isDetector && $0.installed && $0.selected }), models.models.contains(where: { $0.isDetector && $0.installed }) {
                Button("Turn On") {
                    Task {
                        await library.run(.recognizeFaces(true)).value
                        await people.refresh()
                    }
                }
                .buttonStyle(.borderedProminent).foregroundStyle(Design.onAccent)
            } else {
                Button("Set Up…") { choosing = true }.buttonStyle(.borderedProminent).foregroundStyle(Design.onAccent).accessibilityIdentifier("faces-setup")
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 16))
        .sheet(isPresented: $choosing) { FaceModelTerms(models: models).environment(people) }
    }
}

private struct FaceModelTerms: View {
    let models: FaceModels
    @Environment(PeopleModel.self) private var people
    @Environment(\.dismiss) private var dismiss
    @State private var recognizer: String?
    @State private var accepted = false

    private var detector: FaceModels.Model? { models.models.first { $0.isDetector && ($0.installed || $0.downloadHost != nil) } }
    private var recognizers: [FaceModels.Model] { models.models.filter { !$0.isDetector && ($0.installed || $0.downloadHost != nil) } }
    private var wanted: [FaceModels.Model] {
        [detector, recognizers.first { $0.id == recognizer }].compactMap { $0 }.filter { !$0.installed }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Recognition Model", selection: $recognizer) {
                        ForEach(recognizers) { model in
                            Text("\(model.name) (\(model.sizeBytes.formatted(.byteCount(style: .file))))").tag(Optional(model.id))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Recognition Model")
                } footer: {
                    Text("Models are made by others and have their own terms. Some do not allow commercial use.")
                }
                ForEach(wanted) { model in
                    Section(model.name) {
                        LabeledContent("Licence", value: model.licence.name)
                        if let notice = model.licence.notice, !notice.isEmpty { Text(notice).font(.footnote) }
                        if let link = model.licence.url.flatMap(URL.init(string:)) { Link("Read the Terms", destination: link) }
                        LabeledContent("Download", value: "\(model.sizeBytes.formatted(.byteCount(style: .file))), \(model.downloadHost ?? "")")
                    }
                }
                Section { Toggle("I accept these terms", isOn: $accepted).accessibilityIdentifier("faces-accept") }
            }
            .navigationTitle("Find People")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: recognizer) { accepted = false }
            .onAppear { recognizer = recognizers.first?.id }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Download") {
                        let models = wanted
                        Task { await people.download(models) }
                        dismiss()
                    }
                    .disabled(!accepted || wanted.isEmpty)
                }
            }
        }
    }
}
