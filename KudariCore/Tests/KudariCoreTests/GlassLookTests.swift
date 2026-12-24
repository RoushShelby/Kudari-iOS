import XCTest
@testable import KudariCore

final class GlassLookTests: XCTestCase {
    private func light(_ channels: [Double]) -> Double {
        let linear = channels.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    private func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    /// The clearest glass, over the worst map there can be behind it, in every tint at full strength.
    func testSpeedStaysReadableAtEverySetting() {
        for tint in GlassLook.tints {
            for (strength, blur) in [(0.0, 0.0), (0.5, 0), (1, 0), (0, 0.2), (1, 0.2), (1, 1)] {
                var look = GlassLook(.clear)
                look.blur = blur
                look.tintRgb = tint
                look.tintStrength = strength
                for use in GlassLook.Use.allCases {
                    for dark in [false, true] {
                        let fill = look.fill(dark: dark, for: use)
                        let map: Double = dark ? 1 : 0
                        let seen = light([fill.red, fill.green, fill.blue].map { $0 * fill.alpha + map * (1 - fill.alpha) })
                        XCTAssertGreaterThan(contrast(seen, dark ? 1 : 0), 4.5, "\(use) \(dark) \(String(tint, radix: 16)) \(strength)")
                        // The red of a speed over the limit, in large numbers, over an unusually dark or bright map.
                        guard use == .panel else { continue }
                        let ground = dark ? 0.7 : 0.3
                        let below = light([fill.red, fill.green, fill.blue].map { $0 * fill.alpha + ground * (1 - fill.alpha) })
                        let red = GlassLook.warning(dark: dark)
                        let ink = light([16, 8, 0].map { Double(red >> UInt32($0) & 0xFF) / 255 })
                        XCTAssertGreaterThan(contrast(below, ink), 3, "red \(dark) \(String(tint, radix: 16)) \(strength)")
                    }
                }
            }
        }
    }

    func testBlurLeavesLessToCover() {
        for use in GlassLook.Use.allCases {
            XCTAssertGreaterThan(GlassLook(.clear).fill(dark: false, for: use).alpha, GlassLook(.frosted).fill(dark: false, for: use).alpha)
            XCTAssertGreaterThan(GlassLook().fill(dark: false, for: use, moreContrast: true).alpha, 0.9)
        }
    }

    func testLooksFromOlderVersionsKeepWhatTheyHave() throws {
        let old = Data(#"{"isOn":true,"frost":3,"seeThrough":1,"tintRgb":1,"tintStrength":0.4,"shine":0.8,"roundness":0.1}"#.utf8)
        let look = try JSONDecoder().decode(GlassLook.self, from: old)
        XCTAssertEqual(look.roundness, 0.1)
        XCTAssertEqual(look.blur, GlassLook().blur)
    }

    func testPresetsAreRecognizedUntilChanged() {
        for preset in GlassLook.Preset.allCases { XCTAssertEqual(GlassLook(preset).preset, preset) }
        XCTAssertEqual(GlassLook().preset, .liquid)
        var look = GlassLook(.tinted)
        look.shine = 0.1
        XCTAssertNil(look.preset)
        XCTAssertEqual(try JSONDecoder().decode(GlassLook.self, from: JSONEncoder().encode(look)), look)
    }

    func testCorners() {
        XCTAssertEqual(GlassLook().panelRadius, 28, accuracy: 0.5)
        XCTAssertEqual(GlassLook().capsuleShare, 1)
        var square = GlassLook()
        square.roundness = 0
        XCTAssertEqual(square.panelRadius, 8)
    }
}
