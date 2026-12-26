import SwiftUI

/// Precision WHOOP 265° open-bottom instrument dial with radial ticks,
/// optional optimal target bracket on the rim, condensed readout, and chevron gap label.
struct WhoopRingGauge: View {
    let title: String
    let valueText: String
    let unitText: String?
    let progress: Double
    let color: Color
    var size: CGFloat = 104
    var lineWidth: CGFloat = 7
    var showSubtitle: Bool = false
    var subtitle: String? = nil
    var targetRange: ClosedRange<Double>? = nil
    var showChevron: Bool = false

    // 265° sweep starting at 137.5° (bottom-left) to 42.5° (bottom-right)
    private let startAngleDeg: Double = 137.5
    private let sweepDeg: Double = 265.0
    private var arcFraction: CGFloat { CGFloat(sweepDeg / 360.0) }
    private var clampedProgress: Double { min(1.0, max(0.0, progress)) }

    var body: some View {
        ZStack {
            // Precision radial tick marks inside bezel
            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let outerR = min(canvasSize.width, canvasSize.height) / 2 - lineWidth - 4.5
                guard outerR > 14 else { return }
                let tickCount = size >= 150 ? 28 : 18
                for i in 0...tickCount {
                    let frac = Double(i) / Double(tickCount)
                    let deg = startAngleDeg + frac * sweepDeg
                    let rad = deg * .pi / 180.0
                    let isMajor = (i == 0 || i == tickCount || i == tickCount / 2 || i == tickCount / 4 || i == (tickCount * 3) / 4)
                    let len: CGFloat = isMajor ? (size >= 150 ? 5.5 : 3.8) : (size >= 150 ? 3.0 : 2.0)
                    let p1 = CGPoint(
                        x: center.x + CGFloat(cos(rad)) * outerR,
                        y: center.y + CGFloat(sin(rad)) * outerR
                    )
                    let p2 = CGPoint(
                        x: center.x + CGFloat(cos(rad)) * (outerR - len),
                        y: center.y + CGFloat(sin(rad)) * (outerR - len)
                    )
                    var path = Path()
                    path.move(to: p1)
                    path.addLine(to: p2)
                    let isLit = clampedProgress > 0.005 && frac <= clampedProgress
                    context.stroke(
                        path,
                        with: .color(isLit ? color.opacity(isMajor ? 0.65 : 0.35) : Color.white.opacity(isMajor ? 0.18 : 0.08)),
                        lineWidth: isMajor ? 1.2 : 0.8
                    )
                }
            }

            // Recessed dark graphite horseshoe track
            Circle()
                .trim(from: 0, to: arcFraction)
                .stroke(
                    WhoopTheme.bgElevated,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(startAngleDeg))

            // Subtle inner track edge
            Circle()
                .trim(from: 0, to: arcFraction)
                .stroke(
                    Color.white.opacity(0.05),
                    style: StrokeStyle(lineWidth: 0.75, lineCap: .round)
                )
                .padding(lineWidth / 2)
                .rotationEffect(.degrees(startAngleDeg))

            // Optional Optimal Target Bracket on the gauge track (e.g. Strain 13.5–17.1)
            if let range = targetRange {
                let lo = CGFloat(min(1.0, max(0.0, range.lowerBound))) * arcFraction
                let hi = CGFloat(min(1.0, max(0.0, range.upperBound))) * arcFraction
                if hi > lo {
                    Circle()
                        .trim(from: lo, to: hi)
                        .stroke(
                            color.opacity(0.32),
                            style: StrokeStyle(lineWidth: lineWidth + 2.5, lineCap: .butt)
                        )
                        .rotationEffect(.degrees(startAngleDeg))
                }
            }

            // Active progress arc
            if clampedProgress > 0.003 {
                let activeTrim = arcFraction * CGFloat(clampedProgress)
                Circle()
                    .trim(from: 0, to: activeTrim)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [color.opacity(0.78), color]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(sweepDeg * max(0.08, clampedProgress))
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(startAngleDeg))
                    .shadow(color: color.opacity(0.38), radius: 5, x: 0, y: 0)
                    .animation(.easeOut(duration: 0.65), value: clampedProgress)

                // Precision bright endpoint cap dot on hero gauges
                if size >= 140 {
                    GeometryReader { geo in
                        let r = min(geo.size.width, geo.size.height) / 2
                        let endDeg = startAngleDeg + sweepDeg * clampedProgress
                        let endRad = endDeg * .pi / 180.0
                        Circle()
                            .fill(Color.white)
                            .frame(width: lineWidth * 0.52, height: lineWidth * 0.52)
                            .shadow(color: color, radius: 4)
                            .position(
                                x: r + CGFloat(cos(endRad)) * r,
                                y: r + CGFloat(sin(endRad)) * r
                            )
                    }
                }
            }

