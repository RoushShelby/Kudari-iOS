import XCTest
@testable import KudariCore

final class ChibiCutoutTests: XCTestCase {
    private let yellow = Pixel.make(255, 255, 215, 0)
    private let blue = Pixel.make(255, 40, 90, 220)
    private let black = Pixel.make(255, 18, 20, 26)
    private var seed: UInt64 = 7

    private func random(_ range: ClosedRange<Int>) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return range.lowerBound + Int(seed >> 33) % range.count
    }

    /// A flat backdrop with a "car" in the middle and a soft shadow under it.
    private func studio(_ backdrop: UInt32, car: UInt32? = nil) -> PixelImage {
        var image = PixelImage(width: 200, height: 120)
        for y in 0..<120 {
            for x in 0..<200 {
                var light = 1.0
                if (84...97).contains(y), (36...164).contains(x) {
                    light = 1 - 0.3 * Double(min(y - 83, 98 - y, x - 35, 165 - x, 4)) / 4
                }
                func part(_ c: Int) -> Int { Int(Double(min(255, max(0, c + random(-6...6)))) * light) }
                let isCar = (30...88).contains(y) && (50...150).contains(x)
                image.pixels[y * 200 + x] = isCar ? car ?? black
                    : Pixel.make(255, part(Pixel.red(backdrop)), part(Pixel.green(backdrop)), part(Pixel.blue(backdrop)))
            }
        }
        return image
    }

    private func failure(_ image: PixelImage) -> ChibiCutout.Failure? {
        if case let .failure(reason) = ChibiCutout.cut(image) { return reason }
        return nil
    }

    func testKeepsTheCarSolidAndClearsAnyBackdrop() throws {
        for backdrop in [yellow, blue] {
            let cut = try ChibiCutout.cut(studio(backdrop)).get()
            // The shadow is 129 wide, and the margin at most 4 on each side.
            XCTAssert((120...137).contains(cut.width), "\(cut.width)")
            XCTAssert((64...76).contains(cut.height), "\(cut.height)")
            XCTAssertEqual(cut.pixels.first, 0)
            XCTAssertEqual(cut.pixels.last, 0)
            XCTAssertEqual(cut.pixels[cut.height / 3 * cut.width + cut.width / 2], black)
            // The shadow is see-through black, not a smear of the backdrop.
            XCTAssert(cut.pixels.contains { (1...254).contains(Pixel.alpha($0)) && $0 & 0xFF_FFFF == 0 })
            let solid = try XCTUnwrap(cut.bounds(minAlpha: 200))
            XCTAssertEqual(solid.width, 101)
            XCTAssertEqual(solid.height, 59)
        }
    }

    func testSaysWhyAPictureCannotBeCut() {
        var busy = PixelImage(width: 200, height: 120)
        for i in busy.pixels.indices { busy.pixels[i] = Pixel.make(255, random(0...255), random(0...255), random(0...255)) }
        XCTAssertEqual(failure(busy), .noFlatBackdrop)
        XCTAssertEqual(failure(studio(Pixel.make(255, 45, 45, 48), car: Pixel.make(255, 200, 30, 30))), .darkBackdrop)
        XCTAssertEqual(failure(PixelImage(width: 100, height: 100, pixels: [UInt32](repeating: yellow, count: 10_000))), .noCar)
        XCTAssertEqual(failure(PixelImage(width: 200, height: 120)), .noCar)
    }

    func testKeepsAPictureThatIsAlreadyCutOut() throws {
        let glass = Pixel.make(120, 40, 50, 50)
        var image = PixelImage(width: 200, height: 120)
        for y in 30...88 { for x in 50...150 { image.pixels[y * 200 + x] = (80...100).contains(x) && (40...50).contains(y) ? glass : black } }
        let cut = try ChibiCutout.cut(image).get()
        XCTAssertEqual(cut.pixels.filter { $0 == black }.count, 101 * 59 - 21 * 11)
        XCTAssertEqual(cut.pixels.filter { $0 == glass }.count, 21 * 11)
        XCTAssert((101...110).contains(cut.width) && (59...68).contains(cut.height))
    }

    func testKeepsGlossyBlackPaintOnWhite() throws {
        var image = studio(Pixel.make(255, 240, 240, 240))
        for y in 30...48 {
            for x in 70...130 {
                let c = max(20, 240 - (y - 30) * 12)
                image.pixels[y * 200 + x] = Pixel.make(255, c, c, c)
            }
        }
        let cut = try ChibiCutout.cut(image).get()
        let left = try XCTUnwrap((0..<cut.width).first { cut.pixels[cut.height / 2 * cut.width + $0] == black })
        let top = try XCTUnwrap((0..<cut.height).first { cut.pixels[$0 * cut.width + left] == black })
        for y in 6...58 { for x in 0...100 { XCTAssertEqual(Pixel.alpha(cut.pixels[(top + y) * cut.width + left + x]), 255) } }
        XCTAssertEqual(cut.pixels.first, 0)
    }

    func testKeepsBackdropColorInsideTheCar() throws {
        var image = studio(yellow)
        for y in 60...66 { for x in 70...80 { image.pixels[y * 200 + x] = yellow } }
        XCTAssertGreaterThanOrEqual(try ChibiCutout.cut(image).get().pixels.filter { $0 == yellow }.count, 40)
    }

    func testTakesTheBackdropOutOfTheOutline() {
        let blend = Pixel.make(255, (18 + 3 * 255) / 4, (20 + 3 * 215) / 4, 6)
        let edge = ChibiCutout.edge(blend, yellow)
        XCTAssert((1...254).contains(Pixel.alpha(edge)))
        XCTAssertLessThan(Pixel.distance(edge, black), Pixel.distance(blend, black))
    }

    func testRemovesAPoolOfLightWithoutAHalo() throws {
        let gray = Pixel.make(255, 128, 130, 134)
        var image = PixelImage(width: 240, height: 160)
        for y in 0..<160 {
            for x in 0..<240 {
                let dx = Double(x - 120) / 110, dy = Double(y - 110) / 70
                let light = 0.7 + 0.55 * exp(-(dx * dx + dy * dy) * 2.2)
                var shade = 1.0
                if (106...120).contains(y), (51...189).contains(x) { shade = 1 - 0.4 * Double(min(y - 105, 121 - y, x - 50, 190 - x, 5)) / 5 }
                func part(_ c: Double) -> Int { Int(min(255, max(0, c * light + Double(random(-4...4)))) * shade) }
                let isCar = (50...110).contains(y) && (65...175).contains(x)
                image.pixels[y * 240 + x] = isCar ? gray : Pixel.make(255, part(210), part(60), part(70))
            }
        }
        let cut = try ChibiCutout.cut(image).get()
        XCTAssert((130...150).contains(cut.width) && (68...80).contains(cut.height), "\(cut.width) x \(cut.height)")
        XCTAssertFalse(cut.pixels.contains { Pixel.alpha($0) > 0 && Pixel.red($0) - Pixel.green($0) > 30 })
        XCTAssertEqual(cut.pixels[cut.height / 3 * cut.width + cut.width / 2], gray)
    }
}
