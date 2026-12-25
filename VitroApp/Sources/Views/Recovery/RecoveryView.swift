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
                colors: [zoneColor.opacity(0.26), WhoopTheme.bgPrimary.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 310)
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    ZStack {
                        HStack {
                            Text("RECOVERY")
                                .whoopHeader(color: WhoopTheme.textPrimary, size: 14)
                            Spacer()
                            BandStatusPill(ble: ble, store: store, action: onOpenDevice)
                        }

                        HStack(spacing: 10) {
                            Button { store.switchDate(byDays: -1) } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(WhoopTheme.textSecondary)
                                    .padding(6)
                            }

                            Text(DateKeyFormatter.displayLabel(for: store.selectedDateKey))
                                .whoopHeader(color: WhoopTheme.textPrimary, size: 12)

                            Button { store.switchDate(byDays: 1) } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(store.selectedDateKey == DateKeyFormatter.key(for: Date()) ? WhoopTheme.textMuted.opacity(0.4) : WhoopTheme.textSecondary)
                                    .padding(6)
                            }
                            .disabled(store.selectedDateKey == DateKeyFormatter.key(for: Date()))
                        }
                    }

                    WhoopRingGauge(
                        title: day.recoveryZone.title,
                        valueText: "\(day.recoveryScore)",
                        unitText: "%",
                        progress: Double(day.recoveryScore) / 100.0,
                        color: zoneColor,
                        size: 186,
                        lineWidth: 13,
                        showSubtitle: true,
                        subtitle: day.recoveryZone.shortLabel.uppercased()
                    )

                    Text(recommendationCopy)
                        .font(.system(size: 13))
                        .foregroundColor(WhoopTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)

                    driversCard

                    recoveryTrendCard

                    hrvTrendCard

                    Spacer(minLength: 96)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }
            .refreshable {
                ble.syncAll()
            }
        }
    }

    private var recommendationCopy: String {
        switch day.recoveryZone {
        case .green:
            return String(format: "Your body is primed to take on strain. Optimal target today: %.1f–%.1f.", day.optimalStrainLow, day.optimalStrainHigh)
        case .yellow:
            return String(format: "You are maintaining baseline fitness. Aim for moderate effort around %.1f–%.1f.", day.optimalStrainLow, day.optimalStrainHigh)
        case .red:
            return String(format: "Recovery signals are suppressed. Favor light movement (%.1f–%.1f) and earlier sleep.", day.optimalStrainLow, day.optimalStrainHigh)
        }
    }

    private var driversCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("RECOVERY DRIVERS")
                .whoopHeader()

            driverRow(
                title: "HRV",
                value: day.hrvMs > 0 ? "\(day.hrvMs) ms" : "—",
                baseline: baseHRV.map { String(format: "Baseline %.0f ms", $0) } ?? "Calibrating",
                progress: {
                    guard day.hrvMs > 0 else { return 0.0 }
                    guard let b = baseHRV else { return 0.65 }
                    return min(1.0, Double(day.hrvMs) / max(1.0, b * 1.35))
                }(),
                color: {
                    guard day.hrvMs > 0 else { return WhoopTheme.textMuted }
                    guard let b = baseHRV else { return WhoopTheme.recoveryGreen }
                    return Double(day.hrvMs) >= b ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow
                }(),
                icon: "waveform.path.ecg"
            )
            driverRow(
                title: "RESTING HEART RATE",
                value: day.restingHR > 0 ? "\(day.restingHR) bpm" : "—",
                baseline: baseRHR.map { String(format: "Baseline %.0f bpm", $0) } ?? "Calibrating",
                progress: {
                    guard day.restingHR > 0 else { return 0.0 }
                    guard let b = baseRHR else { return 0.65 }
                    return min(1.0, max(0.15, (b + 15 - Double(day.restingHR)) / 30.0))
                }(),
                color: {
                    guard day.restingHR > 0 else { return WhoopTheme.textMuted }
                    guard let b = baseRHR else { return WhoopTheme.recoveryGreen }
                    return Double(day.restingHR) <= b ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow
                }(),
                icon: "heart.fill"
            )
            driverRow(
                title: "SLEEP PERFORMANCE",
                value: day.sleepSession != nil ? "\(day.sleepPerformance)%" : "—",
                baseline: day.sleepSession != nil ? "Goal 100%" : "No sleep data",
                progress: day.sleepSession != nil ? Double(day.sleepPerformance) / 100.0 : 0.0,
                color: day.sleepSession != nil ? WhoopTheme.sleepBlue : WhoopTheme.textMuted,
                icon: "moon.fill"
            )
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
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(color)
                Text(title)
                    .whoopHeader(size: 10, preserveCase: preserveCase)
                Spacer()
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(WhoopTheme.textPrimary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(WhoopTheme.bgElevated).frame(height: 6)
                    if progress > 0.001 {
                        Capsule().fill(color).frame(width: geo.size.width * CGFloat(max(0.05, min(1.0, progress))), height: 6)
                    }
                }
            }
            .frame(height: 6)
            Text(baseline)
                .font(.system(size: 10))
                .foregroundColor(WhoopTheme.textMuted)
        }
    }

    private var recoveryTrendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("14-DAY RECOVERY TREND")
                .whoopHeader()
            Chart(history) { item in
                BarMark(
                    x: .value("Day", DateKeyFormatter.date(from: item.dateKey), unit: .day),
                    y: .value("Recovery", item.recoveryScore)
                )
                .foregroundStyle(WhoopTheme.color(for: item.recoveryZone))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .chartYScale(domain: 0...100)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                    AxisValueLabel(format: .dateTime.month().day())
                        .foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .chartYAxis {
                AxisMarks(values: [0, 33, 66, 100]) { _ in
                    AxisGridLine().foregroundStyle(WhoopTheme.borderSubtle.opacity(0.4))
                    AxisValueLabel().foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .frame(height: 150)
        }
        .whoopCard()
    }

    private var hrvTrendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("14-DAY HRV (ms)")
                .whoopHeader()
            Chart(history) { item in
                LineMark(
                    x: .value("Day", DateKeyFormatter.date(from: item.dateKey), unit: .day),
                    y: .value("HRV", item.hrvMs)
                )
                .foregroundStyle(WhoopTheme.recoveryGreen)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
                PointMark(
                    x: .value("Day", DateKeyFormatter.date(from: item.dateKey), unit: .day),
                    y: .value("HRV", item.hrvMs)
                )
                .foregroundStyle(WhoopTheme.recoveryGreen)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                    AxisValueLabel(format: .dateTime.month().day())
                        .foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(WhoopTheme.borderSubtle.opacity(0.4))
                    AxisValueLabel().foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .frame(height: 140)
        }
        .whoopCard()
    }
}
