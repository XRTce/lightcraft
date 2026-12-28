import LightCraftBridge
import SwiftUI
import Testing
@testable import LightCraftPad

/// Pictures of the editor in every width, kept with the results: to look at, not to compare. The test itself only checks
/// that each section is there and draws something.
@Suite(.serialized) @MainActor
final class EditorPictures {
    private var window: UIWindow?
    private let library = LibraryModel(folder: nil)

    init() async throws {
        library.start()
        try await wait { !library.photos.isEmpty }
        await library.run(.select([library.photos[0].id])).value
        try await wait { library.develop != nil && library.edits != nil }
    }

    private func close() {
        window?.isHidden = true
        window = nil
        for section in AdjustSection.allCases { UserDefaults.standard.removeObject(forKey: "panel.\(section.rawValue)") }
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<1500 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(condition())
    }

    private func show(_ view: some View, _ size: CGSize) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window?.isHidden = true
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(
            rootView: view.environment(library).environment(ExportModel(library: library)).environment(StorageModel(library: library))
                .environment(Router()))
        window.rootViewController?.view.frame = window.bounds
        window.isHidden = false
        self.window = window
        // (a picture for a person: give renders and thumbnails their time)
        try await Task.sleep(for: .seconds(2))
    }

    private func keep(_ name: String) throws {
        let window = try #require(window)
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.bounds.height > 2000 ? 1 : 2
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        Attachment.record(try #require(image.pngData()), named: "\(name).png")
    }

    private func open(_ sections: [AdjustSection]) {
        for section in AdjustSection.allCases { UserDefaults.standard.set(sections.contains(section), forKey: "panel.\(section.rawValue)") }
    }

    @Test func everySectionOpenAndClosed() async throws {
        defer { close() }
        await library.run(Call("develop.negative", ["on": true, "advanced": true])).value
        await library.run(.hdr(true)).value
        await library.run(.lensBlur(true)).value
        await library.run(.lensCorrections(true)).value
        let editor = EditorModel(library: library)
        editor.show(library.photos[0].id)
        editor.loupeChanged(pixels: CGSize(width: 600, height: 600), visible: nil)
        let panel = AdjustPanel(editor: editor).background(Design.panel).environment(\.colorScheme, .dark)
        open([])
        try await show(panel, CGSize(width: 340, height: 1000))
        try keep("panel-closed")
        for (name, sections) in [
            ("panel-light-curve-color", [AdjustSection.light, .curve, .color]), ("panel-mixer-grading-effects", [.mixer, .grading, .effects]),
            ("panel-detail-optics-geometry", [.detail, .optics, .geometry]), ("panel-blur-calibration-negative", [.lensBlur, .calibration, .negative]),
        ] {
            open(sections)
            try await show(panel, CGSize(width: 340, height: 2600))
            try keep(name)
        }
    }

    @Test func theEditorInEveryWidth() async throws {
        defer { close() }
        open([.light, .color])
        let photo = library.photos[0].id
        for (name, size) in [("editor-slide-over", CGSize(width: 375, height: 1000)), ("editor-half", CGSize(width: 680, height: 1000)), ("editor-wide", CGSize(width: 1366, height: 1000))] {
            try await show(NavigationStack { EditorView(photo: photo, library: library) }, size)
            try keep(name)
        }
        open([.curve, .mixer])
        try await show(NavigationStack { EditorView(photo: photo, library: library) }, CGSize(width: 375, height: 1000))
        try keep("editor-slide-over-curve")
    }
}
