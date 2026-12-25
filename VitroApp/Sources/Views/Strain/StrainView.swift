import SwiftUI
import Charts

struct StrainView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onOpenDevice: () -> Void
    @State private var showLiveWorkout = false

    private var day: DailySummary { store.currentSummary }
    private var zones: [HRZoneBreakdown] {
        WhoopMetricsEngine.computeHRZones(from: day.originRecords, maxHR: store.profile.maxHR)
    }
    private var hrTimeline: [OriginIntervalRecord] {
        day.originRecords.filter { $0.avgHeartRate >= 35 }
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            LinearGradient(
                colors: [WhoopTheme.strainBlue.opacity(0.16), WhoopTheme.bgPrimary.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 270)
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 15) {
                    headerBar

                    WhoopRingGauge(
                        title: "DAY STRAIN",
                        valueText: String(format: "%.1f", day.dayStrain),
                        unitText: nil,
                        progress: day.dayStrain / 21.0,
                        color: WhoopTheme.strainBlue,
                        size: 190,
                        lineWidth: 13,
                        showSubtitle: true,
                        subtitle: String(format: "OPTIMAL %.1f–%.1f", day.optimalStrainLow, day.optimalStrainHigh),
                        targetRange: (day.optimalStrainLow / 21.0)...(day.optimalStrainHigh / 21.0)
                    )
                    .padding(.top, 4)

                    strainCoachLaunchCard

                    optimalRangeCard

                    intradayHeartRateCard

                    hrZonesCard

                    HStack(spacing: 10) {
                        tile("STEPS", "\(day.steps)", "figure.walk", WhoopTheme.strainBlue)
                        tile("CALORIES", "\(day.calories) kcal", "flame.fill", WhoopTheme.recoveryYellow)
                        tile("DISTANCE", String(format: "%.2f km", Double(day.distanceMeters) / 1000.0), "location.fill", WhoopTheme.stressCyan)
                    }

                    if !day.workouts.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("LOGGED ACTIVITIES")
                                .whoopHeader()
                            ForEach(day.workouts) { w in
                                HStack(spacing: 12) {
                                    WhoopScoreBadge(
                                        text: String(format: "%.1f", w.strain),
                                        color: WhoopTheme.strainBlue,
                                        icon: w.activityType.sfSymbol
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(w.title.uppercased())
                                            .font(.system(size: 12.5, weight: .heavy))
                                            .tracking(0.8)
                                            .foregroundColor(WhoopTheme.textPrimary)
                                        Text("\(w.durationMinutes) min • Avg \(w.avgHR) bpm • Max \(w.maxHR) bpm")
                                            .font(.system(size: 11).width(.condensed))
                                            .foregroundColor(WhoopTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text("\(w.calories) kcal")
                                        .font(.system(size: 13, weight: .heavy).width(.condensed))
                                        .monospacedDigit()
                                        .foregroundColor(WhoopTheme.textSecondary)
                                }
                                .whoopCard(cornerRadius: 14, padding: 12)
                            }
                        }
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
        .fullScreenCover(isPresented: $showLiveWorkout) {
            LiveWorkoutView(store: store, ble: ble)
        }
    }

    private var headerBar: some View {
        ZStack {
            HStack {
                Text("STRAIN")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 13)
                Spacer()
                BandStatusPill(ble: ble, store: store, action: onOpenDevice)
            }
            WhoopDateSelectorPill(store: store)
        }
    }

    // MARK: - Sleek WHOOP Strain Coach Launcher

    private var strainCoachLaunchCard: some View {
        Button {
            WhoopTheme.hapticLight()
            showLiveWorkout = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(WhoopTheme.strainBlue.opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: "bolt.heart.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(WhoopTheme.strainBlue)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("STRAIN COACH")
                        .font(.system(size: 11.5, weight: .heavy))
                        .tracking(1.2)
                        .foregroundColor(WhoopTheme.textPrimary)
                        .lineLimit(1)
                    Text("Live BLE heart rate & target zones")
                        .font(.system(size: 11))
                        .foregroundColor(WhoopTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 4) {
                    Text("START")
                        .font(.system(size: 10.5, weight: .heavy))
                        .tracking(1.1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .black))
                }
                .foregroundColor(WhoopTheme.bgPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(WhoopTheme.strainBlue)
                .clipShape(Capsule())
            }
            .whoopCard(cornerRadius: 15, padding: 12, accent: WhoopTheme.strainBlue)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Optimal Strain Target Spectrum

    private var optimalRangeCard: some View {
        let statusText: String = {
            if day.dayStrain < day.optimalStrainLow {
                return "RESTORATIVE"
            } else if day.dayStrain <= day.optimalStrainHigh {
                return "OPTIMAL"
            } else {
                return "OVERREACHING"
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("STRAIN BALANCE • \(statusText)")
                    .whoopHeader(size: 9.5)
                    .lineLimit(1)
                Spacer()
                Text(String(format: "TARGET %.1f–%.1f", day.optimalStrainLow, day.optimalStrainHigh))
                    .whoopHeader(color: WhoopTheme.strainBlue, size: 9.5)
                    .lineLimit(1)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(WhoopTheme.bgElevated).frame(height: 8)
                    let startX = geo.size.width * CGFloat(day.optimalStrainLow / 21.0)
                    let widthX = geo.size.width * CGFloat((day.optimalStrainHigh - day.optimalStrainLow) / 21.0)
                    Capsule()
                        .fill(WhoopTheme.strainBlue.opacity(0.42))
                        .frame(width: max(8, widthX), height: 8)
                        .offset(x: startX)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 13, height: 13)
                        .overlay(Circle().stroke(WhoopTheme.strainBlue, lineWidth: 2.5))
                        .shadow(color: WhoopTheme.strainBlue.opacity(0.55), radius: 4)
                        .offset(x: max(0, min(geo.size.width - 13, geo.size.width * CGFloat(day.dayStrain / 21.0) - 6.5)))
                }
            }
            .frame(height: 13)

            HStack {
                Text("0.0 RESTORATIVE")
                Spacer()
                Text("14.0 OPTIMAL")
                Spacer()
                Text("21.0 ALL-OUT")
            }
            .font(.system(size: 8.5, weight: .bold).width(.condensed))
            .tracking(0.8)
            .foregroundColor(WhoopTheme.textMuted)
        }
        .whoopCard()
    }

    // MARK: - Intraday Heart Rate Curve (from VITRO 0xDF intervals)

    private var intradayHeartRateCard: some View {
        let peakBPM = hrTimeline.map { $0.avgHeartRate }.max() ?? 0
        let avgBPM = hrTimeline.isEmpty ? 0 : (hrTimeline.map { $0.avgHeartRate }.reduce(0, +) / hrTimeline.count)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("INTRADAY HEART RATE")
                    .whoopHeader()
                Spacer()
                if peakBPM > 0 {
                    HStack(spacing: 10) {
                        Text("AVG \(avgBPM)")
                            .whoopHeader(color: WhoopTheme.textSecondary, size: 9.5)
                        Text("PEAK \(peakBPM) BPM")
                            .whoopHeader(color: WhoopTheme.strainBlue, size: 9.5)
                    }
                }
            }

            if hrTimeline.count >= 2 {
                Chart(hrTimeline) { rec in
                    AreaMark(
                        x: .value("Time", rec.timestamp),
                        y: .value("BPM", rec.avgHeartRate)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [WhoopTheme.strainBlue.opacity(0.26), WhoopTheme.strainBlue.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("Time", rec.timestamp),
                        y: .value("BPM", rec.avgHeartRate)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(WhoopTheme.strainBlue)
                    .lineStyle(StrokeStyle(lineWidth: 2.0))
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisValueLabel(format: .dateTime.hour().minute())
                            .font(.system(size: 9, weight: .semibold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                            .foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel()
                            .font(.system(size: 9, weight: .semibold).width(.condensed))
                            .foregroundStyle(WhoopTheme.textMuted)
                    }
                }
                .padding(.trailing, 10)
                .frame(height: 124)
            } else {
                Text("Pull down to sync 5-minute cardiovascular intervals from VITRO.")
                    .font(.system(size: 11.5))
                    .foregroundColor(WhoopTheme.textMuted)
                    .padding(.vertical, 6)
            }
        }
        .whoopCard()
    }

    // MARK: - WHOOP Heart Rate Zones Breakdown

    private var hrZonesCard: some View {
        let totalMins = max(1, zones.map { $0.minutes }.reduce(0, +))
        let hasAnyZone = zones.contains { $0.minutes > 0 }

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("HEART RATE ZONES")
                    .whoopHeader()
                Spacer()
                Text("MAX HR \(store.profile.maxHR) BPM")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }

            ForEach(zones.reversed()) { z in
                let pct = hasAnyZone ? Int((Double(z.minutes) / Double(totalMins) * 100.0).rounded()) : 0
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(WhoopTheme.color(for: z.zone))
                            .frame(width: 3.5, height: 12)
                        Text("ZONE \(z.zone) • \(z.label)")
                            .whoopHeader(color: WhoopTheme.color(for: z.zone), size: 9.5)
                        Spacer()
                        Text(z.rangeText)
                            .font(.system(size: 10).width(.condensed))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textMuted)
                        Text("\(pct)%")
                            .font(.system(size: 11.5, weight: .bold).width(.condensed))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textSecondary)
                            .frame(width: 32, alignment: .trailing)
                        Text("\(z.minutes)m")
                            .font(.system(size: 13.5, weight: .heavy).width(.condensed))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textPrimary)
                            .frame(width: 36, alignment: .trailing)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(WhoopTheme.bgElevated).frame(height: 5.5)
                            if z.minutes > 0 {
                                Capsule()
                                    .fill(WhoopTheme.color(for: z.zone))
                                    .frame(width: max(6, geo.size.width * CGFloat(z.fraction)), height: 5.5)
                            }
                        }
                    }
                    .frame(height: 5.5)
                }
            }
        }
        .whoopCard()
    }

    private func tile(_ title: String, _ value: String, _ icon: String, _ accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .foregroundColor(accent)
                .font(.system(size: 12, weight: .bold))
            Text(value)
                .whoopMetric(size: 18, weight: .heavy)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .whoopHeader(size: 8.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .whoopCard(cornerRadius: 14, padding: 12)
    }
}
