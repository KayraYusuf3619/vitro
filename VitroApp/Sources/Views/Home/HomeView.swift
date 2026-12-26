import SwiftUI
import Charts

struct HomeView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onSelectTab: (VitroTab) -> Void
    let onOpenDevice: () -> Void
    let onOpenProfile: () -> Void
    let onOpenECG: () -> Void
    let onOpenAlarms: () -> Void
    let onOpenBodyComposition: () -> Void

    @State private var showLiveWorkout = false

    private var day: DailySummary { store.currentSummary }
    private var history: [DailySummary] { store.sortedSummaries }
    private var monitorMetrics: [HealthMonitorMetric] {
        WhoopMetricsEngine.buildHealthMonitor(for: day, history: history)
    }
    private var inRangeCount: Int {
        monitorMetrics.filter { $0.status == .withinRange }.count
    }
    private var baseHRV: Double? {
        WhoopMetricsEngine.rollingAverageHRV(history, excluding: day.dateKey)
    }
    private var baseRHR: Double? {
        WhoopMetricsEngine.rollingAverageRHR(history, excluding: day.dateKey)
    }
    private var stressData: (score: Double, level: String, updatedText: String, points: [StressTimelinePoint]) {
        WhoopMetricsEngine.computeStressMonitor(for: day, liveBPM: ble.liveHeartRate)
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            // Focused subtle top atmospheric aura
            LinearGradient(
                colors: [
                    WhoopTheme.color(for: day.recoveryZone).opacity(0.13),
                    WhoopTheme.bgPrimary.opacity(0.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 250)
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    headerBar

                    subTabPills

                    if store.isDemoMode {
                        demoBanner
                    }

                    heroTriadCard

                    keyStatisticsCard

                    stressMonitorCard

                    healthMonitorCard

                    ecgScreenerCard

                    bodyCompositionCard

                    myDaySection

                    journalCard

                    Spacer(minLength: 92)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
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
        .fullScreenCover(isPresented: $showLiveWorkout) {
            LiveWorkoutView(store: store, ble: ble)
        }
    }

    // MARK: - Top Navigation & Sub-Tabs

    private var headerBar: some View {
        ZStack {
            HStack {
                Button {
                    WhoopTheme.hapticLight()
                    onOpenProfile()
                } label: {
                    ZStack {
                        Circle()
                            .fill(WhoopTheme.bgCard)
                            .frame(width: 34, height: 34)
                            .overlay(
                                Circle()
                                    .stroke(WhoopTheme.color(for: day.recoveryZone).opacity(0.55), lineWidth: 1.2)
                            )
                        Text(String(store.profile.name.prefix(1)).uppercased())
                            .font(.system(size: 13, weight: .heavy).width(.condensed))
                            .foregroundColor(WhoopTheme.textPrimary)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                BandStatusPill(ble: ble, store: store, action: onOpenDevice)
            }

            WhoopDateSelectorPill(store: store)
        }
        .padding(.vertical, 2)
    }

    private var subTabPills: some View {
        HStack(spacing: 6) {
            subTabChip(title: "OVERVIEW", active: true) {}
            subTabChip(title: "SLEEP", active: false) { onSelectTab(.sleep) }
            subTabChip(title: "RECOVERY", active: false) { onSelectTab(.recovery) }
            subTabChip(title: "STRAIN", active: false) { onSelectTab(.strain) }
        }
        .padding(3)
        .background(WhoopTheme.bgCard.opacity(0.85))
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
        )
        .clipShape(Capsule())
    }

    private func subTabChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            WhoopTheme.hapticLight()
            action()
        } label: {
            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(1.3)
                .foregroundColor(active ? WhoopTheme.bgPrimary : WhoopTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6.5)
                .background(active ? WhoopTheme.textPrimary : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var demoBanner: some View {
        Button(action: onOpenDevice) {
            HStack(spacing: 8) {
                Circle()
                    .fill(WhoopTheme.recoveryGreen)
                    .frame(width: 6, height: 6)
                Text("PREVIEW MODE • TAP TO PAIR YOUR VITRO BAND")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 9.5)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(WhoopTheme.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(WhoopTheme.bgElevated)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(WhoopTheme.recoveryGreen.opacity(0.32), lineWidth: 0.9)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Hero Triad Pedestal

    private var heroTriadCard: some View {
        VStack(spacing: 10) {
            WhoopTriadGaugesView(
                sleepPercent: day.sleepPerformance,
                recoveryScore: day.recoveryScore,
                recoveryZone: day.recoveryZone,
                dayStrain: day.dayStrain,
                optimalStrainLow: day.optimalStrainLow,
                optimalStrainHigh: day.optimalStrainHigh,
                onSelectTab: onSelectTab
            )

            Rectangle()
                .fill(WhoopTheme.divider)
                .frame(height: 0.75)

            HStack(spacing: 0) {
                heroMicroStat(
                    label: "OPTIMAL TARGET",
                    value: String(format: "%.1f–%.1f", day.optimalStrainLow, day.optimalStrainHigh),
                    color: WhoopTheme.strainBlue
                )
                Rectangle().fill(WhoopTheme.divider).frame(width: 0.75, height: 24)
                heroMicroStat(
                    label: "READINESS",
                    value: day.recoveryZone.shortLabel.uppercased(),
                    color: WhoopTheme.color(for: day.recoveryZone)
                )
                Rectangle().fill(WhoopTheme.divider).frame(width: 0.75, height: 24)
                heroMicroStat(
                    label: "SLEEP NEED",
                    value: formatMinutes(WhoopMetricsEngine.sleepNeedMinutes(baseMinutes: store.profile.baseSleepNeedMinutes, priorDayStrain: day.dayStrain)),
                    color: WhoopTheme.sleepBlue
                )
            }
        }
        .whoopCard(cornerRadius: 18, padding: 14, accent: WhoopTheme.color(for: day.recoveryZone))
    }

    private func heroMicroStat(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(1.2)
                .foregroundColor(WhoopTheme.textMuted)
            Text(value)
                .font(.system(size: 13.5, weight: .semibold).width(.condensed))
                .monospacedDigit()
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - WHOOP Key Statistics Table

    private var keyStatisticsCard: some View {
        let recent7 = Array(history.suffix(7))
        let hrvBars = recent7.map { Double($0.hrvMs) }
        let rhrBars = recent7.map { Double($0.restingHR) }

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("KEY STATISTICS")
                    .whoopHeader()
                Spacer()
                Text(baseHRV != nil ? "VS. 14D AVG" : "PERSONAL BASELINE")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }
            .padding(.bottom, 10)

            keyStatRow(
                icon: "waveform.path.ecg",
                iconColor: WhoopTheme.recoveryGreen,
                title: "Heart Rate Variability",
                valueText: day.hrvMs > 0 ? "\(day.hrvMs)" : "—",
                unitText: day.hrvMs > 0 ? "ms" : "",
                delta: deltaBadge(current: Double(day.hrvMs), baseline: baseHRV, higherIsBetter: true),
                sparkValues: hrvBars,
                barColor: WhoopTheme.recoveryGreen
            )

            Divider().overlay(WhoopTheme.divider)

            keyStatRow(
                icon: "heart.fill",
                iconColor: WhoopTheme.recoveryRed,
                title: "Resting Heart Rate",
                valueText: day.restingHR > 0 ? "\(day.restingHR)" : "—",
                unitText: day.restingHR > 0 ? "bpm" : "",
                delta: deltaBadge(current: Double(day.restingHR), baseline: baseRHR, higherIsBetter: false),
                sparkValues: rhrBars,
                barColor: WhoopTheme.strainBlue
            )

            Divider().overlay(WhoopTheme.divider)

            // Blood Oxygen + Unified Live Sensor Pill
            HStack(spacing: 10) {
                Image(systemName: "drop.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(WhoopTheme.strainBlue)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Blood Oxygen (SpO₂)")
                        .whoopRowTitle()
                    Text(ble.isMeasuringSpO2 ? "Measuring wrist SpO₂..." : "Optimal 95–100%")
                        .font(.system(size: 10.5))
                        .foregroundColor(ble.isMeasuringSpO2 ? WhoopTheme.strainBlue : WhoopTheme.textMuted)
                }

                Spacer()

                WhoopLiveBadge(
                    isActive: ble.isMeasuringSpO2,
                    activeColor: WhoopTheme.strainBlue
                ) {
                    if ble.connectionState != .connected {
                        onOpenDevice()
                    } else if ble.isMeasuringSpO2 {
                        ble.stopLiveSpO2()
                    } else {
                        ble.startLiveSpO2()
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(ble.liveSpO2.map { "\($0)" } ?? (day.avgSpO2 > 0 ? String(format: "%.1f", day.avgSpO2) : "—"))
                        .whoopMetric(size: 21, weight: .semibold)
                    if ble.liveSpO2 != nil || day.avgSpO2 > 0 {
                        Text("%")
                            .font(.system(size: 11, weight: .medium).width(.condensed))
                            .foregroundColor(WhoopTheme.textSecondary)
                    }
                }
                .frame(minWidth: 54, alignment: .trailing)
            }
            .padding(.vertical, 10)

            Divider().overlay(WhoopTheme.divider)

            // Daily Calories & Steps Goal Progress
            HStack(spacing: 10) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(WhoopTheme.recoveryYellow)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Calories & Steps")
                        .whoopRowTitle()
                    HStack(spacing: 6) {
                        Text("\(WhoopTheme.formatInt(day.steps)) / \(WhoopTheme.formatInt(store.profile.stepGoal)) steps")
                            .font(.system(size: 10.5).width(.condensed))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textMuted)
                        Text("•")
                            .foregroundColor(WhoopTheme.textMuted)
                        Text(String(format: "%.2f km", Double(day.distanceMeters) / 1000.0))
                            .font(.system(size: 10.5).width(.condensed))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textMuted)
                    }
                }

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(WhoopTheme.formatInt(day.calories))
                        .whoopMetric(size: 21, weight: .semibold)
                    Text("kcal")
                        .font(.system(size: 11, weight: .medium).width(.condensed))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
            }
            .padding(.top, 10)
        }
        .whoopCard()
    }

    private func keyStatRow(
        icon: String,
        iconColor: Color,
        title: String,
        valueText: String,
        unitText: String,
        delta: (symbol: String, text: String, color: Color),
        sparkValues: [Double],
        barColor: Color
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(iconColor)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .whoopRowTitle()
                HStack(spacing: 3) {
                    Text(delta.symbol)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(delta.color)
                    Text(delta.text)
                        .font(.system(size: 10.5, weight: .medium).width(.condensed))
                        .monospacedDigit()
                        .foregroundColor(WhoopTheme.textMuted)
                }
            }

            Spacer()

            // 7-day micro sparkbars
            let nonZero = sparkValues.filter { $0 > 0 }
            if nonZero.count >= 2 {
                let maxV = max(1.0, nonZero.max() ?? 1.0)
                let minV = max(0.0, (nonZero.min() ?? 0.0) * 0.75)
                HStack(alignment: .bottom, spacing: 2.5) {
                    ForEach(Array(sparkValues.enumerated()), id: \.offset) { i, val in
                        let norm = val > 0 ? max(0.18, (val - minV) / max(1.0, maxV - minV)) : 0.12
                        Capsule()
                            .fill(i == sparkValues.count - 1 ? barColor : WhoopTheme.textMuted.opacity(0.35))
                            .frame(width: 3.2, height: CGFloat(6 + norm * 16))
                    }
                }
                .frame(height: 22)
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(valueText)
                    .whoopMetric(size: 22, weight: .semibold)
                if !unitText.isEmpty {
                    Text(unitText)
                        .font(.system(size: 11, weight: .medium).width(.condensed))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
            }
            .frame(minWidth: 56, alignment: .trailing)
        }
        .padding(.vertical, 10)
    }

    private func deltaBadge(current: Double, baseline: Double?, higherIsBetter: Bool) -> (symbol: String, text: String, color: Color) {
        guard current > 0 else { return ("●", "Awaiting sync", WhoopTheme.textMuted) }
        guard let base = baseline, base > 0 else {
            return ("●", "Day 1 baseline", WhoopTheme.recoveryGreen)
        }
        let diff = Int((current - base).rounded())
        if diff == 0 {
            return ("●", String(format: "At %.0f avg", base), WhoopTheme.recoveryGreen)
        }
        let improved = higherIsBetter ? (diff > 0) : (diff < 0)
        let arrow = diff > 0 ? "▲" : "▼"
        return (
            arrow,
            String(format: "%+d vs %.0f", diff, base),
            improved ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow
        )
    }

    // MARK: - WHOOP Stress Monitor (0.0 – 3.0) + Live HR Streamer

    private var stressMonitorCard: some View {
        let info = stressData
        let stressColor: Color = info.score < 1.0 ? WhoopTheme.stressCyan : (info.score < 2.0 ? WhoopTheme.recoveryYellow : WhoopTheme.recoveryRed)
        let currentBPMText = ble.liveHeartRate.map(String.init) ?? (day.originRecords.last(where: { $0.avgHeartRate > 0 }).map { "\($0.avgHeartRate)" } ?? (day.restingHR > 0 ? "\(day.restingHR)" : "—"))

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Text("STRESS MONITOR")
                        .whoopHeader()
                    if ble.bandNotWornAlert {
                        Text("• OFF WRIST")
                            .whoopHeader(color: WhoopTheme.recoveryYellow, size: 9)
                    }
                }
                Spacer()
                Text(info.updatedText)
                    .font(.system(size: 9.5, weight: .bold).width(.condensed))
                    .tracking(1.1)
                    .foregroundColor(ble.isMeasuringHR ? WhoopTheme.recoveryGreen : WhoopTheme.textMuted)
            }

            HStack(alignment: .center, spacing: 10) {
                // Signature WHOOP boxed Stress Score [ 0.6 ] LOW
                HStack(spacing: 8) {
                    Text(info.points.isEmpty && ble.liveHeartRate == nil ? "—" : String(format: "%.1f", info.score))
                        .font(.system(size: 22, weight: .semibold).width(.condensed))
                        .monospacedDigit()
                        .foregroundColor(WhoopTheme.bgPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(stressColor)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(info.level)
                            .font(.system(size: 12.5, weight: .bold).width(.condensed))
                            .tracking(0.8)
                            .foregroundColor(stressColor)
                        Text("0.0 – 3.0 SCALE")
                            .font(.system(size: 8.5, weight: .bold))
                            .tracking(1.0)
                            .foregroundColor(WhoopTheme.textMuted)
                    }
                }

                Spacer()

                // Inline Live Heart Rate Stream Button using unified WhoopLiveBadge
                WhoopLiveBadge(
                    isActive: ble.isMeasuringHR,
                    activeColor: WhoopTheme.recoveryRed,
                    readoutText: currentBPMText,
                    readoutUnit: "BPM"
                ) {
                    if ble.connectionState != .connected {
                        onOpenDevice()
                    } else if ble.isMeasuringHR {
                        ble.stopLiveHR()
                    } else {
                        ble.startLiveHR()
                    }
                }
            }

            // Live HR streaming waveform or 24-Hour Stress Timeline Chart
            if ble.isMeasuringHR && ble.liveHRHistory.count >= 2 {
                Chart(ble.liveHRHistory) { sample in
                    AreaMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("BPM", sample.bpm)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [WhoopTheme.recoveryRed.opacity(0.30), WhoopTheme.recoveryRed.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("Time", sample.timestamp),
                        y: .value("BPM", sample.bpm)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(WhoopTheme.recoveryRed)
                    .lineStyle(StrokeStyle(lineWidth: 2.0))
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel()
                            .font(.system(size: 9, weight: .semibold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .frame(height: 112)
            } else if info.points.count >= 2 {
                Chart(info.points) { pt in
                    AreaMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("Stress", pt.score)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [stressColor.opacity(0.26), stressColor.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("Stress", pt.score)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(stressColor)
                    .lineStyle(StrokeStyle(lineWidth: 2.0))
                }
                .chartYScale(domain: 0.0...3.0)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0.0, 1.0, 2.0, 3.0]) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel()
                            .font(.system(size: 9, weight: .bold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisValueLabel(format: .dateTime.hour().minute())
                            .font(.system(size: 9, weight: .semibold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .padding(.trailing, 10)
                .frame(height: 116)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(WhoopTheme.stressCyan)
                    Text("Pull down to sync 5-min VITRO intervals or tap LIVE for real-time HR stream.")
                        .font(.system(size: 11))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                .padding(.vertical, 8)
            }
        }
        .whoopCard()
    }

    // MARK: - WHOOP Health Monitor (Sleek Personal Baseline Range Bars)

    private var healthMonitorCard: some View {
        let allGood = inRangeCount == monitorMetrics.count
        let badgeColor = allGood ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("HEALTH MONITOR")
                    .whoopHeader()
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: allGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(badgeColor)
                    Text("\(inRangeCount)/\(monitorMetrics.count) IN RANGE")
                        .whoopHeader(color: badgeColor, size: 9.5)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(badgeColor.opacity(0.11))
                .clipShape(Capsule())
            }
            .padding(.bottom, 10)

            ForEach(Array(monitorMetrics.enumerated()), id: \.element.id) { idx, m in
                if idx > 0 {
                    Divider().overlay(WhoopTheme.divider)
                }
                HStack(spacing: 10) {
                    Image(systemName: m.sfSymbol)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(statusColor(m.status))
                        .frame(width: 18)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.title)
                            .whoopRowTitle(size: 13)
                        Text(m.baselineText)
                            .font(.system(size: 10.5).width(.condensed))
                            .foregroundColor(WhoopTheme.textMuted)
                    }

                    Spacer()

                    // Personal baseline range track + live marker dot
                    GeometryReader { geo in
                        let w = geo.size.width
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(WhoopTheme.bgElevated)
                                .frame(height: 5)
                            // Highlighted normal baseline window (25% – 75%)
                            Capsule()
                                .fill(Color.white.opacity(0.13))
                                .frame(width: w * 0.50, height: 5)
                                .offset(x: w * 0.25)
                            // Current reading dot
                            Circle()
                                .fill(statusColor(m.status))
                                .frame(width: 8.5, height: 8.5)
                                .shadow(color: statusColor(m.status).opacity(0.5), radius: 3)
                                .offset(x: max(0, min(w - 8.5, w * CGFloat(m.markerPosition) - 4.25)))
                        }
                    }
                    .frame(width: 68, height: 10)

                    Text(m.valueText)
                        .font(.system(size: 16, weight: .semibold).width(.condensed))
                        .monospacedDigit()
                        .foregroundColor(WhoopTheme.textPrimary)
                        .frame(minWidth: 64, alignment: .trailing)
                }
                .padding(.vertical, 9.5)
            }
        }
        .whoopCard()
    }

    // MARK: - Heart Screener (ECG) Card

    private var ecgScreenerCard: some View {
        let latest = store.ecgRecordings.first
        return Button {
            WhoopTheme.hapticLight()
            onOpenECG()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(WhoopTheme.recoveryGreen)
                        Text("HEART SCREENER • ECG")
                            .whoopHeader()
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("RECORD ECG")
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(1.1)
                            .foregroundColor(WhoopTheme.recoveryGreen)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(WhoopTheme.recoveryGreen)
                    }
                }

                HStack(spacing: 12) {
                    ECGOscilloscopeCanvas(
                        samples: latest.map { Array($0.waveformMillivolts.prefix(240)) } ?? [],
                        lineColor: WhoopTheme.recoveryGreen,
                        isLive: false,
                        compact: true
                    )
                    .frame(width: 112, height: 46)
                    .background(Color(hex: 0x070A0F))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        if let rec = latest {
                            Text(rec.classification.shortBadge)
                                .font(.system(size: 12, weight: .heavy))
                                .tracking(0.9)
                                .foregroundColor(WhoopTheme.recoveryGreen)
                            Text("\(rec.averageBPM) BPM • QTc \(rec.qtcMs.map { "\($0) ms" } ?? "—")")
                                .font(.system(size: 11.5, weight: .semibold).width(.condensed))
                                .foregroundColor(WhoopTheme.textPrimary)
                            Text("Last recorded \(rec.timestamp.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 10))
                                .foregroundColor(WhoopTheme.textMuted)
                        } else {
                            Text("30-SECOND LEAD-I ECG")
                                .font(.system(size: 11.5, weight: .heavy))
                                .tracking(0.9)
                                .foregroundColor(WhoopTheme.textPrimary)
                            Text("Check heart rhythm, HRV & QTc directly from your VITRO band.")
                                .font(.system(size: 10.5))
                                .foregroundColor(WhoopTheme.textMuted)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .whoopCard(accent: WhoopTheme.recoveryGreen)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Body Composition Card

    private var bodyCompositionCard: some View {
        let latest = store.bodyCompositions.first
        return Button {
            WhoopTheme.hapticLight()
            onOpenBodyComposition()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "figure.arms.open")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(WhoopTheme.stressCyan)
                        Text("BODY COMPOSITION")
                            .whoopHeader()
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("SCAN BIA")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.1)
                            .foregroundColor(WhoopTheme.stressCyan)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(WhoopTheme.stressCyan)
                    }
                }

                if let rec = latest {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Body Fat")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(WhoopTheme.textSecondary)
                            Text(String(format: "%.1f%%", rec.bodyFatPercent))
                                .whoopMetric(size: 20, weight: .semibold, color: WhoopTheme.recoveryYellow)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Rectangle().fill(WhoopTheme.divider).frame(width: 0.75, height: 30)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Muscle Mass")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(WhoopTheme.textSecondary)
                            Text(String(format: "%.1f kg", rec.muscleMassKg))
                                .whoopMetric(size: 20, weight: .semibold, color: WhoopTheme.recoveryGreen)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 12)

                        Rectangle().fill(WhoopTheme.divider).frame(width: 0.75, height: 30)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Body Water")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(WhoopTheme.textSecondary)
                            Text(String(format: "%.1f%%", rec.bodyWaterPercent))
                                .whoopMetric(size: 20, weight: .semibold, color: WhoopTheme.stressCyan)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 12)
                    }
                } else {
                    Text("Measure 14 body composition metrics directly from your VITRO band's BIA electrode.")
                        .font(.system(size: 11.5))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
            }
            .whoopCard(accent: WhoopTheme.stressCyan)
        }
        .buttonStyle(.plain)
    }

    // MARK: - MY DAY Chronological Timeline

    private var myDaySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("MY DAY")
                    .whoopHeader()
                Spacer()
                Button {
                    WhoopTheme.hapticLight()
                    showLiveWorkout = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5, weight: .black))
                        Text("START ACTIVITY")
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(1.2)
                    }
                    .foregroundColor(WhoopTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(WhoopTheme.bgElevated)
                    .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if let sleep = day.sleepSession {
                Button {
                    WhoopTheme.hapticLight()
                    onSelectTab(.sleep)
                } label: {
                    myDayRow(
                        badgeText: "\(sleep.sleepPerformancePercent)%",
                        badgeIcon: "moon.fill",
                        badgeColor: WhoopTheme.sleepBlue,
                        title: "Sleep",
                        subtitle: "\(formatMinutes(sleep.totalSleepMinutes)) asleep • \(sleep.efficiencyPercent)% efficiency"
                    )
                }
                .buttonStyle(.plain)
            }

            Button {
                WhoopTheme.hapticLight()
                onSelectTab(.strain)
            } label: {
                myDayRow(
                    badgeText: String(format: "%.1f", day.dayStrain),
                    badgeIcon: "flame.fill",
                    badgeColor: WhoopTheme.strainBlue,
                    title: "Day Strain",
                    subtitle: "\(WhoopTheme.formatInt(day.steps)) steps • \(WhoopTheme.formatInt(day.calories)) kcal • Target \(String(format: "%.1f–%.1f", day.optimalStrainLow, day.optimalStrainHigh))"
                )
            }
            .buttonStyle(.plain)

            Button {
                WhoopTheme.hapticLight()
                onOpenAlarms()
            } label: {
                let next = store.nextEnabledAlarm
                myDayRow(
                    badgeText: next?.timeString ?? "SET",
                    badgeIcon: "alarm.fill",
                    badgeColor: WhoopTheme.sleepBlue,
                    title: "Wake Alarms",
                    subtitle: next.map { "\($0.label) • \($0.repeatSummary) • Band + iOS" } ?? "Set haptic wrist + iOS AlarmKit wake alarm"
                )
            }
            .buttonStyle(.plain)

            ForEach(day.workouts) { w in
                Button {
                    WhoopTheme.hapticLight()
                    onSelectTab(.strain)
                } label: {
                    myDayRow(
                        badgeText: String(format: "%.1f", w.strain),
                        badgeIcon: w.activityType.sfSymbol,
                        badgeColor: WhoopTheme.strainBlue,
                        title: w.title,
                        subtitle: "\(w.durationMinutes) min • Avg \(w.avgHR) bpm • \(WhoopTheme.formatInt(w.calories)) kcal"
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func myDayRow(badgeText: String, badgeIcon: String, badgeColor: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            WhoopScoreBadge(text: badgeText, color: badgeColor, icon: badgeIcon)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .whoopRowTitle()
                Text(subtitle)
                    .font(.system(size: 11).width(.condensed))
                    .foregroundColor(WhoopTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(WhoopTheme.textMuted)
        }
        .whoopCard(cornerRadius: 14, padding: 12)
    }

    // MARK: - WHOOP Daily Journal

    private var journalCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("DAILY JOURNAL")
                    .whoopHeader()
                Spacer()
                Text("\(day.journal.tags.count) LOGGED • ON-DEVICE")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(JournalTag.allCases) { tag in
                    let active = day.journal.tags.contains(tag)
                    Button {
                        WhoopTheme.hapticLight()
                        store.toggleJournalTag(tag, for: day.dateKey)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: tag.sfSymbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(active ? WhoopTheme.recoveryGreen : WhoopTheme.textMuted)
                                .frame(width: 16)
                            Text(tag.rawValue)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(active ? WhoopTheme.textPrimary : WhoopTheme.textSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(active ? WhoopTheme.recoveryGreen : WhoopTheme.textMuted.opacity(0.45))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(active ? WhoopTheme.recoveryGreen.opacity(0.09) : WhoopTheme.bgElevated.opacity(0.75))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(active ? WhoopTheme.recoveryGreen.opacity(0.38) : Color.white.opacity(0.05), lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .whoopCard()
    }

    private func statusColor(_ status: MetricRangeStatus) -> Color {
        switch status {
        case .withinRange: return WhoopTheme.recoveryGreen
        case .elevated: return WhoopTheme.recoveryYellow
        case .low: return WhoopTheme.recoveryRed
        }
    }

    private func formatMinutes(_ total: Int) -> String {
        let h = total / 60
        let m = total % 60
        return "\(h)h \(String(format: "%02d", m))m"
    }
}
