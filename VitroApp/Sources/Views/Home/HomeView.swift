import SwiftUI
import Charts

struct HomeView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onSelectTab: (VitroTab) -> Void
    let onOpenDevice: () -> Void
    let onOpenProfile: () -> Void

    private var day: DailySummary { store.currentSummary }
    private var monitorMetrics: [HealthMonitorMetric] {
        WhoopMetricsEngine.buildHealthMonitor(for: day, history: store.sortedSummaries)
    }
    private var inRangeCount: Int {
        monitorMetrics.filter { $0.status == .withinRange }.count
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            // Ambient WHOOP top tint matching today's recovery zone
            LinearGradient(
                colors: [WhoopTheme.color(for: day.recoveryZone).opacity(0.20), WhoopTheme.bgPrimary.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 290)
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    headerBar

                    if store.isDemoMode {
                        demoBanner
                    }

                    WhoopTriadGaugesView(
                        sleepPercent: day.sleepPerformance,
                        recoveryScore: day.recoveryScore,
                        recoveryZone: day.recoveryZone,
                        dayStrain: day.dayStrain,
                        onSelectTab: onSelectTab
                    )

                    liveBiometricsCard

                    healthMonitorCard

                    todayOverviewCards

                    journalCard

                    Spacer(minLength: 96)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .refreshable {
                ble.syncAll()
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        ZStack {
            HStack {
                Button(action: onOpenProfile) {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundColor(WhoopTheme.textPrimary)
                }
                .buttonStyle(.plain)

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
        .padding(.vertical, 4)
    }

    private var demoBanner: some View {
        Button(action: onOpenDevice) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(WhoopTheme.recoveryGreen)
                Text("PREVIEW DATA • TAP TO PAIR YOUR VITRO BAND")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 10)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(WhoopTheme.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(WhoopTheme.bgElevated.opacity(0.9))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(WhoopTheme.recoveryGreen.opacity(0.35), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Live Biometrics

    private var liveBiometricsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(ble.isMeasuringHR ? WhoopTheme.recoveryRed : WhoopTheme.textMuted)
                        .frame(width: 7, height: 7)
                    Text("LIVE BIOMETRICS")
                        .whoopHeader()
                }
                Spacer()
                if ble.bandNotWornAlert {
                    Text("NOT WORN")
                        .whoopHeader(color: WhoopTheme.recoveryYellow, size: 10)
                }
            }

            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(ble.liveHeartRate.map(String.init) ?? (day.restingHR > 0 ? "\(day.restingHR)" : "—"))
                            .whoopMetric(size: 38, color: WhoopTheme.textPrimary)
                        Text("BPM")
                            .whoopHeader(color: WhoopTheme.textSecondary, size: 11)
                    }
                    Text(ble.isMeasuringHR ? "Streaming from VITRO" : "Resting HR baseline")
                        .font(.system(size: 11))
                        .foregroundColor(WhoopTheme.textSecondary)
                }

                Spacer()

                if !ble.liveHRHistory.isEmpty {
                    Chart(ble.liveHRHistory) { sample in
                        LineMark(
                            x: .value("Time", sample.timestamp),
                            y: .value("BPM", sample.bpm)
                        )
                        .foregroundStyle(WhoopTheme.recoveryRed)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(width: 110, height: 44)
                } else {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ble.liveSpO2.map { "\($0)%" } ?? (day.avgSpO2 > 0 ? String(format: "%.1f%%", day.avgSpO2) : "—"))
                            .whoopMetric(size: 22, color: WhoopTheme.strainBlue)
                        Text("SpO₂")
                            .whoopHeader(size: 10, preserveCase: true)
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    if ble.connectionState != .connected {
                        onOpenDevice()
                    } else if ble.isMeasuringHR {
                        ble.stopLiveHR()
                    } else {
                        ble.startLiveHR()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: ble.isMeasuringHR ? "stop.fill" : "heart.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text(ble.isMeasuringHR ? "STOP HR" : "MEASURE HR")
                            .whoopHeader(color: ble.isMeasuringHR ? WhoopTheme.recoveryRed : WhoopTheme.textPrimary, size: 10)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(WhoopTheme.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    if ble.connectionState != .connected {
                        onOpenDevice()
                    } else if ble.isMeasuringSpO2 {
                        ble.stopLiveSpO2()
                    } else {
                        ble.startLiveSpO2()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: ble.isMeasuringSpO2 ? "stop.fill" : "drop.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text(ble.isMeasuringSpO2 ? "STOP SpO₂" : "MEASURE SpO₂")
                            .whoopHeader(color: ble.isMeasuringSpO2 ? WhoopTheme.strainBlue : WhoopTheme.textPrimary, size: 10, preserveCase: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(WhoopTheme.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .whoopCard()
    }

    // MARK: - Health Monitor

    private var healthMonitorCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("HEALTH MONITOR")
                    .whoopHeader()
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: inRangeCount == monitorMetrics.count ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(inRangeCount == monitorMetrics.count ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow)
                    Text("\(inRangeCount)/\(monitorMetrics.count) WITHIN RANGE")
                        .whoopHeader(color: inRangeCount == monitorMetrics.count ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow, size: 10)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(monitorMetrics) { m in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(statusColor(m.status).opacity(0.16))
                            .frame(width: 30, height: 30)
                            .overlay(
                                Image(systemName: m.sfSymbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(statusColor(m.status))
                            )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.title)
                                .whoopHeader(size: 9, preserveCase: m.title == "SpO₂")
                            Text(m.valueText)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WhoopTheme.textPrimary)
                            Text(m.baselineText)
                                .font(.system(size: 10))
                                .foregroundColor(WhoopTheme.textMuted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(WhoopTheme.bgElevated.opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .whoopCard()
    }

    // MARK: - Today's Activities & Sleep

    private var todayOverviewCards: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MY DAY")
                .whoopHeader()

            if let sleep = day.sleepSession {
                Button { onSelectTab(.sleep) } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(WhoopTheme.sleepBlue.opacity(0.2))
                            .frame(width: 42, height: 42)
                            .overlay(
                                Image(systemName: "moon.stars.fill")
                                    .foregroundColor(WhoopTheme.sleepBlue)
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SLEEP")
                                .whoopHeader(color: WhoopTheme.sleepBlue, size: 10)
                            Text(formatMinutes(sleep.totalSleepMinutes))
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundColor(WhoopTheme.textPrimary)
                        }
                        Spacer()
                        Text("\(sleep.sleepPerformancePercent)%")
                            .whoopMetric(size: 20, color: WhoopTheme.sleepBlue)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(WhoopTheme.textMuted)
                    }
                    .whoopCard(cornerRadius: 14, padding: 14)
                }
                .buttonStyle(.plain)
            }

            ForEach(day.workouts) { w in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(WhoopTheme.strainBlue.opacity(0.2))
                        .frame(width: 42, height: 42)
                        .overlay(
                            Image(systemName: w.activityType.sfSymbol)
                                .foregroundColor(WhoopTheme.strainBlue)
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.title.uppercased())
                            .whoopHeader(color: WhoopTheme.strainBlue, size: 10)
                        Text("\(w.durationMinutes) min • \(w.calories) kcal")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(WhoopTheme.textPrimary)
                    }
                    Spacer()
                    Text(String(format: "%.1f", w.strain))
                        .whoopMetric(size: 20, color: WhoopTheme.strainBlue)
                }
                .whoopCard(cornerRadius: 14, padding: 14)
            }

            HStack(spacing: 10) {
                compactStatTile(title: "STEPS", value: "\(day.steps)", icon: "figure.walk", color: WhoopTheme.textPrimary)
                compactStatTile(title: "CALORIES", value: "\(day.calories)", icon: "flame.fill", color: WhoopTheme.recoveryYellow)
                compactStatTile(title: "DISTANCE", value: String(format: "%.1f km", Double(day.distanceMeters) / 1000.0), icon: "map.fill", color: WhoopTheme.strainBlue)
            }
        }
    }

    private func compactStatTile(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(WhoopTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .whoopHeader(size: 9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .whoopCard(cornerRadius: 14, padding: 12)
    }

    // MARK: - Journal

    private var journalCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("MY JOURNAL")
                    .whoopHeader()
                Spacer()
                Text("LOCAL ONLY")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                ForEach(JournalTag.allCases) { tag in
                    let active = day.journal.tags.contains(tag)
                    Button {
                        store.toggleJournalTag(tag, for: day.dateKey)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tag.sfSymbol)
                                .font(.system(size: 11, weight: .semibold))
                            Text(tag.rawValue)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundColor(active ? WhoopTheme.bgPrimary : WhoopTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .padding(.horizontal, 8)
                        .background(active ? WhoopTheme.recoveryGreen : WhoopTheme.bgElevated)
                        .clipShape(Capsule())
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
