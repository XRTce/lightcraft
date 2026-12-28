import LightCraftBridge
import MapKit
import SwiftUI

/// Where the photos were taken: a small map, the names of the place, and setting it by hand.
struct PlaceSection: View {
    let info: PhotoInfo
    let ids: [UInt64]
    @Environment(LibraryModel.self) private var library
    @State private var picking = false
    @State private var asksToDownload = false
    @State private var filling = false

    var body: some View {
        PanelSection(String(localized: "Place"), id: "info.place", isOpen: true) {
            VStack(alignment: .leading, spacing: 4) {
                if !info.places.isEmpty {
                    Map(initialPosition: .automatic, interactionModes: []) {
                        ForEach(Array(info.places.enumerated()), id: \.offset) { _, place in
                            Marker("", systemImage: "photo", coordinate: place.coordinate)
                        }
                    }
                    .frame(height: 150)
                    .clipShape(.rect(cornerRadius: 10))
                    .accessibilityLabel("Map with the photos’ places")
                    if info.placed < info.count { Text("\(Int(info.count - info.placed)) photos have no place.").font(.caption).foregroundStyle(.secondary) }
                }
                HStack {
                    Button(info.placed == 0 ? "Choose Place…" : "Change Place…", systemImage: "mappin.and.ellipse") { picking = true }
                        .accessibilityIdentifier("info-place")
                    Spacer()
                    if info.placed > 0 {
                        Menu {
                            Button("Fill In Place Names", systemImage: "text.badge.plus") { Task { await fill() } }
                            Button("Remove Place", systemImage: "trash", role: .destructive) { library.run(.removePlace(of: ids)) }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: Design.row, height: Design.row).contentShape(.rect)
                        }
                        .accessibilityLabel("More for Place")
                    }
                }
                .font(.subheadline)
                .frame(minHeight: Design.row)
                if filling { ProgressView("Filling in place names…") }
                ForEach([("location", "Location"), ("city", "City"), ("state", "State or Province"), ("country", "Country")] as [(String, LocalizedStringResource)], id: \.0) { id, title in
                    if let field = info.texts.first(where: { $0.id == id }) { InfoTextField(title: String(localized: title), field: field, ids: ids) }
                }
            }
        }
        .sheet(isPresented: $picking) { PlacePicker(start: info.places.first?.coordinate, ids: ids) }
        .confirmationDialog("Download Place Names?", isPresented: $asksToDownload, titleVisibility: .visible) {
            Button("Download") { Task { await download() } }
        } message: {
            Text("The list of towns (3 MB, from GeoNames, CC BY 4.0) is kept on this iPad. Your photos and where they were taken are not sent anywhere.")
        }
    }

    private nonisolated struct Status: Decodable, Sendable { let downloaded: Bool; let downloading: Bool; let lastError: String? }
    private nonisolated struct Filled: Decodable, Sendable { let looked: Int; let found: Int }

    private func fill() async {
        guard let status = await library.ask(.placeNames, as: Status.self) else { return }
        guard status.downloaded else {
            asksToDownload = true
            return
        }
        filling = true
        let result = await library.ask(.fillPlaceNames(of: ids), as: Filled.self)
        filling = false
        if let result, result.found < result.looked {
            library.failure = String(localized: "No town is near \(result.looked - result.found) of the photos. Their place names are unchanged.")
        }
    }

    private func download() async {
        filling = true
        await library.run(.downloadPlaceNames).value
        var status = await library.ask(.placeNames, as: Status.self)
        while status?.downloading == true, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            status = await library.ask(.placeNames, as: Status.self)
        }
        filling = false
        if status?.downloaded == true { await fill() }
        else if library.failure == nil { library.failure = status?.lastError ?? String(localized: "The place names were not downloaded.") }
    }
}

extension Place {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// A map to move under a pin in its middle.
struct PlacePicker: View {
    let start: CLLocationCoordinate2D?
    let ids: [UInt64]
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .automatic
    @State private var centre: CLLocationCoordinate2D?
    @State private var search = ""

    var body: some View {
        NavigationStack {
            Map(position: $camera)
                .mapControls { MapCompass() }
                .onMapCameraChange(frequency: .continuous) { centre = $0.region.center }
                .overlay {
                    Image(systemName: "mappin").font(.largeTitle).foregroundStyle(.red).shadow(radius: 2).offset(y: -16).allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .searchable(text: $search, prompt: "Place or Address")
                .onSubmit(of: .search) { Task { await find() } }
                .navigationTitle("Choose Place")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Set Place") {
                            if let centre { library.run(.setPlace(latitude: centre.latitude, longitude: centre.longitude, of: ids)) }
                            dismiss()
                        }
                        .disabled(centre == nil)
                    }
                }
        }
        .presentationSizing(.page)
        .onAppear {
            if let start { camera = .region(MKCoordinateRegion(center: start, latitudinalMeters: 2000, longitudinalMeters: 2000)) }
        }
    }

    private func find() async {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = search
        await library.report {
            let found = try await MKLocalSearch(request: request).start()
            camera = .region(found.boundingRegion)
        }
    }
}
