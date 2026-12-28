import LightCraftBridge
import MapKit
import SwiftUI

/// The photos of the current view on a map. Pins gather when they are close; a tap shows what is there.
struct PhotoMapView: View {
    /// Shows the photos chosen here in the grid; the view that opened this one leaves it.
    let showPhotos: () -> Void
    @Environment(LibraryModel.self) private var library
    @State private var placed: [PlacedPhoto]?
    @State private var chosen: [UInt64] = []

    private nonisolated struct Answer: Decodable, Sendable { let photos: [PlacedPhoto] }

    var body: some View {
        ClusterMap(photos: placed ?? [], engine: library.engine) { chosen = $0 }
            .ignoresSafeArea(edges: .bottom)
            .overlay {
                if placed?.isEmpty == true {
                    ContentUnavailableView("No Places", systemImage: "mappin.slash", description: Text("None of these photos knows where it was taken. You can choose a place in Info."))
                        .background(.background)
                }
            }
            .safeAreaInset(edge: .bottom) { if !chosen.isEmpty { strip } }
            .navigationTitle("Map")
            .navigationBarTitleDisplayMode(.inline)
            // (the map itself comes from Apple; it is told the region on screen, never the photos)
            .task(id: library.photos.count) {
                placed = await library.ask(.placedPhotos, as: Answer.self)?.photos ?? []
                chosen = []
            }
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(chosen.count) photos").font(.headline)
                Spacer()
                Button("Show in Grid") {
                    library.run(.showOnly(chosen))
                    showPhotos()
                }
                .accessibilityIdentifier("map-show")
                Button("Close", systemImage: "xmark") { chosen = [] }.labelStyle(.iconOnly).frame(width: Design.row, height: Design.row)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(chosen, id: \.self) { MapThumbnail(photo: $0) }
                }
            }
            .frame(height: 100)
        }
        .padding()
        .glassEffect(in: .rect(cornerRadius: 24))
        .padding()
    }
}

nonisolated struct PlacedPhoto: Decodable, Equatable, Sendable { let id: UInt64; let lat: Double; let lon: Double }

private struct MapThumbnail: View {
    let photo: UInt64
    @Environment(LibraryModel.self) private var library
    @Environment(Router.self) private var router
    @State private var image: CGImage?

    var body: some View {
        Button { router.edit(photo) } label: {
            Color(.secondarySystemBackground)
                .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
                .frame(width: 100, height: 100)
                .clipShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(library.photos.first { $0.id == photo }?.name ?? "")
        .task(id: library.version(of: photo)) { image = try? await library.engine?.thumbnail(photo, longEdge: 256) }
    }
}

/// `MKMapView`, because SwiftUI's map does not gather pins.
private struct ClusterMap: UIViewRepresentable {
    let photos: [PlacedPhoto]
    let engine: Engine?
    let choose: ([UInt64]) -> Void

    final class Pin: NSObject, MKAnnotation {
        let photo: UInt64
        let coordinate: CLLocationCoordinate2D
        init(_ p: PlacedPhoto) {
            photo = p.id
            coordinate = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsCompass = true
        map.showsScale = true
        map.register(PhotoPinView.self, forAnnotationViewWithReuseIdentifier: MKMapViewDefaultAnnotationViewReuseIdentifier)
        map.register(PhotoPinView.self, forAnnotationViewWithReuseIdentifier: MKMapViewDefaultClusterAnnotationViewReuseIdentifier)
        map.accessibilityIdentifier = "photo-map"
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.choose = choose
        context.coordinator.engine = engine
        guard context.coordinator.shown != photos else { return }
        context.coordinator.shown = photos
        map.removeAnnotations(map.annotations)
        let pins = photos.map(Pin.init)
        map.addAnnotations(pins)
        if !pins.isEmpty { map.showAnnotations(pins, animated: false) }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var shown: [PlacedPhoto] = []
        var engine: Engine?
        var choose: ([UInt64]) -> Void = { _ in }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            guard !(annotation is MKUserLocation) else { return nil }
            let id = annotation is MKClusterAnnotation ? MKMapViewDefaultClusterAnnotationViewReuseIdentifier : MKMapViewDefaultAnnotationViewReuseIdentifier
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: id, for: annotation)
            (view as? PhotoPinView)?.show(photos(of: annotation), engine: engine)
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: any MKAnnotation) {
            choose(photos(of: annotation))
            mapView.deselectAnnotation(annotation, animated: false)
        }

        private func photos(of annotation: any MKAnnotation) -> [UInt64] {
            if let cluster = annotation as? MKClusterAnnotation { return cluster.memberAnnotations.compactMap { ($0 as? Pin)?.photo } }
            return (annotation as? Pin).map { [$0.photo] } ?? []
        }
    }
}

/// A photo's picture as its pin, with a count when it stands for several.
private final class PhotoPinView: MKAnnotationView {
    private let picture = UIImageView()
    private let count = UILabel()
    private var loading: Task<Void, Never>?

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 56, height: 56)
        picture.frame = bounds
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.backgroundColor = .secondarySystemBackground
        picture.layer.cornerRadius = 10
        picture.layer.borderWidth = 2
        picture.layer.borderColor = UIColor.white.cgColor
        count.font = .preferredFont(forTextStyle: .caption1)
        count.textColor = .white
        count.backgroundColor = .tintColor
        count.textAlignment = .center
        count.layer.cornerRadius = 10
        count.clipsToBounds = true
        addSubview(picture)
        addSubview(count)
        collisionMode = .rectangle
        clusteringIdentifier = "photo"
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("made in code") }

    override func prepareForReuse() {
        super.prepareForReuse()
        loading?.cancel()
        picture.image = nil
    }

    func show(_ photos: [UInt64], engine: Engine?) {
        clusteringIdentifier = "photo"
        displayPriority = .required
        count.isHidden = photos.count < 2
        count.text = photos.count.formatted()
        let width = max(20, count.intrinsicContentSize.width + 10)
        count.frame = CGRect(x: bounds.width - width + 8, y: -8, width: width, height: 20)
        accessibilityLabel = String(localized: "\(photos.count) photos")
        guard let first = photos.first, let engine else { return }
        loading = Task { [weak self] in
            guard let image = try? await engine.thumbnail(first, longEdge: 192), !Task.isCancelled else { return }
            self?.picture.image = UIImage(cgImage: image)
        }
    }
}
