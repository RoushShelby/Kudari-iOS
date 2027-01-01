import CoreML
import KudariCore
import UIKit

/// Finds the car in a photo with a small model that comes with the app. The photo never leaves the phone.
final class CarFinder {
    static let shared = CarFinder()
    /// Photos are made this small first, which is plenty for a picture 640 pixels wide.
    static let maxSide: CGFloat = 1600
    private static let input = 512

    private let queue = DispatchQueue(label: "com.kudari.carfinder", qos: .userInitiated)
    /// Only used on `queue`.
    private lazy var model: MLModel? = {
        let setup = MLModelConfiguration()
        #if targetEnvironment(simulator)
        setup.computeUnits = .cpuOnly
        #endif
        guard let url = Bundle.main.url(forResource: "CarFinder", withExtension: "mlmodelc") else { return nil }
        return try? MLModel(contentsOf: url, configuration: setup)
    }()

    /// Finds the car at a point, given as shares of the photo, or else in the middle.
    func find(in photo: UIImage, at point: CGPoint?, then done: @escaping (CarMask?) -> Void) {
        queue.async {
            let mask = self.mask(photo, point)
            DispatchQueue.main.async { done(mask) }
        }
    }

    private func mask(_ photo: UIImage, _ point: CGPoint?) -> CarMask? {
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1), start = point ?? CGPoint(x: 0.5, y: 0.55)
        guard var rough = outline(photo, whole, start), let found = rough.keepPiece(x: Double(start.x), y: Double(start.y)) else { return nil }
        // Once more, now only looking at the car, for a finer outline.
        let box = CGRect(x: found.x, y: found.y, width: found.width, height: found.height)
        let part = box.insetBy(dx: -box.width * 0.08, dy: -box.height * 0.12).intersection(whole)
        let aim = point.flatMap { box.contains($0) ? $0 : nil } ?? CGPoint(x: box.midX, y: box.minY + box.height * 0.6)
        let inPart = CGPoint(x: (aim.x - part.minX) / part.width, y: (aim.y - part.minY) / part.height)
        guard var fine = outline(photo, part, inPart), fine.keepPiece(x: Double(inPart.x), y: Double(inPart.y)) != nil else { return nil }
        return CarMask(width: Int(photo.size.width), height: Int(photo.size.height), part: part, outline: fine)
    }

    /// Asks the model about a part of the photo.
    private func outline(_ photo: UIImage, _ part: CGRect, _ point: CGPoint) -> CarSquish.Outline? {
        let side = CarFinder.input, size = CGFloat(side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            context.cgContext.interpolationQuality = .high
            photo.draw(in: CGRect(x: -part.minX / part.width * size, y: -part.minY / part.height * size, width: size / part.width, height: size / part.height))
        }
        guard let model = model, let pixels = small.pixels()?.pixels,
              let input = try? MLMultiArray(shape: [4, NSNumber(value: side), NSNumber(value: side)], dataType: .float32)
        else { return nil }
        let count = side * side, values = input.dataPointer.bindMemory(to: Float.self, capacity: count * 4)
        for (i, p) in pixels.enumerated() {
            values[i] = Float(p >> 16 & 0xFF) / 255
            values[count + i] = Float(p >> 8 & 0xFF) / 255
            values[2 * count + i] = Float(p & 0xFF) / 255
            let dx = CGFloat(i % side) - point.x * size, dy = CGFloat(i / side) - point.y * size
            values[3 * count + i] = dx * dx + dy * dy <= 25 ? 1 : 0
        }
        guard let answer = try? model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input": input])),
              let output = answer.featureValue(for: "output")?.multiArrayValue
        else { return nil }
        let wide = Int(Double(output.count).squareRoot())
        let numbers: [Float]
        if output.dataType == .float32 {
            numbers = Array(UnsafeBufferPointer(start: output.dataPointer.bindMemory(to: Float.self, capacity: output.count), count: output.count))
        } else {
            numbers = (0..<output.count).map { output[$0].floatValue }
        }
        return wide * wide == numbers.count ? CarSquish.Outline(size: wide, values: numbers) : nil
    }
}

