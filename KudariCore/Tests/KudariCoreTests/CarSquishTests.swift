import XCTest
@testable import KudariCore

final class CarSquishTests: XCTestCase {
    /// A red car 600 wide on a green field: a body, a cabin toward the left, dark tires with light rims.
    private let wheels = [CarSquish.Wheel(x: 150, y: 220, radius: 45), CarSquish.Wheel(x: 490, y: 220, radius: 45)]
    private func isCar(_ x: Int, _ y: Int) -> Bool {
        let inWheel = wheels.contains { hypot(Double(x) + 0.5 - $0.x, Double(y) + 0.5 - $0.y) <= $0.radius }
        return inWheel || ((40..<640).contains(x) && (130..<235).contains(y)) || ((150..<400).contains(x) && (60..<130).contains(y))
    }
    private lazy var photo: PixelImage = {
        var image = PixelImage(width: 680, height: 300)
        for y in 0..<300 {
            for x in 0..<680 {
                var color: UInt32 = isCar(x, y) ? 0xFFC0_2020 : 0xFF20_9020
                for wheel in wheels {
                    let far = hypot(Double(x) + 0.5 - wheel.x, Double(y) + 0.5 - wheel.y)
                    if far <= wheel.radius { color = far < wheel.radius * 0.72 ? 0xFFC8_C8C8 : 0xFF18_1818 }
                }
                image.pixels[y * 680 + x] = color
            }
        }
        return image
    }()
    private lazy var car = CarSquish.cut(photo, alpha: (0..<680 * 300).map { isCar($0 % 680, $0 / 680) ? 1 : 0 })

    func testKeepsOnlyThePieceThatWasTapped() throws {
        var values = [Float](repeating: -5, count: 400)
        for y in 2..<8 { for x in 2..<8 { values[y * 20 + x] = 5 } }
        for y in 10..<19 { for x in 10..<19 { values[y * 20 + x] = 5 } }
        var small = CarSquish.Outline(size: 20, values: values), big = small
        let box = try XCTUnwrap(small.keepPiece(x: 0.2, y: 0.2))
        XCTAssertEqual([box.x, box.y, box.width, box.height], [0.1, 0.1, 0.3, 0.3])
        XCTAssertEqual(small.values.filter { $0 > 0 }.count, 36)
        // Nothing is there, so it is the biggest one.
        XCTAssertEqual(try XCTUnwrap(big.keepPiece(x: 0.95, y: 0.05)).x, 0.5)
        let alpha = small.alpha(width: 40, height: 40)
        XCTAssertEqual(alpha[10 * 40 + 10], 1)
        XCTAssertEqual(alpha[30 * 40 + 30], 0)
        var none = CarSquish.Outline(size: 20, values: [Float](repeating: -5, count: 400))
        XCTAssertNil(none.keepPiece(x: 0.5, y: 0.5))
    }

    func testNoBackgroundIsLeftOnTheEdge() {
        var alpha = (0..<680 * 300).map { isCar($0 % 680, $0 / 680) ? Float(1) : 0 }
        // The outline is half a pixel too wide everywhere above the car.
        for x in 200..<300 { alpha[59 * 680 + x] = 0.5 }
        let cut = CarSquish.cut(photo, alpha: alpha)
        XCTAssertEqual(cut.pixels[59 * 680 + 250], 0x80C0_2020)
        XCTAssertEqual(cut.pixels[10], 0)
    }

    func testFindsTheWheels() {
        let found = CarSquish.wheels(of: car)
        XCTAssertEqual(found.count, 2)
        for (a, b) in zip(found, wheels) {
            XCTAssertEqual(a.x, b.x, accuracy: 6)
            XCTAssertEqual(a.y, b.y, accuracy: 8)
            XCTAssertEqual(a.radius, b.radius, accuracy: 7)
        }
        XCTAssertEqual(CarSquish.wheels(of: PixelImage(width: 50, height: 50)).count, 0)
    }

