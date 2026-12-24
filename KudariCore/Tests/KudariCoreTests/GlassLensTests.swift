import XCTest
@testable import KudariCore

final class GlassLensTests: XCTestCase {
    private let shapes = [(350.0, 50.0, 25.0), (50, 50, 25), (350, 240, 28), (350, 240, 8), (50, 110, 25)]

    func testShowsOnlyWhatIsBehindTheGlass() throws {
        for (width, height, radius) in shapes {
            let lens = try XCTUnwrap(GlassLens(width: width, height: height, cornerRadius: radius, bend: 1))
            for point in lens.points {
                for value in [point.shownX, point.shownY, point.atX, point.atY] {
                    XCTAssertTrue((-0.0001...1.0001).contains(value), "\(width)x\(height) \(point)")
                }
            }
            // No flat cells: Core Animation can hang on one.
            for cell in lens.cells {
                XCTAssertEqual(Set(cell).count, 4)
                XCTAssertTrue(cell.allSatisfy(lens.points.indices.contains))
                let from = lens.points[cell[0]], to = lens.points[cell[2]]
                XCTAssertGreaterThan((to.atX - from.atX) * width, 0.4)
                XCTAssertGreaterThan((to.atY - from.atY) * height, 0.4)
            }
        }
    }

    func testBendsTheEdgeAndLeavesTheMiddle() throws {
        let lens = try XCTUnwrap(GlassLens(width: 350, height: 240, cornerRadius: 28, bend: 1))
        let middle = lens.points.filter { (0.15...0.85).contains($0.atX) && (0.15...0.85).contains($0.atY) }
        for point in middle { XCTAssertEqual(point.shownX, point.atX, accuracy: 0.0001) }
        let left = lens.points.filter { $0.atX == 0 && (0.2...0.8).contains($0.atY) }
        for point in left { XCTAssertGreaterThan(point.shownX * 350, 12) }
    }

    func testNothingToBend() {
        XCTAssertNil(GlassLens(width: 350, height: 240, cornerRadius: 28, bend: 0))
        XCTAssertNil(GlassLens(width: 0, height: 0, cornerRadius: 0, bend: 1))
    }
}
