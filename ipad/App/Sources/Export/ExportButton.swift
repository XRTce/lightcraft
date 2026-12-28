import SwiftUI

/// Everything that takes `photos` out of the library: export, print, slideshow.
struct ExportButton: View {
    let photos: [UInt64]
    @Environment(Router.self) private var router
    @Environment(ExportModel.self) private var exporter

    var body: some View {
        Menu("Export", systemImage: "square.and.arrow.up") {
            Button("Export…", systemImage: "square.and.arrow.up") { router.output = .export(photos) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .accessibilityIdentifier("export-open")
            Divider()
            Button("Print…", systemImage: "printer") { router.output = .print(photos) }
                .keyboardShortcut("p")
                .accessibilityIdentifier("print-open")
            Button("Slideshow", systemImage: "play.rectangle") { router.slideshow = Slideshow(photos: photos) }
                .accessibilityIdentifier("slideshow-open")
        }
        .disabled(photos.isEmpty)
        .accessibilityIdentifier("export-menu")
    }
}
