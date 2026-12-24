import Foundation

/// How the glass that floats over the map looks. The driver can change all of it, but the parts
/// with numbers to read always keep enough backing to be read at a glance.
public struct GlassLook: Codable, Equatable {
    /// How much the map is blurred, as the steps iOS offers.
    public enum Frost: Int, Codable, CaseIterable {
        case none, light, medium, heavy

        /// About how much of the map iOS covers by itself with this step.
        var cover: Double { [0, 0.4, 0.6, 0.82][rawValue] }
    }

    public enum Preset: String, CaseIterable {
        case clear, frosted, tinted, off
    }

    /// Where the glass is used. Panels hold the speed and the next turn.
    public enum Use: CaseIterable {
        case button, panel

        /// The least part of the map that has to be covered for text to stay readable.
        var leastCover: Double { self == .panel ? 0.82 : 0.68 }
    }

    public struct Fill: Equatable {
        public let red: Double
        public let green: Double
        public let blue: Double
        public let alpha: Double
    }

    /// Off is solid panels.
    public var isOn = true
    public var frost = Frost.heavy
    /// From 0 to 1.
    public var seeThrough = 1.0
    public var tintRgb: UInt32 = 0xEA580C
    public var tintStrength = 0.0
    public var shine = 0.8
    public var roundness = 0.72

    /// The colors to pick from: deep ones, which keep text readable.
    public static let tints: [UInt32] = [0xEA580C, 0xBE123C, 0xA16207, 0x15803D, 0x0369A1, 0x7E22CE, 0x3F3F46]

    public init() {}

    public init(_ preset: Preset) {
        self.init()
        switch preset {
        case .clear:
            frost = .none
            shine = 1
        case .frosted: break
        case .tinted:
            frost = .medium
            tintStrength = 0.6
        case .off: isOn = false
        }
    }

    /// The preset this is, or nil once something was changed.
    public var preset: Preset? { isOn ? Preset.allCases.first { GlassLook($0) == self } : .off }

    /// The color laid over the blur. It is as thin as asked for, but never so thin that text can't be read.
    public func fill(dark: Bool, for use: Use, moreContrast: Bool = false) -> Fill {
        let base = dark ? 0.09 : 1.0
        let tint = min(1, max(0, tintStrength)) * (use == .panel ? 0.15 : 0.25)
        let least = moreContrast ? 0.95 : use.leastCover
        let wanted = max(least, 1 - min(1, max(0, seeThrough)))
        // White or black for what the blur doesn't cover yet, and the tint on top, as one color.
        let backing = max(0, 1 - (1 - wanted) / (1 - frost.cover))
        let alpha = 1 - (1 - backing) * (1 - tint)
        func channel(_ shift: UInt32) -> Double {
            guard alpha > 0 else { return base }
            return (Double(tintRgb >> shift & 0xFF) / 255 * tint + base * backing * (1 - tint)) / alpha
        }
        return Fill(red: channel(16), green: channel(8), blue: channel(0), alpha: alpha)
    }

    /// The red for a speed over the limit, written on a panel.
    public static func warning(dark: Bool) -> UInt32 { dark ? 0xFF6B6B : 0xC81E1E }

    /// The corner radius of a panel, in points.
    public var panelRadius: Double { 8 + 28 * min(1, max(0, roundness)) }

    /// How round buttons and the tab bar are, as a share of a full capsule.
    public var capsuleShare: Double { min(1, 0.3 + max(0, roundness)) }
}
