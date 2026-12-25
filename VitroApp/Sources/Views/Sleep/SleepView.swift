import SwiftUI
import Charts

struct SleepView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onOpenDevice: () -> Void

    private var day: DailySummary { store.currentSummary }
    private var sleep: SleepSession? { day.sleepSession }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            LinearGradient(
                colors: [WhoopTheme.sleepBlue.opacity(0.20), WhoopTheme.bgPrimary.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 280)
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    ZStack {
                        HStack {
                            Text("SLEEP")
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

                    if let sleep = sleep {
                        WhoopRingGauge(
                            title: "SLEEP PERFORMANCE",
                            valueText: "\(sleep.sleepPerformancePercent)",
                            unitText: "%",
                            progress: Double(sleep.sleepPerformancePercent) / 100.0,
                            color: WhoopTheme.sleepBlue,
                            size: 180,
                            lineWidth: 12,
                            showSubtitle: true,
                            subtitle: "\(formatHours(sleep.totalSleepMinutes)) / \(formatHours(sleep.sleepNeedMinutes))"
                        )

                        sleepMetricsGrid(sleep)

                        hypnogramCard(sleep)

                        stagesBreakdownCard(sleep)

                        nightHRCard
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "moon.zzz.fill")
                                .font(.system(size: 40))
                                .foregroundColor(WhoopTheme.sleepBlue)
                            Text("No Sleep Data Yet")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(WhoopTheme.textPrimary)
                            Text("Wear your VITRO band overnight and pull to sync your sleep stages.")
                                .font(.system(size: 13))
                                .foregroundColor(WhoopTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                        .whoopCard()
                    }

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

    private func sleepMetricsGrid(_ s: SleepSession) -> some View {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            statTile("HOURS SLEPT", formatHours(s.totalSleepMinutes), WhoopTheme.sleepBlue)
            statTile("SLEEP EFFICIENCY", "\(s.efficiencyPercent)%", WhoopTheme.recoveryGreen)
            statTile("RESTORATIVE", formatHours(s.restorativeMinutes), WhoopTheme.stageREM)
            statTile("WINDOW", "\(df.string(from: s.bedtime)) – \(df.string(from: s.wakeTime))", WhoopTheme.textPrimary)
        }
    }

    private func statTile(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .whoopHeader(size: 9)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .whoopCard(cornerRadius: 14, padding: 14)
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
                        AxisGridLine().foregroundStyle(WhoopTheme.borderSubtle.opacity(0.4))
                        AxisValueLabel(format: .dateTime.hour().minute())
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in
                        AxisValueLabel().foregroundStyle(WhoopTheme.textSecondary)
                    }
                }
                .frame(height: 170)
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
            (.deep, s.deepMinutes),
            (.rem, s.remMinutes)
        ]

        return VStack(alignment: .leading, spacing: 14) {
            Text("STAGE BREAKDOWN")
                .whoopHeader()

            // Horizontal stacked bar
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(rows, id: \.0) { stage, mins in
                        let w = max(2, geo.size.width * CGFloat(Double(mins) / total) - 2)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(stageColor(stage))
                            .frame(width: w, height: 14)
                    }
                }
            }
            .frame(height: 14)

            ForEach(rows, id: \.0) { stage, mins in
                HStack {
                    Circle()
                        .fill(stageColor(stage))
                        .frame(width: 8, height: 8)
                    Text(stage.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(WhoopTheme.textPrimary)
                    Spacer()
                    Text("\(Int((Double(mins) / total * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WhoopTheme.textSecondary)
                        .frame(width: 40, alignment: .trailing)
                    Text(formatHours(mins))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WhoopTheme.textPrimary)
                        .frame(width: 64, alignment: .trailing)
                }
            }
        }
        .whoopCard()
    }

    private var nightHRCard: some View {
        let nightPoints = day.originRecords.prefix(28).filter { $0.avgHeartRate > 0 }
        return VStack(alignment: .leading, spacing: 12) {
            Text("OVERNIGHT HEART RATE")
                .whoopHeader()
            if !nightPoints.isEmpty {
                Chart(Array(nightPoints)) { pt in
                    AreaMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("HR", pt.avgHeartRate)
                    )
                    .foregroundStyle(WhoopTheme.sleepBlue.opacity(0.22))
                    LineMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("HR", pt.avgHeartRate)
                    )
                    .foregroundStyle(WhoopTheme.sleepBlue)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.hour().minute())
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
