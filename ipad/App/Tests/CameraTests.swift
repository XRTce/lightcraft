import Foundation
import Testing
@testable import LightCraftPad

/// The way from connecting a camera to its files, with a camera made of code.
struct CameraTests {
    private final class FakeCamera: Camera {
        let name = "Test Camera"
        var broken = false
        var onDownload: ((CameraFile) throws -> Void)?
        private(set) var isOpen = false

        func open() async throws -> [CameraFile] {
            if broken { throw Problem("It is busy.") }
            isOpen = true
            return (0..<3).map { CameraFile(id: $0, name: "IMG_\($0).JPG", folder: "100TEST", bytes: 4, taken: nil) }
        }
        func thumbnail(_ file: CameraFile) async -> Data? { nil }
        func download(_ file: CameraFile, into folder: URL) async throws {
            try Data("test".utf8).write(to: folder.appending(path: file.name))
            try onDownload?(file)
        }
        func close() { isOpen = false }
    }

    private final class FakeFinder: CameraFinder {
        var allowed = true
        private(set) var found: ((any Camera) -> Void)?
        private(set) var lost: ((any Camera) -> Void)?
        func start(_ found: @escaping (any Camera) -> Void, _ lost: @escaping (any Camera) -> Void) async -> Bool {
            (self.found, self.lost) = (found, lost)
            return allowed
        }
        func stop() {}
    }

    private let finder = FakeFinder()
    private let camera = FakeCamera()

    private func opened() async throws -> CameraSession {
        let session = CameraSession(finder: finder)
        await session.start()
        #expect(session.state == .looking)
        finder.found?(camera)
        #expect(session.state == .opening("Test Camera"))
        for _ in 0..<100 where session.state == .opening("Test Camera") { try await Task.sleep(for: .milliseconds(5)) }
        return session
    }

    @Test func aRefusedPermissionIsToldApart() async {
        finder.allowed = false
        let session = CameraSession(finder: finder)
        await session.start()
        #expect(session.state == .denied)
    }

    @Test func theChosenFilesAreCopied() async throws {
        let session = try await opened()
        #expect(session.state == .choosing && session.chosen == [0, 1, 2])
        session.chosen = [0, 2]
        let folder = try Staging.make()
        defer { Staging.remove(folder) }
        var done = 0
        #expect(try await session.download(into: folder) { done = $0 } == [])
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "100TEST").path(percentEncoded: false))
        #expect(done == 2 && Set(names) == ["IMG_0.JPG", "IMG_2.JPG"])
        session.stop()
        #expect(!camera.isOpen)
    }

    @Test func oneBadFileDoesNotStopTheRest() async throws {
        let session = try await opened()
        camera.onDownload = { if $0.id == 0 { throw Problem("unreadable") } }
        let folder = try Staging.make()
        defer { Staging.remove(folder) }
        var done = 0
        let problems = try await session.download(into: folder) { done = $0 }
        #expect(problems == ["IMG_0.JPG: unreadable"] && done == 3)
    }

    @Test func unpluggingKeepsWhatIsCompleteAndSaysWhatIsMissing() async throws {
        let session = try await opened()
        camera.onDownload = { [finder, camera] file in
            guard file.id == 1 else { return }
            finder.lost?(camera)
            throw Problem("gone")
        }
        let folder = try Staging.make()
        defer { Staging.remove(folder) }
        let problems = try await session.download(into: folder) { _ in }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "100TEST").path(percentEncoded: false))
        #expect(names == ["IMG_0.JPG"], "no part of a file is left")
        #expect(problems.count == 1 && problems[0].contains("2"))
        guard case .failed = session.state else { return #expect(Bool(false), "\(session.state)") }

        finder.found?(FakeCamera())
        #expect(session.state == .opening("Test Camera"), "connecting again goes on")
    }

    @Test func aCameraThatDoesNotOpenSaysWhy() async throws {
        camera.broken = true
        #expect(try await opened().state == .failed("It is busy."))
    }
}
