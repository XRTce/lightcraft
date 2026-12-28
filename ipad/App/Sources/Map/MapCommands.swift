import Foundation

nonisolated extension Call {
    /// The photos of the current view that have a place.
    static let placedPhotos = Call("map.filterPhotos", ["mode": "tagged"])
    static func showOnly(_ ids: [UInt64]) -> Call { Call("library.filter", ["only": JSON(ids)]) }
}
