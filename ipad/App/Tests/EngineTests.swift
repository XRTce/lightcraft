import Foundation
import LightCraftBridge
import Testing
@testable import LightCraftPad

/// The Rust library linked into an iPadOS process: opens, renders, and reports errors as Swift errors.
struct EngineTests {
    @Test func demoLibraryRenders() async throws {
        let engine = try await Engine.open()
        let photo = try #require(try await engine.grid().first)
        let request = ViewRequest(photo: photo.id, maxWidth: 512, maxHeight: 512, draft: false, cropped: true, before: false, overlay: .none, part: nil)
        let image = try await engine.view(request).image
        #expect(max(image.width, image.height) > 0 && max(image.width, image.height) <= 512)
    }

    @Test func aRefusedCommandThrowsReadableText() async throws {
        let engine = try await Engine.open()
        let error = await #expect(throws: (any Error).self) { try await engine.setControl("no.such.control", to: 1) }
        let message = text(of: try #require(error))
        #expect(message.contains("no.such.control"))
        #expect(!message.contains("CoreError"), "the generated debug description is not for people")
    }

    @Test func aCommandRunElsewhereUpdatesTheOpenGrid() async throws {
        let model = LibraryModel()
        model.start()
        try await wait { !model.photos.isEmpty }
        let photo = try #require(model.photos.first)
        try await wait { model.develop != nil } // of the photo the library opens with, before any event
        let version = model.version(of: photo.id)

        let engine = try #require(model.engine)
        try await engine.run(.select([photo.id]))
        try await engine.setControl("light.exposure", to: 1)
        try await wait { model.version(of: photo.id) > version && model.develop?.photo == photo.id && model.history.undo != nil }

        try await engine.run(.undo)
        try await wait { model.history.redo != nil }
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(condition())
    }
}
