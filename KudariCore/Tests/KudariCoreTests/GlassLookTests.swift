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
            for (strength, frost) in [(0.0, GlassLook.Frost.none), (0.5, .none), (1, .none), (1, .light), (1, .heavy)] {
                var look = GlassLook(.clear)
                look.frost = frost
                look.tintRgb = tint
                look.tintStrength = strength
                for use in GlassLook.Use.allCases {
                    for dark in [false, true] {
                        let fill = look.fill(dark: dark, for: use)
                        let own = dark ? 0.09 : 1.0
                        func blurred(_ map: Double) -> Double { map * (1 - frost.cover) + own * frost.cover }
                        let map = blurred(dark ? 1 : 0)
                        let seen = light([fill.red, fill.green, fill.blue].map { $0 * fill.alpha + map * (1 - fill.alpha) })
                        XCTAssertGreaterThan(contrast(seen, dark ? 1 : 0), 4.5, "\(use) \(dark) \(String(tint, radix: 16)) \(strength)")
                        // The red of a speed over the limit, in large numbers, over an unusually dark or bright map.
                        guard use == .panel else { continue }
                        let ground = blurred(dark ? 0.7 : 0.3)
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
        let covers = GlassLook.Frost.allCases.map { frost -> Double in
            var look = GlassLook()
            look.frost = frost
            return look.fill(dark: false, for: .panel).alpha
        }
        XCTAssertEqual(covers, covers.sorted(by: >))
        XCTAssertEqual(covers[3], 0, accuracy: 0.001)
        XCTAssertGreaterThan(GlassLook().fill(dark: false, for: .panel, moreContrast: true).alpha, 0.7)
    }

    func testPresetsAreRecognizedUntilChanged() {
        for preset in GlassLook.Preset.allCases { XCTAssertEqual(GlassLook(preset).preset, preset) }
        XCTAssertEqual(GlassLook().preset, .frosted)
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
