import LightCraftBridge
import SwiftUI

/// Menu entries that add a mask over the subject, the background or the people of `photo`.
struct FindSubjectButtons: View {
    let photo: UInt64?
    @Binding var isLooking: Bool
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Group {
            Button("Subject", systemImage: "person.and.background.dotted") { find(.subject, String(localized: "Subject")) }
                .accessibilityIdentifier("mask-subject")
            Button("Background", systemImage: "person.and.background.striped.horizontal") { find(.background, String(localized: "Background")) }
            Button("People", systemImage: "person.2") { find(.people, String(localized: "People")) }
        }
        .disabled(photo == nil || isLooking)
    }

    private func find(_ kind: FoundKind, _ name: String) {
        guard let photo, let engine = library.engine else { return }
        isLooking = true
        Task {
            await library.report {
                let image = try await engine.maskSource(photo, longEdge: 1536)
                try await engine.addMask(photo, kind, name: name, found: try await FindSubject.coverage(of: image, kind))
            }
            isLooking = false
        }
    }
}
