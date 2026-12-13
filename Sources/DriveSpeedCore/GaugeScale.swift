public enum GaugeScale {
    public static let maximum = 4_000.0

    public static func fraction(for megabytesPerSecond: Double) -> Double {
        min(1, max(0, megabytesPerSecond / maximum))
    }
}
