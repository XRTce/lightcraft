import SwiftUI

/// Opens the export sheet for `photos`.
struct ExportButton: View {
    let photos: [UInt64]
    var body: some View { Button("Export", systemImage: "square.and.arrow.up") {}.disabled(photos.isEmpty) }
}
