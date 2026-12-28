import LightCraftBridge
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// The import button, its sheet, a running import's progress, and photos dropped or opened from other apps.
    func importsPhotos() -> some View { modifier(ImportModifier()) }
}

private struct ImportModifier: ViewModifier {
    @Environment(ImportModel.self) private var importer
    @Environment(LibraryModel.self) private var library
    @Environment(Router.self) private var router
    @State private var picking = false
    @State private var pickingPhotos = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var showsCamera = false
    @State private var isDropTarget = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if !importer.sources.isEmpty {
                            Section("Recent") {
                                ForEach(importer.sources) { source in
                                    Button(source.name, systemImage: "externaldrive") { Task { await importer.open(source) } }
                                }
                            }
                        }
                        Button("Choose a Card, Drive or Folder…", systemImage: "folder") { picking = true }
                        Button("From Photos…", systemImage: "photo.on.rectangle.angled") { pickingPhotos = true }
                        Button("From a Camera…", systemImage: "camera") { showsCamera = true }
                    } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                    } primaryAction: {
                        picking = true
                    }
                    .disabled(importer.isBusy || library.engine == nil)
                }
            }
            .onChange(of: router.request, initial: true) {
                if router.take(.importPhotos) { picking = true }
                if router.take(.importFromPhotos) { pickingPhotos = true }
                if router.take(.importFromCamera) { showsCamera = true }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder, .image, .rawImage, .movie], allowsMultipleSelection: true) { picked in
                switch picked {
                case .success(let urls): Task { await importer.open(urls) }
                case .failure(let error): library.failure = text(of: error)
                }
            }
            .photosPicker(
                isPresented: $pickingPhotos, selection: $pickedPhotos, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current,
                photoLibrary: .shared()
            )
            .onChange(of: pickedPhotos) { _, items in
                guard !items.isEmpty else { return }
                pickedPhotos = []
                importer.gather(from: "Photos", total: items.count) { try await PhotosOriginals.copy(items, into: $0, copied: $1) }
            }
            .sheet(isPresented: $showsCamera) { CameraView().presentationSizing(.page) }
            .onDrop(of: DroppedFiles.types, isTargeted: $isDropTarget) { providers in
                importer.gather(from: "Drop", total: providers.count) { try await DroppedFiles.copy(providers, into: $0, copied: $1) }
                return true
            }
            .overlay {
                if isDropTarget {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 4).padding(4).allowsHitTesting(false)
                }
            }
            .onOpenURL { url in if url.isFileURL { importer.received(url) } }
            #if DEBUG
            .modifier(TestSources())
            #endif
            .sheet(isPresented: Binding { importer.isChoosing } set: { if !$0 { importer.close() } }) {
                ImportReviewView().presentationSizing(.page).interactiveDismissDisabled()
            }
            .safeAreaInset(edge: .bottom) {
                if importer.importing { ImportProgress().padding() }
            }
            .alert("Import", isPresented: Binding { importer.result != nil } set: { if !$0 { importer.result = nil } }, presenting: importer.result) { _ in
                if !importer.brackets.isEmpty {
                    Button(importer.brackets.count == 1 ? "Merge HDR Bracket…" : "Merge \(importer.brackets.count) HDR Brackets…") { router.output = .merge(.hdr, importer.brackets.flatMap(\.self)) }
                }
                Button("OK") {}
            } message: { result in
                Text(result)
            }
    }
}

private struct ImportProgress: View {
    @Environment(ImportModel.self) private var importer

    var body: some View {
        let task = importer.importTask
        let total = Int(task?.total ?? 0), done = min(Int(task?.done ?? 0), total)
        JobBar(
            text: total > 0 ? String(localized: "Importing \(done) of \(total)") : String(localized: "Importing…"),
            part: total > 0 ? Double(done) / Double(total) : 0, isStopping: task?.cancellable != true || task?.cancelling == true
        ) { importer.cancel(task) }
            .accessibilityIdentifier("import-progress")
    }
}

private struct ImportReviewView: View {
    @Environment(ImportModel.self) private var importer
    @State private var showsKnown = false
    @State private var showsOptions = false
    @State private var confirming = false

    private var shown: [Shot] { showsKnown ? importer.shots : importer.shots.filter { $0.isNew || $0.problem != nil } }

    private struct Day: Identifiable { let id: String; let shots: [Shot] }

    private var days: [Day] {
        Dictionary(grouping: shown, by: \.day).sorted { $0.key > $1.key }.map { Day(id: $0.key, shots: $0.value) }
    }

