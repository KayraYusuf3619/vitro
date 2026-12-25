import SwiftUI

struct LiveWorkoutView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    @Environment(\.dismiss) private var dismiss

    @State private var selectedActivity: WorkoutActivityType = .running
    @State private var isRunning = false
    @State private var startDate = Date()
    @State private var elapsedSeconds = 0
    @State private var samples: [HeartRateSample] = []
    @State private var timer: Timer?

    private var day: DailySummary { store.currentSummary }
    private var currentBPM: Int {
        ble.liveHeartRate ?? samples.last?.bpm ?? 0
    }
    private var currentZone: Int {
        currentBPM > 0 ? WhoopMetricsEngine.hrZone(for: currentBPM, maxHR: store.profile.maxHR) : 1
    }
    private var sessionStrain: Double {
        let hrs = samples.map { $0.bpm }
        return WhoopMetricsEngine.computeStrain(heartRates: hrs, maxHR: store.profile.maxHR, minutesPerSample: 1.0 / 6.0)
    }
    private var projectedDayStrain: Double {
        min(21.0, max(day.dayStrain, ((day.dayStrain * 10 + sessionStrain * 4).rounded() / 10.0)))
    }

    var body: some View {
        ZStack {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            LinearGradient(
                colors: [
                    (currentBPM > 0 ? WhoopTheme.color(for: currentZone) : WhoopTheme.strainBlue)
                        .opacity(isRunning ? 0.18 : 0.08),
                    WhoopTheme.bgPrimary
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 18) {
                // Top Telemetry Header
                ZStack {
                    HStack {
                        Button {
                            WhoopTheme.hapticLight()
                            stopSession(save: false)
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(WhoopTheme.textPrimary)
                                .frame(width: 34, height: 34)
                                .background(WhoopTheme.bgCard)
                                .overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.8))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Text(ble.connectionState == .connected ? "BLE LIVE" : "OFFLINE")
                            .font(.system(size: 9.5, weight: .heavy).width(.condensed))
                            .tracking(1.0)
                            .foregroundColor(ble.connectionState == .connected ? WhoopTheme.recoveryGreen : WhoopTheme.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(WhoopTheme.bgCard)
                            .clipShape(Capsule())
                    }

                    HStack(spacing: 6) {
                        Circle()
                            .fill(isRunning ? WhoopTheme.recoveryRed : WhoopTheme.strainBlue)
                            .frame(width: 6.5, height: 6.5)
                        Text("STRAIN COACH")
                            .whoopHeader(color: WhoopTheme.textPrimary, size: 12)
                    }
                }

                // Activity Selector Strip
                if !isRunning {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(WorkoutActivityType.allCases) { type in
                                let active = selectedActivity == type
                                Button {
                                    WhoopTheme.hapticLight()
                                    selectedActivity = type
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: type.sfSymbol)
                                            .font(.system(size: 11.5, weight: .bold))
                                        Text(type.rawValue.uppercased())
                                            .font(.system(size: 10, weight: .heavy))
                                            .tracking(1.1)
                                    }
                                    .foregroundColor(active ? WhoopTheme.bgPrimary : WhoopTheme.textSecondary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 9)
                                    .background(active ? WhoopTheme.textPrimary : WhoopTheme.bgCard)
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.white.opacity(active ? 0.0 : 0.07), lineWidth: 0.8)
                                    )
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                } else {
                    Text(selectedActivity.rawValue.uppercased())
                        .whoopHeader(color: WhoopTheme.strainBlue, size: 11)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(WhoopTheme.strainBlue.opacity(0.14))
                        .clipShape(Capsule())
                }

                Spacer(minLength: 0)

                // WHOOP Strain Coach Precision 265° Dial
                WhoopRingGauge(
                    title: "ACTIVITY STRAIN",
                    valueText: String(format: "%.1f", isRunning ? sessionStrain : day.dayStrain),
                    unitText: nil,
                    progress: (isRunning ? projectedDayStrain : day.dayStrain) / 21.0,
                    color: WhoopTheme.strainBlue,
                    size: 176,
                    lineWidth: 12,
                    showSubtitle: true,
                    subtitle: String(format: "TARGET %.1f–%.1f", day.optimalStrainLow, day.optimalStrainHigh),
                    targetRange: (day.optimalStrainLow / 21.0)...(day.optimalStrainHigh / 21.0)
                )

                // Live Heart Rate & 5-Zone Telemetry Bar
                VStack(spacing: 10) {
                    HStack(alignment: currentBPM > 0 ? .firstTextBaseline : .center, spacing: 8) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(currentBPM > 0 ? WhoopTheme.recoveryRed : WhoopTheme.textMuted)
                        if currentBPM > 0 {
                            Text("\(currentBPM)")
                                .whoopMetric(size: 54, weight: .heavy, color: WhoopTheme.textPrimary)
                        } else {
                            Text("—")
                                .font(.system(size: 40, weight: .light))
                                .foregroundColor(WhoopTheme.textMuted)
                        }
                        Text("BPM")
                            .whoopHeader(color: WhoopTheme.textSecondary, size: 11)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(currentBPM > 0 ? "ZONE \(currentZone)" : "STANDBY")
                                .whoopHeader(
                                    color: currentBPM > 0 ? WhoopTheme.color(for: currentZone) : WhoopTheme.textMuted,
                                    size: 11
                                )
                            Text(currentBPM > 0 ? "\(Int((Double(currentBPM) / Double(max(130, store.profile.maxHR)) * 100).rounded()))% MAX HR" : "Awaiting wrist HR")
                                .font(.system(size: 10, weight: .semibold).width(.condensed))
                                .foregroundColor(WhoopTheme.textMuted)
                        }
                    }

                    HStack(spacing: 5) {
                        ForEach(1...5, id: \.self) { z in
                            let active = currentBPM > 0 && z == currentZone
                            VStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(WhoopTheme.color(for: z).opacity(active ? 1.0 : 0.22))
                                    .frame(height: active ? 10 : 6)
                                Text("Z\(z)")
                                    .font(.system(size: 8.5, weight: .bold).width(.condensed))
                                    .foregroundColor(active ? WhoopTheme.textPrimary : WhoopTheme.textMuted)
                            }
                            .animation(.easeInOut(duration: 0.22), value: currentZone)
                        }
                    }
                }
                .whoopCard(cornerRadius: 16, padding: 14)

                // Telemetry Stat Strip
                HStack(spacing: 10) {
                    liveStat("DURATION", formatTimer(elapsedSeconds), WhoopTheme.textPrimary)
                    liveStat("AVG BPM", averageBPMText, WhoopTheme.textPrimary)
                    liveStat("PEAK BPM", peakBPMText, WhoopTheme.recoveryRed)
                }

                Spacer(minLength: 0)

                // Primary Action Trigger
                if !isRunning {
                    Button {
                        WhoopTheme.hapticLight()
                        startSession()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 12, weight: .black))
                            Text("START \(selectedActivity.rawValue.uppercased())")
                                .font(.system(size: 12.5, weight: .heavy))
                                .tracking(1.4)
                        }
                        .foregroundColor(WhoopTheme.bgPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(WhoopTheme.recoveryGreen)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        WhoopTheme.hapticLight()
                        stopSession(save: true)
                        dismiss()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 12, weight: .black))
                            Text("END & SAVE ACTIVITY")
                                .font(.system(size: 12.5, weight: .heavy))
                                .tracking(1.4)
                        }
                        .foregroundColor(WhoopTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(WhoopTheme.recoveryRed)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .onDisappear {
            timer?.invalidate()
            if ble.isMeasuringHR {
                ble.stopLiveHR()
            }
        }
    }

    private var averageBPMText: String {
        let valid = samples.map { $0.bpm }.filter { $0 > 0 }
        guard !valid.isEmpty else { return "--" }
        return "\(valid.reduce(0, +) / valid.count)"
    }

    private var peakBPMText: String {
        let valid = samples.map { $0.bpm }.filter { $0 > 0 }
        guard let peak = valid.max() else { return currentBPM > 0 ? "\(currentBPM)" : "--" }
        return "\(max(peak, currentBPM))"
    }

    private func liveStat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .whoopHeader(size: 8.5)
            if value == "--" {
                Text("—")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(WhoopTheme.textMuted)
            } else {
                Text(value)
                    .whoopMetric(size: 23, weight: .heavy, color: color)
            }
        }
        .frame(maxWidth: .infinity)
        .whoopCard(cornerRadius: 14, padding: 12)
    }

    private func startSession() {
        isRunning = true
        startDate = Date()
        elapsedSeconds = 0
        samples.removeAll()
        if ble.connectionState == .connected {
            ble.startLiveHR()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                elapsedSeconds += 1
                if elapsedSeconds % 10 == 0, let hr = ble.liveHeartRate, hr >= 35 {
                    samples.append(HeartRateSample(timestamp: Date(), bpm: hr))
                }
            }
        }
    }

    private func stopSession(save: Bool) {
        timer?.invalidate()
        timer = nil
        if ble.isMeasuringHR {
            ble.stopLiveHR()
        }
        guard save, isRunning else { return }
        let hrs = samples.map { $0.bpm }.filter { $0 > 0 }
        let avg = hrs.isEmpty ? currentBPM : (hrs.reduce(0, +) / hrs.count)
        let maxV = max(hrs.max() ?? 0, currentBPM)
        let mins = max(1, elapsedSeconds / 60)
        let estCalories = max(12, Int(Double(mins) * (avg > 0 ? Double(avg) * 0.065 : 6.5)))
        let workout = WorkoutSession(
            title: selectedActivity.rawValue,
            activityType: selectedActivity,
            startDate: startDate,
            endDate: Date(),
            avgHR: avg,
            maxHR: maxV,
            strain: sessionStrain,
            calories: estCalories,
            hrSamples: samples
        )
        store.addWorkout(workout)
    }

    private func formatTimer(_ sec: Int) -> String {
        let m = sec / 60
        let s = sec % 60
        return String(format: "%02d:%02d", m, s)
    }
}
