import KudariCore
import libwebp
import UIKit

/// Friends' cards, kept on this phone. Used from the main thread.
final class FriendBinder {
    static let shared = FriendBinder()
    static let changed = Notification.Name("KudariBinderChanged")

    private let folder = Storage.folder("friends")
    private var url: URL { folder.appendingPathComponent("binder.json") }
    private let cutOuts = NSCache<NSString, UIImage>()
    /// The newest card first.
    private(set) var cards: [BinderCard]

    private init() {
        cards = Storage.read([BinderCard].self, from: folder.appendingPathComponent("binder.json")) ?? []
    }

    func card(_ carId: String) -> BinderCard? { cards.first { $0.card?.id == carId } }

    /// Adds a scanned card, or updates the one for the same car.
    func add(_ code: String, pictures: [UInt32: Data]) {
        cards = BinderCard.adding(code, to: cards, nowMs: Clock.nowMs)
        if let card = cards.first?.card {
            removePictures(of: card.id)
            for (sum, data) in pictures { try? data.write(to: file(card.id, sum), options: .atomic) }
        }
        persist()
    }

    func remove(_ card: FriendCard) {
        cards.removeAll { $0.card?.id == card.id }
        removePictures(of: card.id)
        persist()
    }

    func picture(_ picture: CardPicture?, of card: FriendCard) -> UIImage? {
        picture.flatMap { try? Data(contentsOf: file(card.id, $0.checksum)) }.flatMap(FriendBinder.decode)
    }

    /// The cut-out car on a card, the way the Garage shows one. Phones send it without its empty border.
    func cutOut(of card: FriendCard) -> UIImage? {
        guard let sum = card.picture?.checksum else { return nil }
        let key = "\(card.id).\(sum)" as NSString
        if let known = cutOuts.object(forKey: key) { return known }
        guard let pixels = picture(card.picture, of: card)?.pixels(), let image = UIImage(CarSquish.picture(ofFinished: pixels)) else { return nil }
        cutOuts.setObject(image, forKey: key)
        return image
    }

    /// The files of every picture in the binder, for a backup.
    var pictureFiles: [String: Data] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent != url.lastPathComponent }.reduce(into: [:]) { out, file in
            out[file.lastPathComponent] = try? Data(contentsOf: file)
        }
    }

    /// Adds the cards that aren't here yet. Returns how many.
    func restore(_ backup: PhoneBackup) -> Int {
        let known = Set(cards.compactMap { $0.card?.id })
        let new = backup.cards.filter { $0.card.map { !known.contains($0.id) } ?? false }
        guard !new.isEmpty else { return 0 }
        for id in new.compactMap({ $0.card?.id }) {
            for (name, data) in backup.pictures where name.hasPrefix("\(id).") {
                try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
            }
        }
        cards = (cards + new).sorted { $0.updatedAtMs > $1.updatedAtMs }
        persist()
        return new.count
    }

    private func file(_ id: String, _ sum: UInt32) -> URL { folder.appendingPathComponent("\(id).\(String(sum, radix: 16))") }

    private func removePictures(of id: String) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("\(id).") { try? FileManager.default.removeItem(at: file) }
    }

    private func persist() {
        do { try Storage.write(cards, to: url) } catch {
            NSLog("Kudari could not save the binder: %@", error.localizedDescription)
        }
        NotificationCenter.default.post(name: FriendBinder.changed, object: nil)
    }

    // MARK: Pictures

    private static let maxPixels = 1024

    /// A picture from someone else's phone. Its size is checked before it is opened.
    static func decode(_ data: Data) -> UIImage? {
        decodeWebP(data) ?? decodeOther(data)
    }

    private static func decodeOther(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              (1...maxPixels).contains(width), (1...maxPixels).contains(height)
        else { return nil }
        return UIImage(data: data)
    }

    private static func decodeWebP(_ data: Data) -> UIImage? {
        let bytes = [UInt8](data)
        var width: Int32 = 0, height: Int32 = 0
        guard WebPGetInfo(bytes, bytes.count, &width, &height) != 0,
              (1...maxPixels).contains(Int(width)), (1...maxPixels).contains(Int(height)),
              let pixels = WebPDecodeRGBA(bytes, bytes.count, &width, &height)
        else { return nil }
        let row = Int(width) * 4
        let copy = Data(bytes: pixels, count: row * Int(height))
        WebPFree(pixels)
        guard let provider = CGDataProvider(data: copy as CFData),
              let image = CGImage(
                  width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              )
        else { return nil }
        return UIImage(cgImage: image)
    }

    /// A chibi car without its empty border, as WebP small enough to send as QR codes.
    static func smallCutOut(_ art: UIImage) -> Data? {
        guard let pixels = art.pixels(), let box = pixels.bounds(minAlpha: 16),
              let car = UIImage(pixels.cropped(x: box.x, y: box.y, width: box.width, height: box.height))
        else { return nil }
        for width in [360, 300, 240, 180, 130] as [CGFloat] {
            guard let small = car.scaled(toFit: width).pixels() else { return nil }
            var rgba = [UInt8]()
            rgba.reserveCapacity(small.pixels.count * 4)
            for p in small.pixels { rgba += [UInt8(p >> 16 & 0xFF), UInt8(p >> 8 & 0xFF), UInt8(p & 0xFF), UInt8(p >> 24)] }
            for quality in [80, 60, 40] as [Float] {
                var bytes: UnsafeMutablePointer<UInt8>?
                let count = WebPEncodeRGBA(rgba, Int32(small.width), Int32(small.height), Int32(small.width * 4), quality, &bytes)
                defer { WebPFree(bytes) }
                if let bytes = bytes, (1...FriendCardCode.maxSceneBytes).contains(count) { return Data(bytes: bytes, count: count) }
            }
        }
        return nil
    }

    /// The photo of a car, small enough to send as QR codes.
    static func smallCopy(_ photo: UIImage) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        for width in [360, 300, 240, 180] as [CGFloat] {
            let size = CGSize(width: width, height: (width * photo.size.height / photo.size.width).rounded())
            let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
            for quality in [0.6, 0.45, 0.3] as [CGFloat] {
                if let data = small.jpegData(compressionQuality: quality), data.count <= FriendCardCode.maxSceneBytes { return data }
            }
        }
        return nil
    }
}

extension GarageStore {
    /// One of the driver's own cars as friends get it, with the picture that goes with it: the photo
    /// of the real car only when the driver turned that on.
    func friendCard(for car: GarageCar) -> (card: FriendCard, picture: Data?) {
        let photo = car.photoFirst && car.sharesPhoto ? self.photo(of: car).flatMap(FriendBinder.smallCopy) : nil
        let art = car.preset == nil && photo == nil ? chibi(of: car).flatMap(FriendBinder.smallCutOut) : nil
        let card = FriendCard(car, progress(of: car), driver: Preferences.driverName, style: Preferences.cardStyle, art: art, photo: photo)
        return (card, photo ?? art)
    }
}
