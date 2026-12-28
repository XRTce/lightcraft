import Foundation
import LightCraftBridge
import Testing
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
