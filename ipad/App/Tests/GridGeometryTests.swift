import CoreGraphics
import Testing
@testable import LightCraftPad

struct GridGeometryTests {
    private let aspects = (0..<500).map { [1.5, 0.67, 1, 1.78, 6, 0.1][$0 % 6] }

    @Test(arguments: GridStyle.allCases, [320.0, 1024, 2732])
    func rowsFillTheWidthAndNeverOverlap(style: GridStyle, width: Double) {
        let grid = GridGeometry(width: width, left: 10, aspects: aspects, sections: [7, 0, 493], style: style, size: 180)
        #expect(grid.frames.count == aspects.count)
        for (a, b) in zip(grid.frames, grid.frames.dropFirst()) {
            #expect(b.minY == a.minY ? b.minX > a.maxX : b.minY > a.maxY)
        }
        #expect(grid.frames.allSatisfy { $0.minX >= 10 && $0.maxX <= width + 10.5 && $0.height > 0 })
        #expect(grid.frames.allSatisfy { $0.maxY <= grid.height + 0.5 })
    }

    @Test func aPartOfTheGridIsFoundLikeBySearchingAllOfIt() {
        let grid = GridGeometry(width: 800, aspects: aspects, sections: [100, 400], style: .justified, size: 150)
        for from in stride(from: -100.0, to: grid.height + 200, by: 97) {
            let found = Array(grid.items(from: from, to: from + 300))
            #expect(found == grid.frames.indices.filter { grid.frames[$0].maxY >= from && grid.frames[$0].minY <= from + 300 })
        }
    }

    @Test func headersStickOnlyWithinTheirSection() {
        let grid = GridGeometry(width: 800, aspects: aspects, sections: [100, 400], style: .square, size: 150)
        let first = grid.sections[0]
        #expect(Double(grid.header(of: 0, stickingAt: first.top - 50, width: 800).minY) == first.top)
        #expect(Double(grid.header(of: 0, stickingAt: first.top + 200, width: 800).minY) == first.top + 200)
        #expect(grid.header(of: 0, stickingAt: first.bottom + 200, width: 800).maxY <= first.bottom)
    }

    @Test func headersThatDoNotCoverAllPhotosLoseNone() {
        // (LibraryModel completes them; the layout must survive too many)
        let grid = GridGeometry(width: 800, aspects: Array(aspects.prefix(5)), sections: [3, 9], style: .square, size: 150)
        #expect(grid.frames.count == 5)
    }
}
