import LightCraftBridge
import SwiftUI

/// The parts of the app that are no list of photos, at the top of the sidebar.
struct SidebarPlaces: View {
    @Environment(Router.self) private var router

    var body: some View {
        Section {
            place(.people, "People", "person.2")
            place(.map, "Map", "map")
        }
    }

    private func place(_ place: Router.Place, _ title: LocalizedStringKey, _ symbol: String) -> some View {
        Button {
            router.path = []
            router.place = place
        } label: {
            Label { Text(title).foregroundStyle(Color.primary) } icon: { Image(systemName: symbol).foregroundStyle(.tint) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(router.place == place ? RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemFill)) : nil)
        .accessibilityAddTraits(router.place == place ? .isSelected : [])
        .accessibilityIdentifier("place-\(place.rawValue)")
    }
}

/// Shows that something runs in the background, what, and stops it.
struct ActivityButton: View {
    @Environment(LibraryModel.self) private var library
    @State private var isOpen = false

    var body: some View {
        if !library.tasks.isEmpty {
            Button { isOpen = true } label: {
                Label { Text("\(library.tasks.count) running") } icon: { Image(systemName: "progress.indicator").symbolEffect(.variableColor.iterative, isActive: true) }
                    .labelStyle(.titleAndIcon)
            }
            .popover(isPresented: $isOpen) { ActivityList().frame(minWidth: 340, idealWidth: 380).presentationCompactAdaptation(.popover) }
            .accessibilityIdentifier("activity")
        }
    }
}

struct ActivityList: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if library.tasks.isEmpty { Text("Nothing is running.").foregroundStyle(Design.quiet) }
            ForEach(library.tasks, id: \.id) { task in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(translated(task.label)).font(.headline)
                        if task.waiting {
                            Text("Waiting").font(.footnote).foregroundStyle(Design.quiet)
                        } else if task.total > 0 {
                            ProgressView(value: Double(min(task.done, task.total)), total: Double(task.total))
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                        if !task.detail.isEmpty { Text(verbatim: task.detail).font(.footnote).foregroundStyle(Design.quiet).lineLimit(1) }
                    }
                    if task.cancellable {
                        Button("Stop", systemImage: "xmark.circle.fill") { library.run(.stopTask(task.id)) }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Design.quiet)
                            .frame(width: Design.row, height: Design.row).contentShape(.rect)
                            .disabled(task.cancelling)
                    }
                }
            }
            if library.tasks.count(where: \.cancellable) > 1 { Button("Stop All", role: .destructive) { library.run(.stopAllTasks) }.frame(minHeight: Design.row) }
        }
        .padding()
    }
}
