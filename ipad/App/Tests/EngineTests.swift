import Foundation
import Testing
@testable import LightCraftPad

/// The Rust library linked into an iPadOS process: opens, renders, and reports errors as Swift errors.
struct EngineTests {
    @Test func demoLibraryRenders() async throws {
        let engine = try await Engine.open()
        let photo = try #require(try await engine.grid().first)
        let image = try await engine.loupe(photo.id, fitting: CGSize(width: 512, height: 512), draft: false)
        #expect(max(image.width, image.height) > 0 && max(image.width, image.height) <= 512)
    }

    @Test func unknownCommandThrows() async throws {
        let engine = try await Engine.open()
        await #expect(throws: (any Error).self) { try await engine.execute("no.such.command") }
    }
}
