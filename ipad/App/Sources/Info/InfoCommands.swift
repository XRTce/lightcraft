import Foundation

nonisolated extension Call {
    static func setInfo(_ field: String, to value: JSON, of ids: [UInt64]) -> Call { Call("photo.setMeta", ["ids": JSON(ids), field: value]) }
    static func addKeywords(_ keywords: [String], to ids: [UInt64]) -> Call { setInfo("addKeywords", to: JSON(keywords), of: ids) }
    static func removeKeyword(_ keyword: String, from ids: [UInt64]) -> Call { setInfo("removeKeywords", to: JSON([keyword]), of: ids) }
    /// Answers with a list of keywords.
    static func suggestKeywords(_ typed: String, for ids: [UInt64]) -> Call {
        Call("keyword.suggest", ["prefix": JSON(typed), "ids": JSON(ids), "limit": 10])
    }

    static let copyInfo = Call("photo.copyMetadata")
    static func pasteInfo(to ids: [UInt64]) -> Call { Call("photo.pasteMetadata", ["ids": JSON(ids)]) }
    static let infoPresets = Call("metadata.presets")
    static func applyInfoPreset(_ name: String, to ids: [UInt64]) -> Call { Call("metadata.applyPreset", ["name": JSON(name), "ids": JSON(ids)]) }
    /// Of the active photo: copyright, creator and place.
    static func saveInfoPreset(_ name: String) -> Call { Call("metadata.savePreset", ["name": JSON(name)]) }
    static func deleteInfoPreset(_ name: String) -> Call { Call("metadata.deletePreset", ["name": JSON(name)]) }

    /// The first photo gets `time` (local time of the camera); the others move by as much.
    static func setCaptureTime(_ time: String, of ids: [UInt64]) -> Call { Call("photo.setCaptureTime", ["ids": JSON(ids), "time": JSON(time)]) }
    static func shiftCaptureTime(seconds: Int, of ids: [UInt64]) -> Call { Call("photo.setCaptureTime", ["ids": JSON(ids), "shift": JSON(seconds)]) }

    static func setPlace(latitude: Double, longitude: Double, of ids: [UInt64]) -> Call {
        Call("photo.setGps", ["ids": JSON(ids), "lat": JSON(latitude), "lon": JSON(longitude)])
    }
    static func removePlace(of ids: [UInt64]) -> Call { Call("photo.removeGps", ["ids": JSON(ids)]) }
    static let placeNames = Call("metadata.placeNamesStatus")
    static let downloadPlaceNames = Call("metadata.downloadPlaceNames")
    static func fillPlaceNames(of ids: [UInt64]) -> Call { Call("metadata.reverseGeocode", ["ids": JSON(ids)]) }
    static func allInfo(of id: UInt64) -> Call { Call("photo.allMetadata", ["id": JSON(id)]) }
}
