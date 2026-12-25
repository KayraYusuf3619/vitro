import SwiftUI

struct StrainView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onOpenDevice: () -> Void
    @State private var showLiveWorkout = false

    private var day: DailySummary { store.currentSummary }
    private var zones: [HRZoneBreakdown] {
        WhoopMetricsEngine.computeHRZones(from: day.originRecords, maxHR: store.profile.maxHR)
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            LinearGradient(
                colors: [WhoopTheme.strainBlue.opacity(0.24), WhoopTheme.bgPrimary.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 300)
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    ZStack {
                        HStack {
                            Text("STRAIN")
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
                        title: "DAY STRAIN",
                        valueText: String(format: "%.1f", day.dayStrain),
                        unitText: nil,
                        progress: day.dayStrain / 21.0,
                        color: WhoopTheme.strainBlue,
                        size: 184,
                        lineWidth: 13,
                        showSubtitle: true,
                        subtitle: String(format: "TARGET %.1f–%.1f", day.optimalStrainLow, day.optimalStrainHigh)
                    )

                    Button {
                        showLiveWorkout = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "bolt.heart.fill")
                                .font(.system(size: 16, weight: .bold))
                            Text("START ACTIVITY • STRAIN COACH")
                                .whoopHeader(color: WhoopTheme.bgPrimary, size: 12)
                        }
                        .foregroundColor(WhoopTheme.bgPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(WhoopTheme.strainBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    optimalRangeCard

                    hrZonesCard

                    HStack(spacing: 10) {
                        tile("STEPS", "\(day.steps)", "figure.walk")
                        tile("CALORIES", "\(day.calories) kcal", "flame.fill")
                        tile("DISTANCE", String(format: "%.1f km", Double(day.distanceMeters) / 1000.0), "map.fill")
                    }

                    if !day.workouts.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ACTIVITIES")
                                .whoopHeader()
                            ForEach(day.workouts) { w in
                                HStack(spacing: 12) {
                                    Image(systemName: w.activityType.sfSymbol)
                                        .foregroundColor(WhoopTheme.strainBlue)
                                        .frame(width: 34, height: 34)
                                        .background(WhoopTheme.strainBlue.opacity(0.18))
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(w.title)
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(WhoopTheme.textPrimary)
                                        Text("\(w.durationMinutes) min • Avg \(w.avgHR) bpm • Max \(w.maxHR)")
                                            .font(.system(size: 11))
                                            .foregroundColor(WhoopTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text(String(format: "%.1f", w.strain))
                                        .whoopMetric(size: 20, color: WhoopTheme.strainBlue)
                                }
                                .whoopCard(cornerRadius: 14, padding: 12)
                            }
                        }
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
        .fullScreenCover(isPresented: $showLiveWorkout) {
            LiveWorkoutView(store: store, ble: ble)
        }
    }

    private var optimalRangeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("OPTIMAL STRAIN TARGET")
                    .whoopHeader()
                Spacer()
                Text(String(format: "%.1f – %.1f", day.optimalStrainLow, day.optimalStrainHigh))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(WhoopTheme.strainBlue)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(WhoopTheme.bgElevated).frame(height: 10)
                    let startX = geo.size.width * CGFloat(day.optimalStrainLow / 21.0)
                    let widthX = geo.size.width * CGFloat((day.optimalStrainHigh - day.optimalStrainLow) / 21.0)
                    Capsule()
                        .fill(WhoopTheme.strainBlue.opacity(0.45))
                        .frame(width: max(8, widthX), height: 10)
                        .offset(x: startX)

                    Circle()
                        .fill(WhoopTheme.textPrimary)
                        .frame(width: 14, height: 14)
                        .offset(x: max(0, min(geo.size.width - 14, geo.size.width * CGFloat(day.dayStrain / 21.0) - 7)))
                }
            }
            .frame(height: 14)
        }
        .whoopCard()
    }

    private var hrZonesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("HEART RATE ZONES")
                .whoopHeader()

            ForEach(zones.reversed()) { z in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("ZONE \(z.zone) • \(z.label)")
                            .whoopHeader(color: WhoopTheme.color(for: z.zone), size: 9.5)
                        Spacer()
                        Text(z.rangeText)
                            .font(.system(size: 10))
                            .foregroundColor(WhoopTheme.textMuted)
                        Text("\(z.minutes)m")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textPrimary)
                            .frame(width: 38, alignment: .trailing)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(WhoopTheme.bgElevated).frame(height: 7)
                            Capsule()
                                .fill(WhoopTheme.color(for: z.zone))
                                .frame(width: max(4, geo.size.width * CGFloat(z.fraction)), height: 7)
                        }
                    }
                    .frame(height: 7)
                }
            }
        }
        .whoopCard()
    }

    private func tile(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .foregroundColor(WhoopTheme.strainBlue)
                .font(.system(size: 13, weight: .semibold))
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(WhoopTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .whoopHeader(size: 9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .whoopCard(cornerRadius: 14, padding: 12)
    }
}
