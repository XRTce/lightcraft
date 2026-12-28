import Foundation
import LightCraftBridge
import Testing
import UIKit
@testable import LightCraftPad

/// A library that does not open, and the way back from there.
struct RescueTests {
    @Test func aBackupTakesThePlaceOfALibraryThatDoesNotOpen() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appending(path: "app/Library"), drive = dir.appending(path: "drive")
        for new in [folder, drive] { try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true) }
        do {
            let engine = try await Engine.open(folder)
            _ = try await engine.backUp(to: drive)
        }
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) where name.hasPrefix("catalog.") {
            try Data("{ damaged".utf8).write(to: folder.appending(path: name))
        }

        let library = LibraryModel(folder: folder)
        library.start()
        while library.openFailure == nil, library.engine == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(library.openFailure != nil && library.engine == nil)
        #expect(library.failure == nil, "one message, not two")

        let backup = BackupModel(library: library)
        await backup.look(in: drive)
        let found = try #require(backup.found)
        await backup.restore(found)
        #expect(backup.outcome != nil && library.failure == nil)
        library.start()
        while library.openFailure == nil, library.engine == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(library.openFailure == nil)
    }
}

/// Originals on a drive that is gone.
struct OfflineTests {
    @Test func aLostDriveIsNoticedAndTheExportSaysWhatItMisses() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        let drive = dir.appending(path: "Drive", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 40)).image { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 60, height: 40)) }
        let file = drive.appending(path: "a.png")
        try #require(picture.pngData()).write(to: file)

        let library = LibraryModel(folder: dir.appending(path: "app/Library"))
        library.start()
        while library.openFailure == nil, library.engine == nil { try await Task.sleep(for: .milliseconds(20)) }
        let engine = try #require(library.engine)
        let id = try #require(try await engine.importPhotos(["paths": JSON([file.path(percentEncoded: false)]), "mode": "add"]).imported.first)
        try await engine.run(Call("library.smartPreviews", ["ids": JSON([id])]))

        let storage = StorageModel(library: library)
        await storage.refresh()
        #expect(!storage.isOffline(id) && storage.missingForExport([id]) == nil)
        try FileManager.default.removeItem(at: drive)
        await storage.refresh()
        #expect(storage.isOffline(id) && storage.standIns == [id], "it can still be edited")
        let text = try #require(storage.missingForExport([id]))
        #expect(text.contains("1 photo") && !text.contains("photos") && !text.contains("inflect"), "\(text)")
        #expect(counted("^[\(2) photo](inflect: true)") == "2 photos")
        #expect(library.failure == nil)
    }
}

@Test func theEnginesReasonIsShownWithoutTheCommand() {
    #expect(readable("invalid parameters for `keyword.create`: invalid: keyword names can't end in “*”: “Zebra*”") == "Keyword names can't end in “*”: “Zebra*”")
    #expect(readable("command `edit.undo` is not available right now: nothing to undo") == "Nothing to undo")
    #expect(readable("unknown command `x`") == "Unknown command `x`")
}

/// The engine names bytes only while a download runs. One that failed must still tell why.
@Test func aFailedModelDownloadSaysWhy() throws {
    let answer = Data(#"{"running":false,"downloads":[{"id":"m","state":"failed","error":"no connection"}]}"#.utf8)
    #expect(try JSONDecoder().decode(PeopleModel.Downloads.self, from: answer).downloads.first?.error == "no connection")
}