            // Center tabular athletic readout
            VStack(spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                    Text(valueText)
                        .font(.system(size: size * 0.31, weight: .semibold).width(.condensed))
                        .monospacedDigit()
                        .tracking(-0.2)
                        .foregroundColor(WhoopTheme.textPrimary)
                    if let unit = unitText {
                        Text(unit)
                            .font(.system(size: size * 0.14, weight: .medium).width(.condensed))
                            .foregroundColor(WhoopTheme.textSecondary)
                    }
                }

                if showSubtitle, let sub = subtitle {
                    Text(sub)
                        .font(.system(size: max(8.5, size * 0.068), weight: .bold))
                        .tracking(1.2)
                        .foregroundColor(color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(color.opacity(0.13))
                        .clipShape(Capsule())
                        .padding(.top, 2)
                }
            }
            .offset(y: -size * 0.03)

            // Bottom open-arc gap label (`SLEEP ›`, `RECOVERY ›`, `STRAIN ›`)
            VStack {
                Spacer()
                HStack(spacing: 2.5) {
                    Text(title)
                        .font(.system(size: size >= 150 ? 11 : 9.5, weight: .bold))
                        .tracking(1.5)
                        .foregroundColor(WhoopTheme.textSecondary)
                    if showChevron {
                        Image(systemName: "chevron.right")
                            .font(.system(size: size >= 150 ? 8.5 : 7.5, weight: .heavy))
                            .foregroundColor(color.opacity(0.85))
                    }
                }
                .offset(y: size >= 150 ? 2 : 3)
            }
        }
        .frame(width: size, height: size)
    }
}

struct WhoopTriadGaugesView: View {
    let sleepPercent: Int
    let recoveryScore: Int
    let recoveryZone: RecoveryZone
    let dayStrain: Double
    var optimalStrainLow: Double = 10.0
    var optimalStrainHigh: Double = 14.0
    let onSelectTab: (VitroTab) -> Void

    private var recoveryColor: Color {
        WhoopTheme.color(for: recoveryZone)
    }

    var body: some View {
        ZStack {
            // Subtle focused radial spotlight behind center Recovery dial
            RadialGradient(
                colors: [recoveryColor.opacity(0.16), Color.clear],
                center: .center,
                startRadius: 8,
                endRadius: 135
            )
            .frame(height: 138)
            .allowsHitTesting(false)

            HStack(alignment: .center, spacing: 4) {
                Button {
                    WhoopTheme.hapticLight()
                    onSelectTab(.sleep)
                } label: {
                    WhoopRingGauge(
                        title: "SLEEP",
                        valueText: sleepPercent > 0 ? "\(sleepPercent)" : "—",
                        unitText: sleepPercent > 0 ? "%" : nil,
                        progress: Double(sleepPercent) / 100.0,
                        color: WhoopTheme.sleepBlue,
                        size: 102,
                        lineWidth: 6.5,
                        showChevron: true
                    )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)

                Button {
                    WhoopTheme.hapticLight()
                    onSelectTab(.recovery)
                } label: {
                    WhoopRingGauge(
                        title: "RECOVERY",
                        valueText: "\(recoveryScore)",
                        unitText: "%",
                        progress: Double(recoveryScore) / 100.0,
                        color: recoveryColor,
                        size: 122,
                        lineWidth: 8.0,
                        showChevron: true
                    )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)

                Button {
                    WhoopTheme.hapticLight()
                    onSelectTab(.strain)
                } label: {
                    WhoopRingGauge(
                        title: "STRAIN",
                        valueText: String(format: "%.1f", dayStrain),
                        unitText: nil,
                        progress: dayStrain / 21.0,
                        color: WhoopTheme.strainBlue,
                        size: 102,
                        lineWidth: 6.5,
                        targetRange: (optimalStrainLow / 21.0)...(optimalStrainHigh / 21.0),
                        showChevron: true
                    )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
    }
}
