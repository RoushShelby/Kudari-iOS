import Foundation

/// How the glass that floats over the map looks. The driver can change all of it, but the parts
/// with numbers to read always keep enough backing to be read at a glance.
public struct GlassLook: Codable, Equatable {
    public enum Preset: String, CaseIterable {
        case liquid, clear, frosted, tinted, off
    }

    /// Where the glass is used. Panels hold the speed and the next turn.
    public enum Use: CaseIterable {
        case button, panel
    }

    public struct Fill: Equatable {
        public let red: Double
        public let green: Double
        public let blue: Double
        public let alpha: Double
    }

    /// Off is solid panels.
    public var isOn = true
    // The rest goes from 0 to 1.
    public var blur = 0.2
    /// How far the map is bent at the edges.
    public var bend = 1.0
    public var seeThrough = 1.0
    public var tintRgb: UInt32 = 0xEA580C
    public var tintStrength = 0.0
    public var shine = 1.0
    public var roundness = 0.72

    /// The colors to pick from: deep ones, which keep text readable.
    public static let tints: [UInt32] = [0xEA580C, 0xBE123C, 0xA16207, 0x15803D, 0x0369A1, 0x7E22CE, 0x3F3F46]

    public init() {}

    public init(_ preset: Preset) {
        self.init()
        switch preset {
        case .liquid: break
        case .clear: blur = 0
        case .frosted:
            blur = 1
            bend = 0.3
            shine = 0.8
        case .tinted:
            blur = 0.4
            tintStrength = 0.6
        case .off: isOn = false
        }
    }

    /// A setting that is missing, as in looks saved by older versions, gets its usual value.
    public init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try saved.decodeIfPresent(Bool.self, forKey: .isOn) ?? isOn
        blur = try saved.decodeIfPresent(Double.self, forKey: .blur) ?? blur
        bend = try saved.decodeIfPresent(Double.self, forKey: .bend) ?? bend
        seeThrough = try saved.decodeIfPresent(Double.self, forKey: .seeThrough) ?? seeThrough
        tintRgb = try saved.decodeIfPresent(UInt32.self, forKey: .tintRgb) ?? tintRgb
        tintStrength = try saved.decodeIfPresent(Double.self, forKey: .tintStrength) ?? tintStrength
        shine = try saved.decodeIfPresent(Double.self, forKey: .shine) ?? shine
        roundness = try saved.decodeIfPresent(Double.self, forKey: .roundness) ?? roundness
    }

    /// The preset this is, or nil once something was changed.
    public var preset: Preset? { isOn ? Preset.allCases.first { GlassLook($0) == self } : .off }

    /// How far the blur reaches, in points.
    public var blurRadius: Double { 22 * min(1, max(0, blur)) }

    /// The least part of the map that has to be covered for text to stay readable. Street names and
    /// sharp edges get in the way of reading, so a blurred map needs less.
    func leastCover(dark: Bool, for use: Use) -> Double {
        let sharpness = max(0, 1 - max(0, blur) / 0.2)
        // A tint takes away some of the difference between the text and what is behind it.
        let tint = min(1, max(0, tintStrength)) * 0.05
        return (use == .panel ? 0.7 + 0.12 * sharpness : (dark ? 0.62 : 0.52) + 0.1 * sharpness) + tint
    }

    /// The color laid over the blur. It is as thin as asked for, but never so thin that text can't be read.
    public func fill(dark: Bool, for use: Use, moreContrast: Bool = false) -> Fill {
        let base = dark ? 0.09 : 1.0
        let tint = min(1, max(0, tintStrength)) * (use == .panel ? 0.15 : 0.25)
        let least = moreContrast ? 0.95 : leastCover(dark: dark, for: use)
        let backing = max(least, 1 - min(1, max(0, seeThrough)))
        // White or black, and the tint on top, as one color.
        let alpha = 1 - (1 - backing) * (1 - tint)
        func channel(_ shift: UInt32) -> Double {
            (Double(tintRgb >> shift & 0xFF) / 255 * tint + base * backing * (1 - tint)) / alpha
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
