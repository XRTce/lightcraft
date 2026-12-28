import Foundation

extension LibraryModel {
    /// Run commands one after another. What an engine answer says was left out is told to the person.
    func perform(_ calls: [Call]) {
        Task {
            for call in calls {
                guard let answer = await ask(call, as: JSON.self) else { return }
                if let text = leftOut(by: call, answer) { failure = text }
            }
        }
    }

    /// `ids` `nil`: the engine's selection.
    func target(_ ids: [UInt64]?, active: UInt64, isMissing: Bool = false) -> PhotoTarget {
        var target = PhotoTarget(ids: ids, count: ids?.count ?? state.selection.ids.count, active: active)
        if let photo = photos.first(where: { $0.id == active }) {
            target.rating = Int(photo.rating)
            target.flag = photo.flag == .pick ? "pick" : photo.flag == .reject ? "reject" : "none"
            target.label = photo.label
            target.isStacked = photo.stacked
            target.isInBurst = photo.burst != nil
            target.isRaw = photo.raw
        }
        target.isMissing = isMissing
        target.targetName = targetAlbum.flatMap { albums.find($0)?.name }
        target.canPaste = state.clipboard
        target.isDeleted = PhotoSource(state) == .recentlyDeleted
        target.album = ordinaryAlbum
        target.albums = albums.flattened.filter(\.isOrdinary).map { ($0.id, $0.name) }
        return target
    }

    /// The album on screen, unless it is a smart one or a folder.
    var ordinaryAlbum: UInt64? {
        guard case .album(let id) = PhotoSource(state), albums.find(id)?.isOrdinary == true else { return nil }
        return id
    }
}

nonisolated func leftOut(by call: Call, _ answer: JSON) -> String? {
    func count(_ key: String) -> Int { answer[key].double.map { Int($0) } ?? answer[key].array.count }
    switch call.id {
    case "develop.matchExposure" where count("skipped") > 0:
        return String(localized: "\(count("skipped")) photos were not changed: they don't say how they were exposed.")
    case "develop.paste", "develop.sync", "develop.pastePrevious":
        var parts: [String] = []
        if count("notMeasured") > 0 { parts.append(String(localized: "\(count("notMeasured")) film negatives could not be measured.")) }
        if count("keptOwnProfile") > 0 {
            parts.append(String(localized: "\(count("keptOwnProfile")) photos kept their own profile, because the copied one is made for another camera."))
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    case "album.addPhotos" where count("skipped") > 0:
        return String(localized: "\(count("skipped")) photos are not in the library yet and were not added.")
    case "folder.synchronize" where count("failed") > 0:
        return String(localized: "\(count("failed")) files could not be read.")
    case "folder.synchronize" where ["imported", "relinked", "removed", "read"].allSatisfy { count($0) == 0 }:
        return String(localized: "Nothing has changed in this folder.")
    case "photo.reload" where count("failed") > 0:
        return String(localized: "\(count("failed")) files could not be read.")
    default: return nil
    }
}