    var body: some View {
        @Bindable var importer = importer
        NavigationStack {
            Group {
                if importer.reading || importer.gathered != nil {
                    reading
                } else if shown.isEmpty {
                    ContentUnavailableView(
                        importer.shots.isEmpty ? "No Photos Here" : "Nothing New", systemImage: "photo.on.rectangle",
                        description: Text(importer.shots.isEmpty ? "Choose another folder." : "Your library has all of these photos already."))
                } else {
                    grid
                }
            }
            .navigationTitle("Import Photos")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Import", isPresented: Binding { importer.problem != nil } set: { if !$0 { importer.problem = nil } }) {
                Button("OK") {}
            } message: {
                Text(importer.problem ?? "")
            }
            .confirmationDialog("Remove Photos from the Source?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Import and Remove", role: .destructive) { Task { await importer.startImport() } }
            } message: {
                Text("Each photo is removed from where it is now as soon as its copy has been checked. This can't be undone.")
            }
            .sheet(isPresented: $showsOptions) { ImportOptionsView() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { importer.close() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import \(importer.chosen.count)") {
                        if importer.choices.removesOriginals, !importer.isStaged { confirming = true } else { Task { await importer.startImport() } }
                    }
                        .disabled(importer.chosen.isEmpty || importer.importing)
                        .accessibilityIdentifier("import-start")
                }
                if !importer.reading, !importer.shots.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Options", systemImage: "slider.horizontal.3") { showsOptions = true }.accessibilityIdentifier("import-options")
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Toggle("Show Imported", isOn: $showsKnown)
                        Spacer()
                        TextField("New Album (optional)", text: $importer.albumName).frame(width: 220).padding(.horizontal, 12).textFieldStyle(.plain)
                        Spacer()
                        Button(allChosen ? "Choose None" : "Choose All") { choose(shown, !allChosen) }
                    }
                }
            }
        }
    }

    private var allChosen: Bool { shown.allSatisfy { !$0.isNew || importer.chosen.contains($0.id) } }

    private func choose(_ shots: [Shot], _ on: Bool) {
        let ids = shots.filter(\.isNew).map(\.id)
        if on { importer.chosen.formUnion(ids) } else { importer.chosen.subtract(ids) }
    }

    @ViewBuilder private var reading: some View {
        if let gathered = importer.gathered {
            ProgressView(value: Double(gathered.done), total: Double(max(gathered.total, 1))) {
                Text("Getting \(min(gathered.done + 1, gathered.total)) of \(gathered.total)").monospacedDigit()
            }
            .frame(maxWidth: 320)
        } else if let task = importer.readingTask, task.total > 0 {
            ProgressView(value: Double(min(task.done, task.total)), total: Double(task.total)) {
                Text("Reading \(task.done) of \(task.total)").monospacedDigit()
            }
            .frame(maxWidth: 320)
        } else {
            ProgressView("Looking for photos…")
        }
    }

    private var grid: some View {
        ScrollView {
            if importer.incomplete {
                Label("Some folders could not be read. There may be more photos.", systemImage: "exclamationmark.triangle").padding()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8, pinnedViews: .sectionHeaders) {
                ForEach(days) { day in
                    Section {
                        ForEach(day.shots) { ShotCell(shot: $0) }
                    } header: {
                        header(day.id, day.shots)
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private func header(_ day: String, _ shots: [Shot]) -> some View {
        let new = shots.filter(\.isNew)
        let all = new.allSatisfy { importer.chosen.contains($0.id) }
        return HStack {
            Text(title(day)).font(.headline)
            Spacer()
            if !new.isEmpty { Button(all ? "Choose None" : "Choose Day") { choose(new, !all) } }
        }
        .padding(8)
        .background(.bar)
    }

    private func title(_ day: String) -> String {
        guard let date = try? Date(day, strategy: .iso8601.year().month().day()) else { return String(localized: "Unknown Date") }
        // (the strategy reads the day as UTC)
        return date.formatted(Date.FormatStyle(date: .complete, time: .omitted, timeZone: .gmt))
    }
}

private struct ShotCell: View {
    let shot: Shot
    @Environment(ImportModel.self) private var importer
    @Environment(LibraryModel.self) private var library
    @State private var image: CGImage?

    private var chosen: Bool { importer.chosen.contains(shot.id) }

    var body: some View {
        Button {
            if chosen { importer.chosen.remove(shot.id) } else { importer.chosen.insert(shot.id) }
        } label: {
            Color(.secondarySystemBackground)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    } else if shot.problem != nil {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, chosen ? Color.accentColor : .white)
                        .shadow(radius: 2).padding(6).opacity(shot.isNew ? 1 : 0)
                }
                .overlay(alignment: .topLeading) {
                    if shot.isRawAndJPEG { Text("RAW+JPEG").font(.caption2.bold()).padding(4).background(.thinMaterial, in: .capsule).padding(4) }
                }
                .overlay(alignment: .bottomLeading) {
                    if shot.isVideo { Image(systemName: "video.fill").font(.caption).padding(6).background(.thinMaterial, in: .capsule).padding(4) }
                }
                .opacity(shot.isNew || shot.problem != nil ? 1 : 0.4)
                .clipShape(.rect(cornerRadius: 6))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .disabled(!shot.isNew)
        .accessibilityLabel(shot.isVideo ? Text("Video \(shot.name)") : Text(shot.name))
        .accessibilityValue(shot.problem ?? (shot.isNew ? "" : String(localized: "Already in the library")))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .task {
            guard image == nil, shot.problem == nil, let review = importer.review else { return }
            // (no picture is no reason to stop an import: the cell stays empty)
            image = if shot.isVideo {
                try? await VideoFrames.image(of: URL(filePath: shot.files[0].path), longEdge: 320)
            } else {
                try? await library.engine?.candidateThumbnail(review, shot.id, longEdge: 320)
            }
        }
    }
}
