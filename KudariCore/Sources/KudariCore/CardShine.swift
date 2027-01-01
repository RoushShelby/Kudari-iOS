import Foundation

/// The light on foil and holofoil cards, as in the Android app: a wide, soft sheen without edges, and
/// tiny flecks in the foil that sparkle where it falls.
public enum CardShine {
    /// How bright the sheen is, from 0 to 1. Kept low, so the picture under it keeps its colors.
    public static func sheen(_ finish: CardFinish) -> Double {
        switch finish {
        case .plain: return 0
        case .foil: return 0.2
        // The rainbow already lights the card up.
        case .holo: return 0.13
        }
    }

    /// Where the sheen is worked out, evenly spread from one edge of its light to the other.
    public static let stops = (0...12).map { Double($0) / 12 }

    /// The light from 0 to 1 across the sheen: full in the middle and fading out smoothly.
    public static func light(_ at: Double) -> Double {
        abs(at - 0.5) >= 0.5 ? 0 : pow(cos((at - 0.5) * .pi), 2)
    }

    /// A bit of foil. Everything goes from 0 to 1, and the place is a share of the card.
    public struct Fleck {
        public let x, y, size, sparkle: Double
    }

    /// The same flecks on every card. Most are tiny.
    public static let flecks: [Fleck] = {
        var state: UInt64 = 18
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 40) / Double(1 << 24)
        }
        return (0..<900).map { _ in Fleck(x: next(), y: next(), size: pow(next(), 8), sparkle: pow(max(0, sin(next() * 2 * .pi)), 2)) }
    }()
}
