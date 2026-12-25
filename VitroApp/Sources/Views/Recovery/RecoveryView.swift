import SwiftUI
import Charts

struct RecoveryView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onOpenDevice: () -> Void

    private var day: DailySummary { store.currentSummary }
    private var history: [DailySummary] { store.sortedSummaries }
    private var zoneColor: Color { WhoopTheme.color(for: day.recoveryZone) }
    private var baseHRV: Double? { WhoopMetricsEngine.rollingAverageHRV(history, excluding: day.dateKey) }
    private var baseRHR: Double? { WhoopMetricsEngine.rollingAverageRHR(history, excluding: day.dateKey) }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            LinearGradient(
                colors: [zoneColor.opacity(0.16), WhoopTheme.bgPrimary.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 275)
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 15) {
                    headerBar

                    WhoopRingGauge(
                        title: day.recoveryZone.title,
                        valueText: "\(day.recoveryScore)",
                        unitText: "%",
                        progress: Double(day.recoveryScore) / 100.0,
                        color: zoneColor,
                        size: 190,
                        lineWidth: 13,
                        showSubtitle: true,
                        subtitle: "\(day.recoveryZone.shortLabel.uppercased()) READINESS"
                    )
                    .padding(.top, 4)

                    coachInsightCard

                    driversCard

                    recoveryTrendCard

                    hrvTrendCard

                    Spacer(minLength: 92)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .refreshable {
                ble.syncAll()
            }

            // Status-bar fade scrim so scrolled cards never collide with clock / Dynamic Island
            LinearGradient(
                colors: [WhoopTheme.bgPrimary, WhoopTheme.bgPrimary.opacity(0.82), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 56)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
    }

    private var headerBar: some View {
        ZStack {
            HStack {
                Text("RECOVERY")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 13)
                Spacer()
                BandStatusPill(ble: ble, store: store, action: onOpenDevice)
            }
            WhoopDateSelectorPill(store: store)
        }
    }

    private var coachInsightCard: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(zoneColor)
                .frame(width: 3.5)

            VStack(alignment: .leading, spacing: 4) {
                Text("RECOVERY INSIGHT")
                    .whoopHeader(color: zoneColor, size: 9.5)
                Text(recommendationCopy)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(WhoopTheme.textPrimary.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .whoopCard(cornerRadius: 14, padding: 13, accent: zoneColor)
    }

    private var recommendationCopy: String {
        switch day.recoveryZone {
        case .green:
            return String(format: "Autonomic readiness is elevated. Your body is primed to absorb training load — target %.1f–%.1f Day Strain.", day.optimalStrainLow, day.optimalStrainHigh)
        case .yellow:
            return String(format: "Baseline recovery is stable. Maintain fitness with controlled effort around %.1f–%.1f Day Strain.", day.optimalStrainLow, day.optimalStrainHigh)
        case .red:
            return String(format: "Recovery signals are suppressed. Prioritize active mobility (%.1f–%.1f Strain), hydration, and earlier bedtime.", day.optimalStrainLow, day.optimalStrainHigh)
        }
    }

    private var driversCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("RECOVERY PILLARS")
                    .whoopHeader()
                Spacer()
                Text(baseHRV != nil ? "14D ROLLING BASELINE" : "CALIBRATING BASELINE")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }
            .padding(.bottom, 10)

            driverRow(
                title: "HEART RATE VARIABILITY",
                value: day.hrvMs > 0 ? "\(day.hrvMs) ms" : "—",
                baseline: baseHRV.map { String(format: "Avg %.0f ms", $0) } ?? "Day 1 reference",
                progress: {
                    guard day.hrvMs > 0 else { return 0.0 }
                    guard let b = baseHRV else { return 0.66 }
                    return min(1.0, Double(day.hrvMs) / max(1.0, b * 1.35))
                }(),
                color: {
                    guard day.hrvMs > 0 else { return WhoopTheme.textMuted }
                    guard let b = baseHRV else { return WhoopTheme.recoveryGreen }
                    return Double(day.hrvMs) >= b ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow
                }(),
                icon: "waveform.path.ecg"
            )

            Divider().overlay(WhoopTheme.divider)

            driverRow(
                title: "RESTING HEART RATE",
                value: day.restingHR > 0 ? "\(day.restingHR) bpm" : "—",
                baseline: baseRHR.map { String(format: "Avg %.0f bpm", $0) } ?? "Day 1 reference",
                progress: {
                    guard day.restingHR > 0 else { return 0.0 }
                    guard let b = baseRHR else { return 0.66 }
                    return min(1.0, max(0.15, (b + 15 - Double(day.restingHR)) / 30.0))
                }(),
                color: {
                    guard day.restingHR > 0 else { return WhoopTheme.textMuted }
                    guard let b = baseRHR else { return WhoopTheme.recoveryGreen }
                    return Double(day.restingHR) <= b ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow
                }(),
                icon: "heart.fill"
            )

            Divider().overlay(WhoopTheme.divider)

            driverRow(
                title: "SLEEP PERFORMANCE",
                value: day.sleepSession != nil ? "\(day.sleepPerformance)%" : "—",
                baseline: day.sleepSession != nil ? "Goal 100%" : "Pending overnight sleep",
                progress: day.sleepSession != nil ? Double(day.sleepPerformance) / 100.0 : 0.0,
                color: day.sleepSession != nil ? WhoopTheme.sleepBlue : WhoopTheme.textMuted,
                icon: "moon.fill"
            )

            Divider().overlay(WhoopTheme.divider)

            driverRow(
                title: "BLOOD OXYGEN (SpO₂)",
                value: day.avgSpO2 > 0 ? String(format: "%.1f%%", day.avgSpO2) : "—",
                baseline: "Optimal 95–100%",
                progress: day.avgSpO2 > 0 ? max(0.1, (day.avgSpO2 - 85.0) / 15.0) : 0.0,
                color: day.avgSpO2 == 0 ? WhoopTheme.textMuted : (day.avgSpO2 >= 95 ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryRed),
                icon: "drop.fill",
                preserveCase: true
            )
        }
        .whoopCard()
    }

    private func driverRow(title: String, value: String, baseline: String, progress: Double, color: Color, icon: String, preserveCase: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(color)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 10, preserveCase: preserveCase)
                    Text(baseline)
                        .font(.system(size: 10).width(.condensed))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                Spacer()
                Text(value)
                    .whoopMetric(size: 20, weight: .heavy)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(WhoopTheme.bgElevated).frame(height: 5.5)
                    if progress > 0.001 {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [color.opacity(0.65), color],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * CGFloat(max(0.06, min(1.0, progress))), height: 5.5)
                    }
                }
            }
            .frame(height: 5.5)
        }
        .padding(.vertical, 10)
    }

    private var recoveryTrendCard: some View {
        let validHistory = history.filter { $0.recoveryScore > 0 }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("14-DAY RECOVERY")
                    .whoopHeader()
                Spacer()
                Text("\(validHistory.count)D RECORDED")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }

            Chart(validHistory) { item in
                RuleMark(y: .value("Green Threshold", 67))
                    .lineStyle(StrokeStyle(lineWidth: 0.7, dash: [4, 4]))
                    .foregroundStyle(WhoopTheme.recoveryGreen.opacity(0.28))

                RuleMark(y: .value("Yellow Threshold", 34))
                    .lineStyle(StrokeStyle(lineWidth: 0.7, dash: [4, 4]))
                    .foregroundStyle(WhoopTheme.recoveryYellow.opacity(0.24))

                BarMark(
                    x: .value("Day", DateKeyFormatter.date(from: item.dateKey), unit: .day),
                    y: .value("Recovery", item.recoveryScore),
                    width: .fixed(validHistory.count <= 3 ? 22 : 13)
                )
                .foregroundStyle(WhoopTheme.color(for: item.recoveryZone))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .chartYScale(domain: 0...100)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: max(1, validHistory.count / 4))) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.system(size: 9, weight: .semibold).width(.condensed))
                        .foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 34, 67, 100]) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel()
                        .font(.system(size: 9, weight: .semibold).width(.condensed))
                        .foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .frame(height: 144)
        }
        .whoopCard()
    }

    private var hrvTrendCard: some View {
        let validHRV = history.filter { $0.hrvMs > 0 }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("HRV TREND (MS)")
                    .whoopHeader()
                Spacer()
                if let avg = baseHRV {
                    Text(String(format: "AVG %.0f MS", avg))
                        .whoopHeader(color: WhoopTheme.recoveryGreen, size: 9.5)
                }
            }

            Chart(validHRV) { item in
                AreaMark(
                    x: .value("Day", DateKeyFormatter.date(from: item.dateKey), unit: .day),
                    y: .value("HRV", item.hrvMs)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(
                    LinearGradient(
                        colors: [WhoopTheme.recoveryGreen.opacity(0.22), WhoopTheme.recoveryGreen.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Day", DateKeyFormatter.date(from: item.dateKey), unit: .day),
                    y: .value("HRV", item.hrvMs)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(WhoopTheme.recoveryGreen)
                .lineStyle(StrokeStyle(lineWidth: 2.2))

                PointMark(
                    x: .value("Day", DateKeyFormatter.date(from: item.dateKey), unit: .day),
                    y: .value("HRV", item.hrvMs)
                )
                .symbolSize(36)
                .foregroundStyle(WhoopTheme.recoveryGreen)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: max(1, validHRV.count / 4))) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.system(size: 9, weight: .semibold).width(.condensed))
                        .foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel()
                        .font(.system(size: 9, weight: .semibold).width(.condensed))
                        .foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .frame(height: 136)
        }
        .whoopCard()
    }
}
