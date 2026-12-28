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
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .listRowBackground(router.place == place ? RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemFill)) : nil)
        .accessibilityAddTraits(router.place == place ? .isSelected : [])
        .accessibilityIdentifier("place-\(place.rawValue)")
    }
}
