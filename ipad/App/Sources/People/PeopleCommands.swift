import Foundation

nonisolated extension Call {
    static let faceModels = Call("faces.models.list")
    /// Only after the person has seen the model's terms and accepted them.
    static func downloadFaceModel(_ id: String) -> Call { Call("faces.models.download", ["id": JSON(id), "acknowledged": true]) }
    static let faceDownloads = Call("faces.models.downloads")
    static func cancelFaceDownload(_ id: String) -> Call { Call("faces.models.downloadCancel", ["id": JSON(id)]) }
    static func removeFaceModel(_ id: String) -> Call { Call("faces.models.remove", ["id": JSON(id)]) }
    static func recognizeFaces(_ on: Bool) -> Call { Call("faces.enable", ["enabled": JSON(on)]) }
    /// Reports how far the scan is, and does none of it.
    static let faceProgress = Call("faces.index", ["budgetMs": 0])

    static let unnamedFaces = Call("faces.unnamed", ["limit": 300, "wait": false])
    static func faces(of person: String) -> Call { Call("faces.person", ["name": JSON(person)]) }
    static func name(_ faces: [Face], _ name: String?) -> Call {
        Call("faces.nameFaces", ["faces": .array(faces.map { ["photo": JSON($0.photo), "index": JSON($0.index)] }), "name": JSON(name)])
    }
    static func renamePerson(_ name: String, to new: String, merge: Bool) -> Call {
        Call("faces.renamePerson", ["from": JSON(name), "to": JSON(new), "merge": JSON(merge)])
    }
    static func showPerson(_ name: String) -> Call { Call("library.filter", ["person": JSON(name)]) }
}
