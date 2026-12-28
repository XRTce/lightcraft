import Foundation

/// A print's settings as the sheet shows them. One photo per page is the engine's `print.set`, a contact sheet its
/// `export.contactSheet`, which puts the file names under the photos.
nonisolated struct PageSettings: Codable, Equatable, Sendable {
    nonisolated enum Layout: String, Codable, Sendable { case photos, contactSheet }
    var layout = Layout.photos
    var landscape = false

    var paper = "a4"
    /// Inches.
    var margin = 0.25
    var fills = false
    var turns = true
    var sharpening = "standard"
    var cropMarks = false

    var columns = 3
    var rows = 4
    var captions = true

    /// Contact sheets come in these only.
    static let sheetPapers = ["a4", "letter"]

    var printParameters: [String: JSON] {
        let m = JSON(margin)
        return [
            "layout": [
                "style": "singleImage",
                "page": ["paper": JSON(paper), "orientation": landscape ? "landscape" : "portrait", "margins": ["top": m, "right": m, "bottom": m, "left": m]],
            ],
            "image": ["zoomToFill": JSON(fills), "rotateToFit": JSON(turns)],
            "page": ["cropMarks": JSON(cropMarks)],
            "job": ["color": ["sharpen": JSON(sharpening)]],
        ]
    }

    var sheetParameters: JSON {
        [
            "paper": JSON(Self.sheetPapers.contains(paper) ? paper : "a4"), "landscape": JSON(landscape), "columns": JSON(columns), "rows": JSON(rows),
            "captions": JSON(captions),
        ]
    }
}