/// Which pixels of a photo are not the car. Drawing on it corrects the cut-out.
final class CarMask {
    let width: Int
    let height: Int
    private let context: CGContext
    private var earlier: [Data] = []

    init?(width: Int, height: Int, part: CGRect, outline: CarSquish.Outline) {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ), let data = context.data else { return nil }
        self.width = width
        self.height = height
        self.context = context
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height)
        for i in 0..<width * height { bytes[i] = 255 }
        let left = Int(part.minX * CGFloat(width)), top = Int(part.minY * CGFloat(height))
        let across = min(width - left, Int(part.width * CGFloat(width))), down = min(height - top, Int(part.height * CGFloat(height)))
        guard across > 0, down > 0 else { return nil }
        let alpha = outline.alpha(width: across, height: down)
        for y in 0..<down {
            for x in 0..<across { bytes[(top + y) * width + left + x] = UInt8((1 - alpha[y * across + x]) * 255) }
        }
        // Drawn on with the top left corner as the start, like everything on the screen.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setLineCap(.round)
    }

    /// Solid where the background is.
    var background: CGImage? { context.makeImage() }

    /// How solid the car is at each pixel.
    var alpha: [Float] {
        guard let data = context.data else { return [] }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height)
        return (0..<width * height).map { 1 - Float(bytes[$0]) / 255 }
    }

    /// Call before a stroke, so it can be undone.
    func remember() {
        guard let data = context.data else { return }
        earlier = earlier.suffix(9) + [Data(bytes: data, count: width * height)]
    }

    var canUndo: Bool { !earlier.isEmpty }

    func undo() {
        guard let last = earlier.popLast(), let data = context.data else { return }
        last.copyBytes(to: data.bindMemory(to: UInt8.self, capacity: last.count), count: last.count)
    }

    /// Paints from one pixel to another, either taking away from the car or adding to it.
    func draw(from: CGPoint, to: CGPoint, width: CGFloat, erases: Bool) {
        context.setBlendMode(erases ? .normal : .clear)
        context.setStrokeColor(gray: 0, alpha: 1)
        context.setLineWidth(width)
        context.move(to: from)
        context.addLine(to: to)
        context.strokePath()
    }
}

extension UIImage {
    /// The picture's pixels, or nil when it can't be drawn.
    func pixels() -> PixelImage? {
        let w = Int((size.width * scale).rounded()), h = Int((size.height * scale).rounded())
        guard w > 0, h > 0 else { return nil }
        var pixels = [UInt32](repeating: 0, count: w * h)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return false }
            UIGraphicsPushContext(context)
            context.translateBy(x: 0, y: CGFloat(h))
            context.scaleBy(x: 1, y: -1)
            draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            UIGraphicsPopContext()
            return true
        }
        guard isDrawn else { return nil }
        for i in pixels.indices {
            let p = pixels[i], a = p >> 24
            guard a > 0, a < 255 else { continue }
            func whole(_ c: UInt32) -> UInt32 { min(255, (c * 255 + a / 2) / a) }
            pixels[i] = a << 24 | whole(p >> 16 & 0xFF) << 16 | whole(p >> 8 & 0xFF) << 8 | whole(p & 0xFF)
        }
        return PixelImage(width: w, height: h, pixels: pixels)
    }

    convenience init?(_ image: PixelImage) {
        let data = image.pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData), let picture = CGImage(
            width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.first.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        ) else { return nil }
        self.init(cgImage: picture)
    }

    /// An upright copy at most this many pixels wide and high. Only its pixels are kept, so the place it was taken is not.
    func scaled(toFit side: CGFloat) -> UIImage {
        let factor = min(1, side / (max(size.width, size.height) * scale)) * scale
        let small = CGSize(width: max(1, (size.width * factor).rounded()), height: max(1, (size.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: small, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            draw(in: CGRect(origin: .zero, size: small))
        }
    }
}
