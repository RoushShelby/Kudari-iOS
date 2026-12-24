import Foundation

/// The bent edge of a piece of glass, as a grid that is laid over the map behind it. Each point says
/// which spot of the map shows up there. In the middle that is the spot right behind it. Near the
/// edge it is one further in, more so the closer to the edge, like in the round edge of a thick pane.
public struct GlassLens {
    /// Both from 0 to 1 across the glass, from its top left corner.
    public struct Point: Equatable {
        public let shownX: Double
        public let shownY: Double
        public let atX: Double
        public let atY: Double
    }

    public let points: [Point]
    /// The corners of each cell, as four places in `points` going around it.
    public let cells: [[Int]]

    /// Steps from an edge to the flat middle.
    private static let steps = 8
    /// The widest that the bent edge gets, in points.
    private static let widest = 24.0

    /// `bend` goes from 0 to 1. Returns nil when there is nothing to bend.
    public init?(width: Double, height: Double, cornerRadius: Double, bend: Double) {
        let half = min(width, height) / 2
        guard bend > 0.01, half > 4 else { return nil }
        let edge = min(Self.widest, half * 0.8)
        // A lens around a sharp corner would tear the picture along the diagonal.
        let radius = min(half, max(cornerRadius, edge))
        let reach = min(1, bend) * edge * 0.75

        func lines(_ length: Double) -> [Double] {
            let near = (0...Self.steps).map { radius * Double($0) / Double(Self.steps) }
            let far = near.reversed().map { length - $0 }
            // The two sides of a capsule meet in the middle.
            return near + (length - 2 * radius < 0.5 ? Array(far.dropFirst()) : far)
        }
        let xs = lines(width), ys = lines(height)
        points = ys.flatMap { y in
            xs.map { x in
                let dx = x - width / 2, dy = y - height / 2
                let overX = abs(dx) - (width / 2 - radius), overY = abs(dy) - (height / 2 - radius)
                var inside = radius - max(overX, overY)
                var out = overX > overY ? (x: dx < 0 ? -1.0 : 1, y: 0.0) : (x: 0, y: dy < 0 ? -1.0 : 1)
                if overX > 0, overY > 0 {
                    let far = (overX * overX + overY * overY).squareRoot()
                    inside = radius - far
                    out = (overX / far * (dx < 0 ? -1 : 1), overY / far * (dy < 0 ? -1 : 1))
                }
                let left = 1 - min(1, max(0, inside / edge))
                let shift = reach * left * left
                return Point(shownX: (x - out.x * shift) / width, shownY: (y - out.y * shift) / height, atX: x / width, atY: y / height)
            }
        }
        cells = (0..<ys.count - 1).flatMap { row in
            (0..<xs.count - 1).map { column in
                let first = row * xs.count + column
                return [first, first + 1, first + xs.count + 1, first + xs.count]
            }
        }
    }
}