    func testWheelsStayRoundWhileTheBodyGetsShorter() throws {
        let level = CarSquish.leveled(car, wheels: wheels)
        XCTAssertEqual(level.car.width, 600)
        for strength in CarSquish.Strength.allCases {
            let columns = CarSquish.columns(width: 600, wheels: level.wheels, body: strength.body)
            XCTAssertLessThan(columns.count, 601)
            // Around the middle of a wheel every new column is one old one.
            let at = try XCTUnwrap(columns.firstIndex { $0 >= level.wheels[0].x })
            for i in at - 44..<at + 44 { XCTAssertEqual(columns[i + 1] - columns[i], 1, accuracy: 0.001) }
            let art = CarSquish.picture(level.car, wheels: level.wheels, strength: strength)
            XCTAssertEqual([art.width, art.height], [800, 500])
            let box = try XCTUnwrap(art.bounds(minAlpha: 250))
            XCTAssertEqual(Double(box.x) + Double(box.width) / 2, 400, accuracy: 2)
            XCTAssertEqual(box.y + box.height, 440, accuracy: 2)
            XCTAssertLessThanOrEqual(box.width, 641)
            // A soft shadow reaches under the tires.
            XCTAssert((1...200).contains(Pixel.alpha(art.pixels[446 * 800 + 400])))
            XCTAssertEqual(art.pixels[470 * 800 + 400], 0)
        }
    }

    func testStandsLevelOnItsTires() {
        // The right wheel stands 20 lower, as in a photo taken at an angle.
        var tilted = PixelImage(width: 680, height: 320)
        for y in 0..<300 {
            for x in 0..<680 {
                let down = Int((Double(x - 150) / 340 * 20).rounded())
                if (0..<320).contains(y + down) { tilted.pixels[(y + down) * 680 + x] = car.pixels[y * 680 + x] }
            }
        }
        let level = CarSquish.leveled(tilted, wheels: [wheels[0], .init(x: 490, y: 240, radius: 45)])
        XCTAssertEqual(level.wheels[0].y, level.wheels[1].y, accuracy: 0.5)
        XCTAssertEqual(Double(level.car.height), level.wheels[0].y + 45, accuracy: 4)
    }

    func testSlicesFollowTheSquish() {
        let level = CarSquish.leveled(car, wheels: wheels)
        let slices = CarSquish.slices(level.car, wheels: level.wheels, strength: .medium)
        XCTAssertEqual(slices.first?.to.lowerBound, 0)
        XCTAssertEqual(slices.last?.from.upperBound, 1)
        for (a, b) in zip(slices, slices.dropFirst()) { XCTAssertEqual(a.to.upperBound, b.to.lowerBound, accuracy: 0.002) }
        let length = Double(CarSquish.columns(width: 600, wheels: level.wheels, body: 0.52).count - 1) / 600
        XCTAssertEqual(slices.last?.to.upperBound ?? 0, length, accuracy: 0.002)
        XCTAssertTrue(CarSquish.facesRight(level.car, wheels: level.wheels), "The cabin is on the left")
        XCTAssertEqual(CarSquish.outline(level.car).first?.x ?? 1, 0, accuracy: 0.01)
    }

    func testAFinishedPictureStandsInItsPlace() throws {
        var chibi = PixelImage(width: 300, height: 260)
        for y in 20..<220 { for x in 30..<270 { chibi.pixels[y * 300 + x] = 0xFF11_2233 } }
        let box = try XCTUnwrap(CarSquish.picture(ofFinished: chibi).bounds(minAlpha: 250))
        XCTAssertEqual(box.y + box.height, 440, accuracy: 2)
        XCTAssertEqual(box.height, 430, accuracy: 3)
        XCTAssertEqual(Double(box.x) + Double(box.width) / 2, 400, accuracy: 2)
    }

    func testCarsFromBeforeKeepTheirPicture() throws {
        func read(_ key: String) throws -> GarageCar {
            try JSONDecoder().decode(GarageCar.self, from: Data(#"{"id":"a","name":"b","presetKey":"\#(key)","backgroundKey":"rally","createdAtMs":1}"#.utf8))
        }
        XCTAssertTrue(try read("").photoFirst)
        XCTAssertFalse(try read("coupe-red").photoFirst)
        XCTAssertFalse(try read("").sharesPhoto)
    }

    func testFriendsSeeAPhotoOnlyWhenItIsShared() {
        let car = GarageCar(name: "Mine", presetKey: "", createdAtMs: 0, photoFirst: true)
        func card(art: Data?, photo: Data?) -> FriendCard { FriendCard(car, GarageProgress(), driver: "", style: CardStyle(), art: art, photo: photo) }
        XCTAssertEqual(card(art: nil, photo: nil).preset, .standIn)
        let chibi = card(art: Data([1, 2]), photo: nil)
        XCTAssertEqual(chibi.presetKey, "")
        XCTAssertEqual(chibi.picture?.bytes, 2)
        XCTAssertNil(chibi.scene)
        let real = card(art: Data([1, 2]), photo: Data([1, 2, 3]))
        XCTAssertNil(real.picture)
        XCTAssertEqual(real.scene?.bytes, 3)
    }
}
