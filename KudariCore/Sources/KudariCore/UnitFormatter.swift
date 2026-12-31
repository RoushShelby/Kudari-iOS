import Foundation

/// Numbers as the app shows them. Same wording and rounding as the Android app.
public enum UnitFormatter {
    public static let gravityMs2 = 9.80665
    static let metersPerMile = 1609.344
    static let feetPerMeter = 3.28084

    public static func speed(mph: Double, metric: Bool) -> String {
        let unit: SpeedUnit = metric ? .kmh : .mph
        return "\(unit.display(mph: mph)) \(unit.label)"
    }

    public static func distance(_ meters: Double, metric: Bool) -> String {
        let m = max(0, meters)
        if metric {
            return m < 1000 ? format("%.0f m", m) : format("%.2f km", m / 1000)
        }
        let miles = m / metersPerMile
        return miles < 0.1 ? format("%.0f ft", m * feetPerMeter) : format("%.2f mi", miles)
    }

    /// "113,150"
    public static func count(_ n: Int) -> String {
        let digits = Array(String(abs(n)))
        return (n < 0 ? "-" : "") + digits.enumerated().map { ($0 > 0 && (digits.count - $0) % 3 == 0 ? "," : "") + String($1) }.joined()
    }

    public static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 { return format("%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return format("%02d:%02d", s / 60, s % 60)
    }

    public static func g(_ value: Double) -> String { format("%.2f g", max(0, value)) }

    static func format(_ format: String, _ args: CVarArg...) -> String {
        String(format: format, locale: Locale(identifier: "en_US_POSIX"), arguments: args)
    }
}
