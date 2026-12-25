import SwiftUI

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

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Dark recessed ring track
                Circle()
                    .stroke(WhoopTheme.bgElevated, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

                if progress > 0.001 {
                    // Subtle outer halo
                    Circle()
                        .trim(from: 0, to: CGFloat(min(1.0, progress)))
                        .stroke(color.opacity(0.22), style: StrokeStyle(lineWidth: lineWidth + 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))

                    // Main active arc
                    Circle()
                        .trim(from: 0, to: CGFloat(min(1.0, progress)))
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(colors: [color.opacity(0.75), color]),
                                center: .center,
                                startAngle: .degrees(0),
                                endAngle: .degrees(360 * min(1.0, progress))
                            ),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.7), value: progress)
                }

                // Center numeric readout
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(valueText)
                            .font(.system(size: size * 0.28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textPrimary)
                        if let unit = unitText {
                            Text(unit)
                                .font(.system(size: size * 0.14, weight: .semibold, design: .rounded))
                                .foregroundColor(WhoopTheme.textSecondary)
                        }
                    }
                    if showSubtitle, let sub = subtitle {
                        Text(sub)
                            .font(.system(size: max(9, size * 0.08), weight: .semibold))
                            .tracking(0.9)
                            .foregroundColor(color)
                            .padding(.top, 2)
                    }
                }
            }
            .frame(width: size, height: size)

            Text(title)
                .whoopHeader(color: WhoopTheme.textSecondary, size: size >= 150 ? 12 : 10)
        }
    }
}

struct WhoopTriadGaugesView: View {
    let sleepPercent: Int
    let recoveryScore: Int
    let recoveryZone: RecoveryZone
    let dayStrain: Double
    let onSelectTab: (VitroTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button {
                onSelectTab(.sleep)
            } label: {
                WhoopRingGauge(
                    title: "SLEEP",
                    valueText: sleepPercent > 0 ? "\(sleepPercent)" : "—",
                    unitText: sleepPercent > 0 ? "%" : nil,
                    progress: Double(sleepPercent) / 100.0,
                    color: WhoopTheme.sleepBlue,
                    size: 98,
                    lineWidth: 6.5
                )
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            Button {
                onSelectTab(.recovery)
            } label: {
                WhoopRingGauge(
                    title: "RECOVERY",
                    valueText: "\(recoveryScore)",
                    unitText: "%",
                    progress: Double(recoveryScore) / 100.0,
                    color: WhoopTheme.color(for: recoveryZone),
                    size: 112,
                    lineWidth: 7.5
                )
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            Button {
                onSelectTab(.strain)
            } label: {
                WhoopRingGauge(
                    title: "STRAIN",
                    valueText: String(format: "%.1f", dayStrain),
                    unitText: nil,
                    progress: dayStrain / 21.0,
                    color: WhoopTheme.strainBlue,
                    size: 98,
                    lineWidth: 6.5
                )
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 8)
    }
}
