import SwiftUI
import Charts

struct SleepView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onOpenDevice: () -> Void
    let onOpenAlarms: () -> Void

    private var day: DailySummary { store.currentSummary }
    private var sleep: SleepSession? { day.sleepSession }

    private var tonightNeedMinutes: Int {
        WhoopMetricsEngine.sleepNeedMinutes(
            baseMinutes: store.profile.baseSleepNeedMinutes,
            priorDayStrain: day.dayStrain
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            LinearGradient(
                colors: [WhoopTheme.sleepBlue.opacity(0.15), WhoopTheme.bgPrimary.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 260)
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 15) {
                    headerBar

                    if let sleep = sleep {
                        WhoopRingGauge(
                            title: "SLEEP PERFORMANCE",
                            valueText: "\(sleep.sleepPerformancePercent)",
                            unitText: "%",
                            progress: Double(sleep.sleepPerformancePercent) / 100.0,
                            color: WhoopTheme.sleepBlue,
                            size: 188,
                            lineWidth: 12.5,
                            showSubtitle: true,
                            subtitle: "\(formatHours(sleep.totalSleepMinutes)) / \(formatHours(sleep.sleepNeedMinutes))"
                        )
                        .padding(.top, 4)

                        hoursVsNeedCard(sleep)

                        sleepMetricsGrid(sleep)

                        hypnogramCard(sleep)

                        stagesBreakdownCard(sleep)

                        nightHRCard
                    } else {
                        WhoopRingGauge(
                            title: "SLEEP PERFORMANCE",
                            valueText: "—",
                            unitText: nil,
                            progress: 0.0,
                            color: WhoopTheme.sleepBlue,
                            size: 184,
                            lineWidth: 12,
                            showSubtitle: true,
                            subtitle: "SYNC PENDING"
                        )
                        .padding(.top, 4)

                        sleepPlannerCard

                        overnightReadinessCard
                    }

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
                Text("SLEEP")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 13)
                Spacer()
                BandStatusPill(ble: ble, store: store, action: onOpenDevice)
            }
            WhoopDateSelectorPill(store: store)
        }
    }

    // MARK: - WHOOP Hours vs. Needed Comparison Card

    private func hoursVsNeedCard(_ s: SleepSession) -> some View {
        let maxMins = Double(max(s.totalSleepMinutes, max(s.sleepNeedMinutes, 1))) * 1.08
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("HOURS VS. NEEDED")
                    .whoopHeader()
                Spacer()
                Text("\(s.sleepPerformancePercent)% ACHIEVED")
                    .whoopHeader(color: WhoopTheme.sleepBlue, size: 9.5)
            }

            comparisonBarRow(
                label: "HOURS OF SLEEP",
                valueText: formatHours(s.totalSleepMinutes),
                fraction: Double(s.totalSleepMinutes) / maxMins,
                color: WhoopTheme.sleepBlue
            )

            comparisonBarRow(
                label: "SLEEP NEEDED",
                valueText: formatHours(s.sleepNeedMinutes),
                fraction: Double(s.sleepNeedMinutes) / maxMins,
                color: Color.white.opacity(0.28)
            )
        }
        .whoopCard()
    }

    private func comparisonBarRow(label: String, valueText: String, fraction: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.3)
                    .foregroundColor(WhoopTheme.textSecondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 16, weight: .heavy).width(.condensed))
                    .monospacedDigit()
                    .foregroundColor(WhoopTheme.textPrimary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(WhoopTheme.bgElevated).frame(height: 8)
                    Capsule()
                        .fill(color)
                        .frame(width: max(8, geo.size.width * CGFloat(min(1.0, fraction))), height: 8)
                }
            }
            .frame(height: 8)
        }
    }

    // MARK: - WHOOP Sleep Planner (Shown when tonight's sleep hasn't been recorded yet)

    private var sleepPlannerCard: some View {
        let baseMins = store.profile.baseSleepNeedMinutes
        let strainBonus = max(0, tonightNeedMinutes - baseMins)
        let wakeMinutes = 7 * 60 + 30 // 07:30 reference wake

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(WhoopTheme.sleepBlue)
                    Text("SLEEP PLANNER")
                        .whoopHeader()
                }
                Spacer()
                Text("WAKE 07:30")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TONIGHT'S SLEEP NEED")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(1.3)
                        .foregroundColor(WhoopTheme.textMuted)
                    Text(formatHours(tonightNeedMinutes))
                        .whoopMetric(size: 34, weight: .heavy, color: WhoopTheme.textPrimary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Baseline \(formatHours(baseMins))")
                        .font(.system(size: 11.5, weight: .semibold).width(.condensed))
                        .foregroundColor(WhoopTheme.textSecondary)
                    Text("+\(strainBonus)m from \(String(format: "%.1f", day.dayStrain)) Strain")
                        .font(.system(size: 11, weight: .bold).width(.condensed))
                        .foregroundColor(WhoopTheme.strainBlue)
                }
            }

            Divider().overlay(WhoopTheme.divider)

            VStack(spacing: 8) {
                plannerTierRow(
                    tier: "100% • PEAK",
                    duration: tonightNeedMinutes,
                    bedtime: bedtimeText(wakeMinutes: wakeMinutes, sleepMinutes: tonightNeedMinutes),
                    color: WhoopTheme.recoveryGreen
                )
                plannerTierRow(
                    tier: "85% • PERFORM",
                    duration: Int((Double(tonightNeedMinutes) * 0.85).rounded()),
                    bedtime: bedtimeText(wakeMinutes: wakeMinutes, sleepMinutes: Int((Double(tonightNeedMinutes) * 0.85).rounded())),
                    color: WhoopTheme.sleepBlue
                )
                plannerTierRow(
                    tier: "70% • GET BY",
                    duration: Int((Double(tonightNeedMinutes) * 0.70).rounded()),
                    bedtime: bedtimeText(wakeMinutes: wakeMinutes, sleepMinutes: Int((Double(tonightNeedMinutes) * 0.70).rounded())),
                    color: WhoopTheme.recoveryYellow
                )
            }

            Divider().overlay(WhoopTheme.divider)

            Button {
                WhoopTheme.hapticLight()
                onOpenAlarms()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "alarm.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(WhoopTheme.sleepBlue)
                    Text("WAKE ALARM • BAND + iOS")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1.1)
                        .foregroundColor(WhoopTheme.textPrimary)
                    Spacer()
                    Text(store.nextEnabledAlarm?.timeString ?? "CONFIGURE")
                        .font(.system(size: 11.5, weight: .heavy).width(.condensed))
                        .foregroundColor(WhoopTheme.sleepBlue)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(WhoopTheme.bgElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .whoopCard(accent: WhoopTheme.sleepBlue)
    }

    private func plannerTierRow(tier: String, duration: Int, bedtime: String, color: Color) -> some View {
        HStack {
            Circle()
                .fill(color)
                .frame(width: 6.5, height: 6.5)
            Text(tier)
                .font(.system(size: 10.5, weight: .bold))
                .tracking(1.1)
                .foregroundColor(WhoopTheme.textPrimary)
            Spacer()
            Text(formatHours(duration))
                .font(.system(size: 12.5, weight: .bold).width(.condensed))
                .monospacedDigit()
                .foregroundColor(WhoopTheme.textSecondary)
                .frame(width: 56, alignment: .trailing)
            Text("BED \(bedtime)")
                .font(.system(size: 12, weight: .heavy).width(.condensed))
                .monospacedDigit()
                .foregroundColor(color)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(color.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var overnightReadinessCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("OVERNIGHT SENSOR READINESS")
                .whoopHeader()
            Text("Wear your VITRO band tonight with Continuous HR & Auto HRV enabled. Pull down in the morning to decode Deep (SWS), REM, Light, and Awake stages automatically.")
                .font(.system(size: 12))
                .foregroundColor(WhoopTheme.textSecondary)

            HStack(spacing: 10) {
                statTile("LATEST RHR", day.restingHR > 0 ? "\(day.restingHR) bpm" : "—", WhoopTheme.sleepBlue)
                statTile("LATEST SpO₂", day.avgSpO2 > 0 ? String(format: "%.1f%%", day.avgSpO2) : "—", WhoopTheme.recoveryGreen, preserveTitleCase: true)
            }
        }
        .whoopCard()
    }

    private func bedtimeText(wakeMinutes: Int, sleepMinutes: Int) -> String {
        var bed = (wakeMinutes - sleepMinutes) % (24 * 60)
        if bed < 0 { bed += 24 * 60 }
        return String(format: "%02d:%02d", bed / 60, bed % 60)
    }

    // MARK: - Sleep Telemetry Grid & Charts

    private func sleepMetricsGrid(_ s: SleepSession) -> some View {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            statTile("HOURS SLEPT", formatHours(s.totalSleepMinutes), WhoopTheme.sleepBlue)
            statTile("SLEEP EFFICIENCY", "\(s.efficiencyPercent)%", WhoopTheme.recoveryGreen)
            statTile("RESTORATIVE", formatHours(s.restorativeMinutes), WhoopTheme.stageREM)
            statTile("SLEEP WINDOW", "\(df.string(from: s.bedtime)) – \(df.string(from: s.wakeTime))", WhoopTheme.textPrimary)
        }
    }

    private func statTile(_ title: String, _ value: String, _ color: Color, preserveTitleCase: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .whoopHeader(size: 9, preserveCase: preserveTitleCase)
            Text(value)
                .whoopMetric(size: 20, weight: .heavy, color: color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(WhoopTheme.bgElevated.opacity(0.8))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func hypnogramCard(_ s: SleepSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("SLEEP STAGES TIMELINE")
                .whoopHeader()

            if !s.segments.isEmpty {
                Chart(s.segments) { seg in
                    BarMark(
                        xStart: .value("Start", seg.startDate),
                        xEnd: .value("End", seg.endDate),
                        y: .value("Stage", seg.stage.displayName)
                    )
                    .foregroundStyle(stageColor(seg.stage))
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .chartYScale(domain: [
                    SleepStageType.awake.displayName,
                    SleepStageType.rem.displayName,
                    SleepStageType.light.displayName,
                    SleepStageType.deep.displayName
                ])
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel(format: .dateTime.hour().minute())
                            .font(.system(size: 9, weight: .semibold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .font(.system(size: 10, weight: .semibold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textSecondary)
                    }
                }
                .frame(height: 165)
            } else {
                Text("Timeline curve unavailable for this firmware record.")
                    .font(.system(size: 12))
                    .foregroundColor(WhoopTheme.textSecondary)
            }
        }
        .whoopCard()
    }

    private func stagesBreakdownCard(_ s: SleepSession) -> some View {
        let total = max(1.0, Double(s.totalInBedMinutes))
        let rows: [(SleepStageType, Int)] = [
            (.awake, s.awakeMinutes),
            (.light, s.lightMinutes),
            (.rem, s.remMinutes),
            (.deep, s.deepMinutes)
        ]

        return VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("STAGE BREAKDOWN")
                    .whoopHeader()
                Spacer()
                Text("RESTORATIVE \(Int((Double(s.restorativeMinutes) / total * 100).rounded()))%")
                    .whoopHeader(color: WhoopTheme.stageREM, size: 9.5)
            }

            GeometryReader { geo in
                HStack(spacing: 2.5) {
                    ForEach(rows, id: \.0) { stage, mins in
                        let w = max(3, geo.size.width * CGFloat(Double(mins) / total) - 2.5)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(stageColor(stage))
                            .frame(width: w, height: 12)
                    }
                }
            }
            .frame(height: 12)

            ForEach(rows, id: \.0) { stage, mins in
                HStack {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(stageColor(stage))
                        .frame(width: 4, height: 14)
                    Text(stage.displayName.uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.1)
                        .foregroundColor(WhoopTheme.textPrimary)
                    Spacer()
                    Text("\(Int((Double(mins) / total * 100).rounded()))%")
                        .font(.system(size: 13, weight: .bold).width(.condensed))
                        .monospacedDigit()
                        .foregroundColor(WhoopTheme.textSecondary)
                        .frame(width: 42, alignment: .trailing)
                    Text(formatHours(mins))
                        .font(.system(size: 15, weight: .heavy).width(.condensed))
                        .monospacedDigit()
                        .foregroundColor(WhoopTheme.textPrimary)
                        .frame(width: 64, alignment: .trailing)
                }
            }
        }
        .whoopCard()
    }

    private var nightHRCard: some View {
        let nightPoints = day.originRecords.prefix(36).filter { $0.avgHeartRate > 0 }
        return VStack(alignment: .leading, spacing: 12) {
            Text("OVERNIGHT HEART RATE")
                .whoopHeader()
            if nightPoints.count >= 2 {
                Chart(Array(nightPoints)) { pt in
                    AreaMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("HR", pt.avgHeartRate)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [WhoopTheme.sleepBlue.opacity(0.26), WhoopTheme.sleepBlue.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("HR", pt.avgHeartRate)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(WhoopTheme.sleepBlue)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisValueLabel(format: .dateTime.hour().minute())
                            .font(.system(size: 9, weight: .semibold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel()
                            .font(.system(size: 9, weight: .semibold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .padding(.trailing, 8)
                .frame(height: 136)
            }
        }
        .whoopCard()
    }

    private func stageColor(_ stage: SleepStageType) -> Color {
        switch stage {
        case .awake: return WhoopTheme.stageAwake
        case .light: return WhoopTheme.stageLight
        case .deep: return WhoopTheme.stageDeep
        case .rem: return WhoopTheme.stageREM
        }
    }

    private func formatHours(_ mins: Int) -> String {
        let h = mins / 60
        let m = mins % 60
        return "\(h)h \(String(format: "%02d", m))m"
    }
}
