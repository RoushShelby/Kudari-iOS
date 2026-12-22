import UIKit

enum Theme {
    static let accent = UIColor(red: 0.918, green: 0.345, blue: 0.047, alpha: 1) // Kudari orange, #EA580C

    static func speedFont(size: CGFloat) -> UIFont {
        UIFont(name: "SairaCondensed-Bold", size: size) ?? .systemFont(ofSize: size, weight: .bold)
    }

    static func bodyFont(size: CGFloat) -> UIFont {
        UIFont(name: "Geist-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium)
    }
}
