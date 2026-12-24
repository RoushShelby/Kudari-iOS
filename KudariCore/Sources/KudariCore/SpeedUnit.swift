public enum SpeedUnit: String {
    case mph
    case kmh

    public static let mphPerMeterPerSecond = 2.23693629
    private static let kmhPerMph = 1.609344

    public var label: String { self == .mph ? "mph" : "km/h" }
    public var other: SpeedUnit { self == .mph ? .kmh : .mph }

    /// The whole number shown on the speedometer.
    public func display(mph: Double) -> Int {
        let value = self == .mph ? mph : mph * SpeedUnit.kmhPerMph
        return Int(max(0, value).rounded())
    }
}
