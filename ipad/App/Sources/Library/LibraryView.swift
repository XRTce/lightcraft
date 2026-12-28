import LightCraftBridge
import SwiftUI

/// The grid with everything around it: search, filter, choosing photos, culling.
struct LibraryView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(Router.self) private var router
    @AppStorage("grid.style") private var style = GridStyle.justified
    @AppStorage("grid.size") private var size = 200.0
    @State private var isSelecting = false
    @State private var stacked: Set<UInt64> = []
    @State private var missing: Set<UInt64> = []
    @Environment(StorageModel.self) private var storage
    @State private var search = ""
    @State private var isSearching = false
    @State private var isFiltering = false
    @State private var purpose: SettingsPurpose?
    @State private var culling: CullStart?
    @State private var assists = false
    @State private var deleting: Deleting?

    private struct Deleting { var ids: [UInt64]?; var count: Int }

    var body: some View {
        @Bindable var router = router
        content
            // (inside the title and toolbar: around them, it keeps both from the navigation bar)
            .inspector(isPresented: $router.showsInfo) { InfoPanel().inspectorColumnWidth(min: 280, ideal: 320, max: 420) }
            .navigationTitle(isSelecting ? String(localized: "\(library.state.selection.ids.count) Selected") : library.state.sourceLabel)
            .navigationSubtitle(isSelecting ? "" : String(localized: "\(library.photos.count) photos"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .importsPhotos()
            .modifier(LibrarySearch(text: $search, isPresented: $isSearching))
            .sheet(item: $purpose) { SettingsChooser(purpose: $0) }
            .sheet(isPresented: $assists) { AssistedCullingView(photos: chosenOrAll) }
            .fullScreenCover(item: $culling) { start in
                CullView(library: library, photos: start.photos) { router.edit($0) }
            }
            .confirmationDialog(
                "Delete Permanently?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, titleVisibility: .visible, presenting: deleting
            ) { photos in
                Button("Remove \(photos.count) Photos from the Library", role: .destructive) { library.run(.deletePermanently(photos.ids)) }
            } message: { _ in
                Text("Their edits are lost. The files stay in Files.")
            }
            .background { if usesKeys { keys } }
            .task(id: MarksChange(library, storage)) { await readMarks() }
            // Commands work on every selected photo, so the person always sees which these are.
            .onChange(of: library.state.selection.ids.count > 1, initial: true) { _, several in if several { isSelecting = true } }
    }

    // MARK: Grid

    private var content: some View {
        PhotoGrid(
            library: library, contents: contents, onSelecting: { isSelecting = $0 }, onSize: { size = $0 }, onOpen: router.edit,
            menu: { ids, active in PhotoActions.sections(for: library.target(ids, active: active, stacked: stacked)) }, perform: perform
        )
        .ignoresSafeArea()
        .overlay { if library.engine != nil, library.photos.isEmpty { nothing } }
        .safeAreaInset(edge: .top, spacing: 0) { bars }
        .safeAreaInset(edge: .bottom, spacing: 0) { if isSelecting { SelectionBar(perform: perform, stacked: stacked) } }
    }

    private var contents: PhotoGrid.Contents {
        // (read here, so that a new version alone also updates the grid)
        let (all, each) = (library.version, library.versions)
        return PhotoGrid.Contents(
            engine: library.engine, photos: library.photos, groups: library.groups, selection: library.state.selection, source: PhotoSource(library.state),
            version: { all + each[$0, default: 0] }, stacked: stacked, missing: missing, standIns: storage.standIns, orderedAlbum: library.ordinaryAlbum, style: style, size: size,
            isSelecting: isSelecting)
    }

    private var bars: some View {
        VStack(spacing: 0) {
            FilterBar { isFiltering = true }
            if PhotoSource(library.state) == .recentlyDeleted { RecentlyDeletedBar() }
        }
    }

    @ViewBuilder
    private var nothing: some View {
        let isFiltered = !FilterText.chips(library.state.filter).isEmpty || library.state.filter["text"].string?.isEmpty == false
        if isFiltered {
            ContentUnavailableView {
                Label("No Matching Photos", systemImage: "line.3.horizontal.decrease")
            } actions: {
                Button("Clear Filters") { search = ""; library.run(.clearFilter) }.buttonStyle(.glass)
            }
        } else if PhotoSource(library.state) == .all {
            ContentUnavailableView("No Photos", systemImage: "photo.on.rectangle", description: Text("Import photos from a card, a drive or Files."))
        } else {
            ContentUnavailableView("Nothing Here", systemImage: "photo.on.rectangle")
        }
    }

    // MARK: Marks

    /// Which photos are in stacks or have lost their file: asked again when an undo step or another view may have changed it.
    private struct MarksChange: Equatable {
        var count: Int, undo: String?, source: String, isOpen: Bool, offline: Int

        init(_ library: LibraryModel, _ storage: StorageModel) {
            (count, undo, offline) = (library.photos.count, library.history.undo, storage.offline.count)
            (source, isOpen) = (library.state.sourceLabel, library.engine != nil)
        }
    }

    private nonisolated struct Page: Decodable, Sendable {
        nonisolated struct Row: Decodable, Sendable { let id: UInt64 }
        let photos: [Row]
    }

    private func readMarks() async {
        // (while photos are being rated one after another there is nothing new to read)
        guard library.engine != nil, (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        if let page: Page = await library.ask(.stackedPhotos) { stacked = Set(page.photos.map(\.id)) }
        if let rows: [Page.Row] = await library.ask(.missingPhotos) { missing = Set(rows.map(\.id)) }
    }

    // MARK: Actions

    private var sections: [PhotoActionSection] {
        guard let active = library.state.selection.active, !library.state.selection.ids.isEmpty else { return [] }
        return PhotoActions.sections(for: library.target(nil, active: active, stacked: stacked))
    }

    private var chosenOrAll: [GridPhoto] {
        guard library.state.selection.ids.count > 1 else { return library.photos }
        let chosen = Set(library.state.selection.ids)
        return library.photos.filter { chosen.contains($0.id) }
    }

    private func perform(_ effect: PhotoAction.Effect) {
        switch effect {
        case .run(let calls): library.perform(calls)
        case .edit(let photo): router.edit(photo)
        case .compare: culling = CullStart(photos: library.photos.map(\.id).filter(Set(library.state.selection.ids).contains))
        case .chooseSettings(let purpose): self.purpose = purpose
        case .deletePermanently(let ids): deleting = Deleting(ids: ids, count: ids?.count ?? library.state.selection.ids.count)
        }
    }

    private func setSelecting(_ on: Bool) {
        isSelecting = on
        if on { library.run(.selectNone) } else if library.state.selection.ids.count > 1, let active = library.state.selection.active {
            library.run(.select([active]))
        }
    }

    /// Letters type while a text field is in use.
    private var usesKeys: Bool { !isSearching && !isFiltering && purpose == nil && !assists && culling == nil && router.path.isEmpty }

    private var keys: some View {
        ZStack {
            if !library.state.selection.ids.isEmpty {
                CullKeys()
                PhotoActionKeys(sections: sections, perform: perform)
            }
            Button("Select All") { isSelecting = true; library.run(.selectAll) }.keyboardShortcut("a").invisibleKeys()
            Button("Deselect All") { setSelecting(false) }.keyboardShortcut("a", modifiers: [.command, .shift]).invisibleKeys()
            Button("Go Through Photos") { cull() }.keyboardShortcut("e", modifiers: []).invisibleKeys()
            Button("Find") { isSearching = true }.keyboardShortcut("f").invisibleKeys()
        }
    }

    private func cull() {
        guard let photo = library.state.selection.active ?? library.photos.first?.id else { return }
        // (the active photo may be hidden by the filter)
        culling = CullStart(photos: [library.photos.contains { $0.id == photo } ? photo : library.photos.first?.id ?? photo])
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Go Through Photos", systemImage: "rectangle.on.rectangle.angled") { cull() }
                .disabled(library.photos.isEmpty)
                .accessibilityIdentifier("cull")
            Button("Filter", systemImage: FilterText.chips(library.state.filter).isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") {
                isFiltering = true
            }
            .popover(isPresented: $isFiltering) { FilterPanel() }
            .accessibilityIdentifier("filter")
            SortMenu(style: $style)
            Button("Info", systemImage: "info.circle") { router.showsInfo.toggle() }.accessibilityIdentifier("info")
            more
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button(isSelecting ? "Done" : "Select") { setSelecting(!isSelecting) }
                .disabled(library.photos.isEmpty && !isSelecting)
                .accessibilityIdentifier("select")
        }
    }

    private var more: some View {
        Menu("More", systemImage: "ellipsis") {
            Section {
                Button(library.history.undo.map { String(localized: "Undo \($0)") } ?? String(localized: "Undo"), systemImage: "arrow.uturn.backward") { library.run(.undo) }
                    .disabled(library.history.undo == nil)
                    .keyboardShortcut("z")
                Button(library.history.redo.map { String(localized: "Redo \($0)") } ?? String(localized: "Redo"), systemImage: "arrow.uturn.forward") { library.run(.redo) }
                    .disabled(library.history.redo == nil)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            Section {
                Button("Find Blurred and Similar…", systemImage: "camera.metering.spot") { assists = true }.disabled(library.photos.isEmpty)
                if let active = library.state.selection.active {
                    Button("Show Similar Photos", systemImage: "square.on.square.dashed") { library.run(.findSimilar(to: active)) }
                }
                Menu("Stacks", systemImage: "square.stack.3d.up") {
                    Button("Stack Photos Taken Within 10 Seconds") { library.run(.autoStack(gap: 10)) }
                    Button("Stack Photos Taken Within a Minute") { library.run(.autoStack(gap: 60)) }
                    Button("Expand All") { library.run(.expandStacks) }.disabled(stacked.isEmpty)
                    Button("Collapse All") { library.run(.collapseStacks) }.disabled(stacked.isEmpty)
                }
            }
        }
        .accessibilityIdentifier("more")
    }
}

/// What to do with the chosen photos.
private struct SelectionBar: View {
    @Environment(LibraryModel.self) private var library
    let perform: (PhotoAction.Effect) -> Void
    let stacked: Set<UInt64>

    var body: some View {
        let ids = library.state.selection.ids
        HStack(spacing: 4) {
            Button("Select All") { library.run(.selectAll) }.accessibilityIdentifier("select-all")
            Spacer(minLength: 8)
            if let active = library.state.selection.active, !ids.isEmpty {
                let sections = PhotoActions.sections(for: library.target(nil, active: active, stacked: stacked))
                ExportButton(photos: ids).labelStyle(.iconOnly).frame(minWidth: Design.row, minHeight: Design.row)
                Button("Compare", systemImage: "rectangle.split.2x1") { perform(.compare) }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: Design.row, minHeight: Design.row)
                    .disabled(ids.count < 2)
                    .accessibilityIdentifier("compare")
                Menu("Actions", systemImage: "ellipsis.circle") {
                    PhotoActionItems(sections: sections, perform: perform)
                    if ids.count > 1 { Section { MergeMenu(photos: ids) } }
                }
                .frame(minHeight: Design.row)
                .accessibilityIdentifier("actions")
                if PhotoSource(library.state) != .recentlyDeleted {
                    Button("Delete", systemImage: "trash", role: .destructive) { library.run(.delete(nil)) }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: Design.row, minHeight: Design.row)
                        .accessibilityIdentifier("delete-selected")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .glassEffect(in: .capsule)
        .padding(.horizontal, Design.margin)
        .padding(.bottom, 8)
        .frame(maxWidth: 640)
    }
}

/// The system's search field. It knows the engine's search words (`rating:>=3`, `iso:>800`, `keyword:"blue hour"`…).
private struct LibrarySearch: ViewModifier {
    @Environment(LibraryModel.self) private var library
    @Binding var text: String
    @Binding var isPresented: Bool
    @State private var keywords: [FilterPanel.Keyword] = []

    func body(content: Content) -> some View {
        let sought = library.state.filter["text"].string ?? ""
        content
            .searchable(text: $text, isPresented: $isPresented, placement: .toolbar, prompt: "Names, keywords, places, cameras")
            .searchSuggestions {
                ForEach(suggestions) { keyword in
                    Label("\(keyword.path.replacing("|", with: " › ")) (\(keyword.count))", systemImage: "tag").searchCompletion("keyword:\"\(keyword.path)\"")
                }
            }
            .textInputAutocapitalization(.never)
            .task(id: text) {
                guard text != sought, (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
                library.run(.filter(["text": JSON(text)]))
            }
            .onChange(of: sought) { if !isPresented, text != sought { text = sought } }
            .onChange(of: isPresented) { if isPresented { Task { keywords = (await library.ask(.keywords, as: [FilterPanel.Keyword].self) ?? []).flatMap(\.all) } } }
    }

    private var suggestions: [FilterPanel.Keyword] {
        guard !text.isEmpty, !text.contains(":") else { return [] }
        return Array(keywords.filter { $0.path.localizedStandardContains(text) }.prefix(8))
    }
}
