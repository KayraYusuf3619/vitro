import SwiftUI

struct ProfileSheetView: View {
    @ObservedObject var store: LocalHealthStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft: UserProfile = UserProfile()
    @State private var showClearConfirm = false

    private var ageEstimatedMaxHR: Int {
        max(130, min(225, 220 - draft.age))
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        athleteIdentityCard

                        bodyMetricsCard

                        calibrationCard

                        storageCard

                        Spacer(minLength: 28)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
            }
        }
        .onAppear {
            draft = store.profile
        }
        .confirmationDialog("Delete all locally stored VITRO history?", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("Delete Everything", role: .destructive) {
                store.clearAllData()
            }
        }
    }

    // MARK: - Top Bar

    private var headerBar: some View {
        HStack {
            Button {
                WhoopTheme.hapticLight()
                dismiss()
            } label: {
                Text("CANCEL")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.3)
                    .foregroundColor(WhoopTheme.textSecondary)
            }
            .buttonStyle(.plain)

            Spacer()

            Text("ATHLETE PROFILE")
                .whoopHeader(color: WhoopTheme.textPrimary, size: 12)

            Spacer()

            Button {
                WhoopTheme.hapticLight()
                store.updateProfile(draft)
                dismiss()
            } label: {
                Text("SAVE")
                    .font(.system(size: 10.5, weight: .heavy))
                    .tracking(1.3)
                    .foregroundColor(WhoopTheme.bgPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6.5)
                    .background(WhoopTheme.recoveryGreen)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Hero Identity Card

    private var athleteIdentityCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(WhoopTheme.bgElevated)
                        .frame(width: 54, height: 54)
                        .overlay(
                            Circle()
                                .stroke(WhoopTheme.color(for: store.currentSummary.recoveryZone), lineWidth: 2)
                        )
                    Text(String((draft.name.isEmpty ? "A" : draft.name).prefix(1)).uppercased())
                        .font(.system(size: 22, weight: .heavy).width(.condensed))
                        .foregroundColor(WhoopTheme.textPrimary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("ATHLETE HANDLE")
                        .whoopHeader(color: WhoopTheme.textMuted, size: 9)
                    TextField("Athlete", text: $draft.name)
                        .font(.system(size: 19, weight: .heavy))
                        .foregroundColor(WhoopTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(WhoopTheme.bgElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            Divider().overlay(WhoopTheme.divider)

            // Segmented Sex Selector
            HStack(spacing: 8) {
                sexPill(title: "MALE", selected: draft.isMale) { draft.isMale = true }
                sexPill(title: "FEMALE", selected: !draft.isMale) { draft.isMale = false }
            }
        }
        .whoopCard()
    }

    private func sexPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            WhoopTheme.hapticLight()
            action()
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: .heavy))
                .tracking(1.3)
                .foregroundColor(selected ? WhoopTheme.bgPrimary : WhoopTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8.5)
                .background(selected ? WhoopTheme.textPrimary : WhoopTheme.bgElevated)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Body Metrics Custom Steppers

    private var bodyMetricsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("PHYSIOLOGY")
                .whoopHeader()
                .padding(.bottom, 8)

            metricStepperRow(
                label: "AGE",
                valueText: "\(draft.age) yrs",
                onDecrement: { if draft.age > 12 { draft.age -= 1 } },
                onIncrement: { if draft.age < 100 { draft.age += 1 } }
            )

            Divider().overlay(WhoopTheme.divider)

            metricStepperRow(
                label: "HEIGHT",
                valueText: "\(draft.heightCm) cm",
                onDecrement: { if draft.heightCm > 120 { draft.heightCm -= 1 } },
                onIncrement: { if draft.heightCm < 230 { draft.heightCm += 1 } }
            )

            Divider().overlay(WhoopTheme.divider)

            metricStepperRow(
                label: "WEIGHT",
                valueText: "\(draft.weightKg) kg",
                onDecrement: { if draft.weightKg > 30 { draft.weightKg -= 1 } },
                onIncrement: { if draft.weightKg < 200 { draft.weightKg += 1 } }
            )
        }
        .whoopCard()
    }

    // MARK: - Zones & Sleep Need Calibration

    private var calibrationCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("GOALS & ZONE CALIBRATION")
                    .whoopHeader()
                Spacer()
                if draft.maxHR != ageEstimatedMaxHR {
                    Button {
                        WhoopTheme.hapticLight()
                        draft.maxHR = ageEstimatedMaxHR
                    } label: {
                        Text("AUTO (\(ageEstimatedMaxHR) BPM)")
                            .font(.system(size: 9, weight: .heavy).width(.condensed))
                            .tracking(0.9)
                            .foregroundColor(WhoopTheme.recoveryGreen)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(WhoopTheme.recoveryGreen.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 8)

            metricStepperRow(
                label: "MAX HEART RATE",
                valueText: "\(draft.maxHR) bpm",
                accent: WhoopTheme.strainBlue,
                onDecrement: { if draft.maxHR > 130 { draft.maxHR -= 1 } },
                onIncrement: { if draft.maxHR < 225 { draft.maxHR += 1 } }
            )

            Divider().overlay(WhoopTheme.divider)

            metricStepperRow(
                label: "SLEEP NEED BASELINE",
                valueText: "\(draft.baseSleepNeedMinutes / 60)h \(String(format: "%02d", draft.baseSleepNeedMinutes % 60))m",
                accent: WhoopTheme.sleepBlue,
                onDecrement: { if draft.baseSleepNeedMinutes > 300 { draft.baseSleepNeedMinutes -= 15 } },
                onIncrement: { if draft.baseSleepNeedMinutes < 660 { draft.baseSleepNeedMinutes += 15 } }
            )

            Divider().overlay(WhoopTheme.divider)

            metricStepperRow(
                label: "DAILY STEP GOAL",
                valueText: "\(draft.stepGoal)",
                accent: WhoopTheme.recoveryGreen,
                onDecrement: { if draft.stepGoal > 2000 { draft.stepGoal -= 500 } },
                onIncrement: { if draft.stepGoal < 30000 { draft.stepGoal += 500 } }
            )
        }
        .whoopCard()
    }

    private func metricStepperRow(
        label: String,
        valueText: String,
        accent: Color = WhoopTheme.textPrimary,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .whoopHeader(color: WhoopTheme.textSecondary, size: 10)

            Spacer()

            Text(valueText)
                .whoopMetric(size: 20, weight: .heavy, color: accent)
                .frame(minWidth: 74, alignment: .trailing)

            HStack(spacing: 6) {
                stepperCircleButton(symbol: "minus", action: onDecrement)
                stepperCircleButton(symbol: "plus", action: onIncrement)
            }
        }
        .padding(.vertical, 10)
    }

    private func stepperCircleButton(symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            WhoopTheme.hapticLight()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(WhoopTheme.textPrimary)
                .frame(width: 30, height: 30)
                .background(WhoopTheme.bgElevated)
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                )
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Storage & Demo Data

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("LOCAL STORAGE")
                .whoopHeader()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Preview / Demo Telemetry")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(WhoopTheme.textPrimary)
                    Text("Populate 14-day sample baseline when testing offline")
                        .font(.system(size: 10.5))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.isDemoMode },
                    set: { store.setDemoMode($0) }
                ))
                .labelsHidden()
                .tint(WhoopTheme.recoveryGreen)
            }

            Divider().overlay(WhoopTheme.divider)

            Button {
                WhoopTheme.hapticLight()
                showClearConfirm = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("CLEAR ALL LOCAL HISTORY")
                        .font(.system(size: 10.5, weight: .heavy))
                        .tracking(1.3)
                }
                .foregroundColor(WhoopTheme.recoveryRed)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(WhoopTheme.recoveryRed.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(WhoopTheme.recoveryRed.opacity(0.28), lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .whoopCard()
    }
}
