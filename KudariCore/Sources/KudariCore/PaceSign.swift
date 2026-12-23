import Foundation

/// The arrow on a pace note sign, as points in a unit square with y pointing down.
public struct PaceSign: Equatable {
    public struct Point: Equatable {
        public var x: Double
        public var y: Double
    }

    /// Lines to draw; a roundabout has two.
    public var lines: [[Point]] = []
    /// The arrow head: left wing, tip, right wing.
    public var head: [Point] = []
    public var ring: (center: Point, radius: Double)?

    public static func == (a: PaceSign, b: PaceSign) -> Bool {
        a.lines == b.lines && a.head == b.head && a.ring?.radius == b.ring?.radius
    }

    public init(_ note: PaceNote) {
        let dir: Double = note.direction == .left ? -1 : note.direction == .right ? 1 : 0
        switch note.grade {
        case .start, .finish:
            break
        case .straight:
            add(0.5, 0.86, straight: 0.66)
        case .keep, .exit:
            add(0.5 - dir * 0.2, 0.78, straight: 0.56, heading: dir * 45)
        case .hairpin:
            add(0.5 - dir * 0.15, 0.86, straight: 0.32, turn: dir * 180, arc: 0.47, then: 0.12)
        case .square:
            add(0.5 - dir * 0.16, 0.86, straight: 0.42, turn: dir * 90, arc: 0.02, then: 0.30)
        case .roundabout:
            let turn = min(170, max(-170, Double(note.turnAngle)))
            let radius = 0.18
            add(0.5, 0.9, straight: 0.22)
            let angle = turn * .pi / 180
            add(0.5 + sin(angle) * radius, 0.5 - cos(angle) * radius, straight: 0.2, heading: turn)
            ring = (Point(x: 0.5, y: 0.5), radius)
        default:
            let turns: [PaceNoteGrade: Double] = [.six: 25, .five: 38, .four: 52, .three: 68, .two: 110, .one: 132]
            let turn = turns[note.grade] ?? 45
            let shift = 0.13 * min(1.2, turn / 90)
            add(0.5 - dir * shift, 0.86, straight: 0.30, turn: dir * turn, arc: 0.24, then: 0.12)
        }
    }

    private mutating func add(
        _ startX: Double, _ startY: Double, straight: Double, turn: Double = 0, arc: Double = 0,
        then last: Double = 0, heading initial: Double = 0
    ) {
        var at = Point(x: startX, y: startY)
        var heading = initial
        var line = [at]
        func offset(_ degrees: Double, _ length: Double) -> Point {
            Point(x: at.x + sin(degrees * .pi / 180) * length, y: at.y - cos(degrees * .pi / 180) * length)
        }
        func move(_ length: Double) {
            at = offset(heading, length)
            line.append(at)
        }
        move(straight)
        if turn != 0 {
            for k in 1...8 {
                heading = initial + turn * Double(k) / 8
                move(arc / 8)
            }
        }
        if last > 0 { move(last) }
        lines.append(line)
        head = [offset(heading + 142, 0.13), at, offset(heading + 218, 0.13)]
    }
}
