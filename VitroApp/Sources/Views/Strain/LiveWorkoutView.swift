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

    private var currentBPM: Int {
        ble.liveHeartRate ?? samples.last?.bpm ?? 0
    }
    private var currentZone: Int {
        currentBPM > 0 ? WhoopMetricsEngine.hrZone(for: currentBPM, maxHR: store.profile.maxHR) : 1
    }
    private var currentStrain: Double {
        let hrs = samples.map { $0.bpm }
        return WhoopMetricsEngine.computeStrain(heartRates: hrs, maxHR: store.profile.maxHR, minutesPerSample: 1.0 / 6.0)
    }

    var body: some View {
        ZStack {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            LinearGradient(
                colors: [WhoopTheme.color(for: currentZone).opacity(isRunning ? 0.25 : 0.08), WhoopTheme.bgPrimary],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                HStack {
                    Button {
                        stopSession(save: false)
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(WhoopTheme.textPrimary)
                            .padding(10)
                            .background(WhoopTheme.bgCard)
                            .clipShape(Circle())
                    }
                    Spacer()
                    Text("STRAIN COACH")
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 13)
                    Spacer()
                    Color.clear.frame(width: 36, height: 36)
                }

                if !isRunning {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(WorkoutActivityType.allCases) { type in
                                Button {
                                    selectedActivity = type
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: type.sfSymbol)
                                        Text(type.rawValue)
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundColor(selectedActivity == type ? WhoopTheme.bgPrimary : WhoopTheme.textSecondary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(selectedActivity == type ? WhoopTheme.strainBlue : WhoopTheme.bgCard)
                                    .clipShape(Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                } else {
                    Text(selectedActivity.rawValue.uppercased())
                        .whoopHeader(color: WhoopTheme.strainBlue, size: 12)
                }

                Spacer()

                VStack(spacing: 8) {
                    Text("HEART RATE")
                        .whoopHeader()
                    Text(currentBPM > 0 ? "\(currentBPM)" : "--")
                        .font(.system(size: currentBPM > 0 ? 86 : 64, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(currentBPM > 0 ? WhoopTheme.textPrimary : WhoopTheme.textMuted)
                    Text(currentBPM > 0 ? "ZONE \(currentZone)" : "WAITING FOR HR")
                        .whoopHeader(color: currentBPM > 0 ? WhoopTheme.color(for: currentZone) : WhoopTheme.textMuted, size: 13)
                }

                // Zone 1–5 live strip
                HStack(spacing: 4) {
                    ForEach(1...5, id: \.self) { z in
                        let active = currentBPM > 0 && z == currentZone
                        RoundedRectangle(cornerRadius: 4)
                            .fill(WhoopTheme.color(for: z).opacity(active ? 1.0 : 0.25))
                            .frame(height: active ? 14 : 8)
                            .animation(.easeInOut(duration: 0.25), value: currentZone)
                    }
                }
                .padding(.horizontal, 8)

                HStack(spacing: 12) {
                    liveStat("ELAPSED", formatTimer(elapsedSeconds), WhoopTheme.textPrimary)
                    liveStat("STRAIN", String(format: "%.1f", currentStrain), WhoopTheme.strainBlue)
                    liveStat("AVG BPM", averageBPMText, WhoopTheme.textPrimary)
                }

                Spacer()

                if !isRunning {
                    Button {
                        startSession()
                    } label: {
                        Text("START \(selectedActivity.rawValue.uppercased())")
                            .whoopHeader(color: WhoopTheme.bgPrimary, size: 13)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(WhoopTheme.recoveryGreen)
                            .clipShape(Capsule())
                    }
                } else {
                    Button {
                        stopSession(save: true)
                        dismiss()
                    } label: {
                        Text("END & SAVE ACTIVITY")
                            .whoopHeader(color: WhoopTheme.textPrimary, size: 13)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(WhoopTheme.recoveryRed)
                            .clipShape(Capsule())
                    }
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

    private func liveStat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .whoopHeader(size: 9)
            Text(value)
                .whoopMetric(size: 22, color: color)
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
        let avg = hrs.isEmpty ? 0 : (hrs.reduce(0, +) / hrs.count)
        let maxV = hrs.max() ?? 0
        let mins = max(1, elapsedSeconds / 60)
        let estCalories = max(12, Int(Double(mins) * (avg > 0 ? Double(avg) * 0.065 : 6.5)))
        let workout = WorkoutSession(
            title: selectedActivity.rawValue,
            activityType: selectedActivity,
            startDate: startDate,
            endDate: Date(),
            avgHR: avg,
            maxHR: maxV,
            strain: currentStrain,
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
