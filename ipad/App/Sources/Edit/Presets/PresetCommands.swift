import Foundation

/// A preset or profile, as `presets.list` and `profiles.list` have it.
nonisolated struct LookItem: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let group: String
    let favorite: Bool
    var builtin: Bool?
    var imported: Bool?
    /// Made for this camera only.
    var camera: String?
    var cameraModel: String?
    /// What a person has to know about it: not all of it can be used, who measured it…
    var note: String?

    var isOwnPreset: Bool { builtin == false }
}

nonisolated struct LookGroup: Equatable, Identifiable, Sendable {
    let name: String
    let looks: [LookItem]
    var id: String { name }

    /// In the engine's order; favourites are repeated in a group of their own at the top.
    static func groups(of looks: [LookItem], favorites: String, matching search: String = "") -> [LookGroup] {
        let shown = search.isEmpty ? looks : looks.filter { $0.name.localizedStandardContains(search) || $0.group.localizedStandardContains(search) }
        var names: [String] = []
        for look in shown where !names.contains(look.group) { names.append(look.group) }
        let starred = shown.filter(\.favorite)
        return (starred.isEmpty ? [] : [LookGroup(name: favorites, looks: starred)]) + names.map { name in LookGroup(name: name, looks: shown.filter { $0.group == name }) }
    }
}

/// `preset.import` and `profile.import`.
nonisolated struct LookImport: Decodable, Sendable {
    let imported: [JSON]
    var skipped: [JSON]?
    var failed: [[JSON]]?
    /// Local adjustments, which became mask effects.
    var effects: [JSON]?
    /// Profiles found among presets.
    var lookProfiles: [JSON]?

    /// What to tell the person: how many arrived, and every file that did not.
    var report: String {
        var lines = [String(localized: "\(imported.count) imported.")]
        if let n = lookProfiles?.count, n > 0 { lines.append(String(localized: "\(n) of the files were profiles; they are under Profiles.")) }
        if let n = effects?.count, n > 0 { lines.append(String(localized: "\(n) became mask effects.")) }
        let left = (failed ?? []) + (skipped ?? []).map { $0.array.isEmpty ? [$0] : $0.array }
        if !left.isEmpty { lines.append(String(localized: "Not imported:") + "\n" + failures(left)) }
        return lines.joined(separator: "\n")
    }
}

nonisolated extension Call {
    static let presets = Call("presets.list")
    static let profiles = Call("profiles.list")
    /// `amount` in percent, 0 to 200.
    static func applyPreset(_ id: String, amount: Double = 100, to photo: UInt64) -> Call {
        Call("preset.apply", ["id": JSON(id), "amount": JSON(amount), "ids": JSON([photo])])
    }
    static func createPreset(_ name: String, in group: String, _ settings: [SettingsGroup]) -> Call {
        Call("preset.create", ["name": JSON(name), "group": JSON(group), "groups": JSON(settings.map(\.rawValue))])
    }
    static func updatePreset(_ id: String) -> Call { Call("preset.update", ["id": JSON(id)]) }
    static func renamePreset(_ id: String, _ name: String) -> Call { Call("preset.rename", ["id": JSON(id), "name": JSON(name)]) }
    static func movePreset(_ id: String, to group: String) -> Call { Call("preset.move", ["id": JSON(id), "group": JSON(group)]) }
    static func deletePreset(_ id: String) -> Call { Call("preset.delete", ["id": JSON(id)]) }
    static func favoritePreset(_ id: String, _ on: Bool) -> Call { Call("preset.favorite", ["id": JSON(id), "favorite": JSON(on)]) }
    static func renamePresetGroup(_ name: String, _ new: String) -> Call { Call("preset.renameGroup", ["name": JSON(name), "to": JSON(new)]) }
    static func deletePresetGroup(_ name: String, holding ids: [String]) -> Call { Call("preset.deleteGroup", ["name": JSON(name), "expect": JSON(ids)]) }
    static func importPresets(_ paths: [String]) -> Call { Call("preset.import", ["paths": JSON(paths)]) }
    /// `ids` or a whole `group`.
    static func exportPresets(ids: [String]? = nil, group: String? = nil, to path: String) -> Call {
        var p: [String: JSON] = ["path": JSON(path)]
        if let ids { p["ids"] = JSON(ids) }
        if let group { p["group"] = JSON(group) }
        return Call("preset.export", p)
    }

    static func favoriteProfile(_ id: String, _ on: Bool) -> Call { Call("profile.favorite", ["id": JSON(id), "favorite": JSON(on)]) }
    static func importProfiles(_ paths: [String]) -> Call { Call("profile.import", ["paths": JSON(paths)]) }
    static func renameProfile(_ id: String, _ name: String) -> Call { Call("profile.renameImported", ["id": JSON(id), "name": JSON(name)]) }
    static func deleteProfile(_ id: String) -> Call { Call("profile.deleteImported", ["id": JSON(id)]) }
}
