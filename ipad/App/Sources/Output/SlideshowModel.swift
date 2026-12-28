import Foundation

/// `slideshow.playback`: how long slides stay and how they change. Saved with the library.
nonisolated struct SlideshowPlayback: Decodable, Equatable, Sendable {
    var slideDuration = 4.0
    var fadeDuration = 1.0
    var randomOrder = false
    var `repeat` = true
    var manual = false
}

/// The order of the slides and where the show is.
nonisolated struct SlideOrder: Equatable, Sendable {
    private(set) var photos: [UInt64]
    private(set) var index = 0
    private let original: [UInt64]

    init(_ photos: [UInt64]) {
        self.photos = photos
        original = photos
    }

    var current: UInt64? { photos.indices.contains(index) ? photos[index] : nil }

    /// The slide `steps` away; `nil` past the end of a show that does not repeat.
    func photo(_ steps: Int, repeats: Bool) -> UInt64? { place(steps, repeats).map { photos[$0] } }

    /// `false`: the show is over.
    mutating func move(_ steps: Int, repeats: Bool) -> Bool {
        guard let new = place(steps, repeats) else { return false }
        index = new
        return true
    }

    private func place(_ steps: Int, _ repeats: Bool) -> Int? {
        guard !photos.isEmpty else { return nil }
        let new = index + steps
        if photos.indices.contains(new) { return new }
        return repeats ? ((new % photos.count) + photos.count) % photos.count : nil
    }

    /// The slide on screen stays.
    mutating func shuffle(_ on: Bool) {
        let shown = current
        photos = on ? original.shuffled() : original
        index = shown.flatMap(photos.firstIndex(of:)) ?? 0
    }
}
