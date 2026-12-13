import SwiftUI
import DriveSpeedCore

struct SpeedGauge: View {
    let writing: Bool
    let speed: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String { writing ? "Write" : "Read" }
    private var tint: Color { writing ? Color(red: 1, green: 0.62, blue: 0.27) : Color(red: 0.21, green: 0.89, blue: 0.79) }
    private var start: Color { writing ? Color(red: 1, green: 0.34, blue: 0.27) : Color(red: 0.1, green: 0.56, blue: 1) }
    private var value: String {
        guard let speed else { return "0" }
        return speed.formatted(.number.grouping(.never).precision(.fractionLength(speed < 10 ? 2 : 1)))
    }

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [tint.opacity(0.065), .clear],
                                         center: .center, startRadius: 15, endRadius: 134))
            let track = StrokeStyle(lineWidth: 11, lineCap: .round)
            DialArc(fraction: 1)
                .stroke(tint.opacity(0.16), style: track)
            DialArc(fraction: GaugeScale.fraction(for: speed ?? 0))
                .stroke(AngularGradient(colors: [start, tint, tint], center: .center,
                                        startAngle: .degrees(140), endAngle: .degrees(400)), style: track)
                .shadow(color: tint.opacity(0.28), radius: 6)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: speed)
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.rotate(by: .degrees(140))
                for index in 0...52 {
                    let major = index.isMultiple(of: 4)
                    var tick = Path()
                    tick.move(to: CGPoint(x: 106, y: 0))
                    tick.addLine(to: CGPoint(x: major ? 97 : 102, y: 0))
                    context.stroke(tick, with: .color(.white.opacity(major ? 0.52 : 0.24)),
                                   style: StrokeStyle(lineWidth: major ? 1.6 : 1, lineCap: .round))
                    context.rotate(by: .degrees(5))
                }
            }
            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: writing ? "arrow.down.to.line" : "arrow.up.to.line")
                    Text(title)
                }
                .foregroundStyle(tint)
                .font(.system(size: 17, weight: .semibold))
                Text(value)
                    .font(.system(size: 51, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.58)
                    .frame(width: 182, height: 60)
                Text("MB/s")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .offset(y: 4)
            Group {
                Text("0").offset(x: -91, y: 97)
                Text(GaugeScale.maximum.formatted(.number.precision(.fractionLength(0)))).offset(x: 91, y: 97)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .frame(width: 240, height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(speed == nil ? "Ready" : "\(value) megabytes per second")
    }
}

private struct DialArc: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2,
                    startAngle: .degrees(140), endAngle: .degrees(140 + 260 * fraction),
                    clockwise: false)
        return path
    }
}
