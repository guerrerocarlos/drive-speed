import Testing
@testable import DriveSpeedCore

@Test func gaugeHasFixedMaximumAndPreservesFastReadings() {
    #expect(GaugeScale.maximum == 4_000)
    #expect(GaugeScale.fraction(for: 0) == 0)
    #expect(GaugeScale.fraction(for: 2_000) == 0.5)
    #expect(GaugeScale.fraction(for: 4_000) == 1)
    let sample = SpeedSample(phase: .read, bytes: 800_000_000, seconds: 0.125, complete: true)
    #expect(GaugeScale.fraction(for: sample.megabytesPerSecond) == 1)
    #expect(sample.megabytesPerSecond == 6_400)
}
