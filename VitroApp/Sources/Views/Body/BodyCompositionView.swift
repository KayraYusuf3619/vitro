import SwiftUI
import Charts

struct BodyCompositionView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onAskCoach: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private var isScanning: Bool { ble.isMeasuringBIA }
    private var latest: BodyCompositionRecord? {
        ble.lastCompletedBIA ?? store.bodyCompositions.first
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            LinearGradient(
                colors: [WhoopTheme.stressCyan.opacity(0.13), WhoopTheme.bgPrimary.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 260)
            .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        scanCard

                        if let rec = latest {
                            heroBreakdownCard(rec)
                            allMetricsCard(rec)
                            coachHandoffButton(rec)
                        }

                        if store.bodyCompositions.count >= 2 {
                            trendChartCard
                        }

                        historySection

                        disclaimerFooter

                        Spacer(minLength: 28)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
            }
        }
        .onDisappear {
            if ble.isMeasuringBIA {
                ble.stopBodyComposition()
            }
        }
    }

    private var headerBar: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "figure.arms.open")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(WhoopTheme.stressCyan)
                Text("BODY COMPOSITION")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 12)
            }
            Spacer()
            Text(ble.connectionState == .connected ? "LIVE BAND" : (store.isDemoMode ? "PREVIEW" : "OFFLINE"))
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.1)
                .foregroundColor(ble.connectionState == .connected ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(WhoopTheme.bgElevated)
                .clipShape(Capsule())

            Button {
                WhoopTheme.hapticLight()
                if ble.isMeasuringBIA { ble.stopBodyComposition() }
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(WhoopTheme.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(WhoopTheme.bgElevated)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // MARK: - Interactive BIA Scan Card

    private var scanCard: some View {
        let accent = isScanning && ble.biaLeadOff ? WhoopTheme.recoveryYellow : WhoopTheme.stressCyan
        return VStack(spacing: 14) {
            HStack {
                Text("BIA IMPEDANCE SCAN")
                    .whoopHeader()
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(isScanning ? accent : WhoopTheme.textMuted)
                        .frame(width: 6, height: 6)
                    Text(isScanning ? (ble.biaLeadOff ? "TOUCH ELECTRODE" : "LEAD CONNECTED") : "READY")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.0)
                        .foregroundColor(isScanning ? accent : WhoopTheme.textSecondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.white.opacity(0.05))
                .clipShape(Capsule())
            }

            WhoopRingGauge(
                title: isScanning ? "SCANNING" : "PROGRESS",
                valueText: "\(ble.biaProgress)",
                unitText: "%",
                progress: Double(ble.biaProgress) / 100.0,
                color: accent,
                size: 146,
                lineWidth: 9.5,
                showSubtitle: true,
                subtitle: isScanning ? (ble.biaLeadOff ? "HOLD FINGER" : "MEASURING") : "14 METRICS"
            )

            Text("Wear the band snugly and rest a finger from your opposite hand on the side metal electrode during the scan.")
                .font(.system(size: 12))
                .foregroundColor(WhoopTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)

            Button {
                WhoopTheme.hapticLight()
                if isScanning {
                    ble.stopBodyComposition()
                } else {
                    ble.startBodyComposition()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isScanning ? "stop.fill" : "waveform.path.ecg.rectangle")
                        .font(.system(size: 13, weight: .semibold))
                    Text(isScanning ? "STOP SCAN" : "START BIA SCAN")
                        .font(.system(size: 11.5, weight: .bold))
                        .tracking(1.3)
                }
                .foregroundColor(isScanning ? WhoopTheme.textPrimary : WhoopTheme.bgPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(isScanning ? WhoopTheme.recoveryRed : WhoopTheme.stressCyan)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            Text(ble.biaStatusMessage)
                .font(.system(size: 11))
                .foregroundColor(WhoopTheme.textMuted)
        }
        .whoopCard(cornerRadius: 18, padding: 14, accent: accent)
    }

    // MARK: - Hero Breakdown Card

    private func heroBreakdownCard(_ rec: BodyCompositionRecord) -> some View {
        let total = max(1.0, rec.leanBodyMassKg + rec.fatMassKg + rec.boneMassKg)
        let leanFrac = rec.leanBodyMassKg / total
        let fatFrac = rec.fatMassKg / total
        let boneFrac = rec.boneMassKg / total
        let cat = rec.bodyFatCategory(isMale: store.profile.isMale)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("LATEST BREAKDOWN")
                    .whoopHeader()
                Spacer()
                Text(cat.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(1.1)
                    .foregroundColor(WhoopTheme.bgPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(WhoopTheme.recoveryGreen)
                    .clipShape(Capsule())
            }

            HStack(spacing: 0) {
                heroStat("Body Fat", String(format: "%.1f%%", rec.bodyFatPercent), WhoopTheme.recoveryYellow)
                Rectangle().fill(WhoopTheme.divider).frame(width: 0.75, height: 32)
                heroStat("Muscle Mass", String(format: "%.1f kg", rec.muscleMassKg), WhoopTheme.recoveryGreen)
                Rectangle().fill(WhoopTheme.divider).frame(width: 0.75, height: 32)
                heroStat("BMI", String(format: "%.1f", rec.bmi), WhoopTheme.strainBlue)
                Rectangle().fill(WhoopTheme.divider).frame(width: 0.75, height: 32)
                heroStat("BMR", WhoopTheme.formatInt(Int(rec.basalMetabolicRateKcal.rounded())), WhoopTheme.stressCyan)
            }

            // Stacked mass proportion bar
            VStack(spacing: 6) {
                GeometryReader { geo in
                    HStack(spacing: 2.5) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(WhoopTheme.recoveryGreen)
                            .frame(width: max(8, geo.size.width * CGFloat(leanFrac) - 2.5), height: 9)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(WhoopTheme.recoveryYellow)
                            .frame(width: max(8, geo.size.width * CGFloat(fatFrac) - 2.5), height: 9)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(WhoopTheme.textSecondary.opacity(0.6))
                            .frame(width: max(6, geo.size.width * CGFloat(boneFrac)), height: 9)
                    }
                }
                .frame(height: 9)

                HStack {
                    legendDot("Lean Mass", WhoopTheme.recoveryGreen)
                    Spacer()
                    legendDot("Fat Mass", WhoopTheme.recoveryYellow)
                    Spacer()
                    legendDot("Bone Mass", WhoopTheme.textSecondary.opacity(0.75))
                }
            }
        }
        .whoopCard()
    }

    private func heroStat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(WhoopTheme.textSecondary)
                .lineLimit(1)
            Text(value)
                .whoopMetric(size: 16, weight: .semibold, color: color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    private func legendDot(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(WhoopTheme.textSecondary)
        }
    }

    // MARK: - All 14 Hardware Metrics Grid

    private func allMetricsCard(_ rec: BodyCompositionRecord) -> some View {
        let items: [(String, String)] = [
            ("Body Fat", String(format: "%.1f%%", rec.bodyFatPercent)),
            ("Fat Mass", String(format: "%.1f kg", rec.fatMassKg)),
            ("Lean Body Mass", String(format: "%.1f kg", rec.leanBodyMassKg)),
            ("Muscle Rate", String(format: "%.1f%%", rec.muscleRatePercent)),
            ("Muscle Mass", String(format: "%.1f kg", rec.muscleMassKg)),
            ("Skeletal Muscle", String(format: "%.1f%%", rec.skeletalMuscleRatePercent)),
            ("Subcutaneous Fat", String(format: "%.1f%%", rec.subcutaneousFatPercent)),
            ("Body Water", String(format: "%.1f%%", rec.bodyWaterPercent)),
            ("Water Mass", String(format: "%.1f kg", rec.waterMassKg)),
            ("Bone Mass", String(format: "%.1f kg", rec.boneMassKg)),
            ("Protein Rate", String(format: "%.1f%%", rec.proteinRatePercent)),
            ("Protein Mass", String(format: "%.1f kg", rec.proteinMassKg)),
            ("BMI", String(format: "%.1f", rec.bmi)),
            ("Basal Metabolic Rate", "\(WhoopTheme.formatInt(Int(rec.basalMetabolicRateKcal.rounded()))) kcal")
        ]

        return VStack(alignment: .leading, spacing: 10) {
            Text("ALL 14 HARDWARE METRICS")
                .whoopHeader()

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(items, id: \.0) { title, value in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(WhoopTheme.textSecondary)
                            .lineLimit(1)
                        Text(value)
                            .whoopMetric(size: 17, weight: .semibold, color: WhoopTheme.textPrimary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(WhoopTheme.bgElevated.opacity(0.78))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.05), lineWidth: 0.75)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
        }
        .whoopCard()
    }

    private func coachHandoffButton(_ rec: BodyCompositionRecord) -> some View {
        Button {
            WhoopTheme.hapticLight()
            let prompt = String(
                format: "Analyze my latest body composition scan: Body Fat %.1f%% (%.1f kg), Muscle Mass %.1f kg, Lean Mass %.1f kg, Body Water %.1f%%, BMI %.1f, BMR %d kcal. Combine with my recovery and training load to suggest nutrition and training tips.",
                rec.bodyFatPercent, rec.fatMassKg, rec.muscleMassKg, rec.leanBodyMassKg, rec.bodyWaterPercent, rec.bmi, Int(rec.basalMetabolicRateKcal.rounded())
            )
            dismiss()
            onAskCoach(prompt)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(WhoopTheme.recoveryGreen)
                Text("ASK VITRO COACH TO ANALYZE")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.2)
                    .foregroundColor(WhoopTheme.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(WhoopTheme.textMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(WhoopTheme.bgCard)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(WhoopTheme.recoveryGreen.opacity(0.32), lineWidth: 0.85)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Body Fat % Trend Chart

    private var trendChartCard: some View {
        let ordered = store.bodyCompositions.sorted { $0.timestamp < $1.timestamp }
        return VStack(alignment: .leading, spacing: 12) {
            Text("BODY FAT TREND (%)")
                .whoopHeader()

            Chart(ordered) { item in
                AreaMark(
                    x: .value("Date", item.timestamp),
                    y: .value("Body Fat", item.bodyFatPercent)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(
                    LinearGradient(
                        colors: [WhoopTheme.stressCyan.opacity(0.24), WhoopTheme.stressCyan.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("Date", item.timestamp),
                    y: .value("Body Fat", item.bodyFatPercent)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(WhoopTheme.stressCyan)
                .lineStyle(StrokeStyle(lineWidth: 2.0))
                PointMark(
                    x: .value("Date", item.timestamp),
                    y: .value("Body Fat", item.bodyFatPercent)
                )
                .symbolSize(34)
                .foregroundStyle(WhoopTheme.stressCyan)
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel()
                        .font(.system(size: 9, weight: .medium).width(.condensed))
                        .foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.system(size: 9, weight: .medium).width(.condensed))
                        .foregroundStyle(WhoopTheme.textMuted)
                }
            }
            .frame(height: 140)
        }
        .whoopCard()
    }

    // MARK: - Scan History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SCAN HISTORY")
                    .whoopHeader()
                Spacer()
                Text("\(store.bodyCompositions.count) SAVED")
                    .whoopHeader(color: WhoopTheme.textMuted, size: 9)
            }

            ForEach(store.bodyCompositions) { rec in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "%.1f%% Body Fat", rec.bodyFatPercent))
                            .whoopRowTitle()
                        Text(String(format: "Muscle %.1f kg • Water %.1f%% • %@", rec.muscleMassKg, rec.bodyWaterPercent, rec.timestamp.formatted(date: .abbreviated, time: .shortened)))
                            .font(.system(size: 11))
                            .foregroundColor(WhoopTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        WhoopTheme.hapticLight()
                        store.deleteBodyComposition(id: rec.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundColor(WhoopTheme.textMuted)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(WhoopTheme.bgCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private var disclaimerFooter: some View {
        Text("Single-channel wrist BIA is best used for tracking trends over time and does not replace medical DEXA body composition scans.")
            .font(.system(size: 10.5))
            .foregroundColor(WhoopTheme.textMuted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.top, 4)
    }
}
