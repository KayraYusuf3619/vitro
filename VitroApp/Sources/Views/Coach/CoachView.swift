import SwiftUI
import UIKit

struct CoachView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    @ObservedObject var coach: AICoachService
    @Binding var pendingPrompt: String?
    let onOpenDevice: () -> Void
    let onOpenECG: () -> Void
    let onOpenBodyComposition: () -> Void

    @State private var draftMessage: String = ""
    @State private var onboardingKey: String = ""
    @State private var onboardingProvider: AIProvider = .gemini
    @State private var onboardingTesting: Bool = false
    @State private var onboardingFeedback: String?
    @State private var showSettings: Bool = false
    @FocusState private var inputFocused: Bool

    private let quickPrompts: [String] = [
        "Recommend a workout based on today's metrics",
        "Interpret my latest ECG and HRV results",
        "What time should I go to sleep tonight?",
        "Analyze my body composition & recovery trend"
    ]

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            LinearGradient(
                colors: [WhoopTheme.recoveryGreen.opacity(0.11), WhoopTheme.bgPrimary.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 220)
            .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)

                contextStrip
                    .padding(.bottom, 8)

                if !coach.hasAPIKey {
                    ScrollView(showsIndicators: false) {
                        onboardingCard
                            .padding(.horizontal, 16)
                            .padding(.top, 6)
                        Spacer(minLength: 110)
                    }
                } else {
                    chatArea
                    composerBar
                }
            }

            // Status-bar fade scrim matching all other tabs
            LinearGradient(
                colors: [WhoopTheme.bgPrimary, WhoopTheme.bgPrimary.opacity(0.82), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 56)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
        .sheet(isPresented: $showSettings) {
            CoachSettingsSheet(coach: coach)
        }
        .onAppear {
            consumePendingPrompt()
        }
        .onChange(of: pendingPrompt) { _ in
            consumePendingPrompt()
        }
    }

    private func consumePendingPrompt() {
        guard let p = pendingPrompt, !p.isEmpty else { return }
        pendingPrompt = nil
        if coach.hasAPIKey {
            Task {
                await coach.sendMessage(p, store: store)
            }
        } else {
            draftMessage = p
        }
    }

    // MARK: - Top Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(WhoopTheme.recoveryGreen)
                Text("VITRO COACH")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 12.5)
            }

            Spacer()

            Button {
                WhoopTheme.hapticLight()
                showSettings = true
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(coach.hasAPIKey ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryYellow)
                        .frame(width: 5.5, height: 5.5)
                    Text(coach.hasAPIKey ? coach.provider.shortName : "SETUP KEY")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(1.0)
                        .foregroundColor(WhoopTheme.textPrimary)
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(WhoopTheme.bgElevated)
                .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 0.75))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            if !coach.messages.isEmpty {
                Button {
                    WhoopTheme.hapticLight()
                    coach.clearHistory()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(WhoopTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(WhoopTheme.bgElevated)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }

            BandStatusPill(ble: ble, store: store, action: onOpenDevice)
        }
    }

    // MARK: - Live Biometrics Context Strip

    private var contextStrip: some View {
        let day = store.currentSummary
        let ecgText = store.ecgRecordings.first.map { "\($0.averageBPM) BPM" } ?? "READY"
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                contextChip(label: "REC", value: "\(day.recoveryScore)%", color: WhoopTheme.color(for: day.recoveryZone))
                contextChip(label: "STRAIN", value: String(format: "%.1f", day.dayStrain), color: WhoopTheme.strainBlue)
                contextChip(label: "HRV", value: day.hrvMs > 0 ? "\(day.hrvMs) ms" : "—", color: WhoopTheme.recoveryGreen)
                contextChip(label: "RHR", value: day.restingHR > 0 ? "\(day.restingHR)" : "—", color: WhoopTheme.recoveryRed)
                Button(action: onOpenECG) {
                    contextChip(label: "ECG", value: ecgText, color: WhoopTheme.stressCyan)
                }
                .buttonStyle(.plain)
                if let bia = store.bodyCompositions.first {
                    Button(action: onOpenBodyComposition) {
                        contextChip(label: "BODY FAT", value: String(format: "%.1f%%", bia.bodyFatPercent), color: WhoopTheme.recoveryYellow)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func contextChip(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(1.0)
                .foregroundColor(WhoopTheme.textMuted)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold).width(.condensed))
                .monospacedDigit()
                .foregroundColor(color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(WhoopTheme.bgCard)
        .overlay(
            Capsule()
                .stroke(color.opacity(0.25), lineWidth: 0.75)
        )
        .clipShape(Capsule())
    }

    // MARK: - 1-Step BYOK Onboarding

    private var onboardingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(WhoopTheme.recoveryGreen.opacity(0.14))
                        .frame(width: 40, height: 40)
                    Image(systemName: "sparkles")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(WhoopTheme.recoveryGreen)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("PERSONAL AI COACH")
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 12)
                    Text("Enter your own API key for personalized coaching powered by your biometrics.")
                        .font(.system(size: 12))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
            }

            // Provider preset chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(AIProvider.allCases.filter { $0 != .custom }) { p in
                        let selected = onboardingProvider == p
                        Button {
                            WhoopTheme.hapticLight()
                            onboardingProvider = p
                        } label: {
                            Text(p.shortName)
                                .font(.system(size: 9.5, weight: .heavy))
                                .tracking(1.1)
                                .foregroundColor(selected ? WhoopTheme.bgPrimary : WhoopTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(selected ? WhoopTheme.recoveryGreen : WhoopTheme.bgElevated)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("\(onboardingProvider.displayName.uppercased()) API KEY")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.1)
                    .foregroundColor(WhoopTheme.textMuted)

                SecureField(onboardingProvider.apiKeyPlaceholder, text: $onboardingKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 13.5, design: .monospaced))
                    .foregroundColor(WhoopTheme.textPrimary)
                    .padding(12)
                    .background(WhoopTheme.bgElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onChange(of: onboardingKey) { newVal in
                        if let detected = AICoachService.detectProvider(forKey: newVal) {
                            onboardingProvider = detected
                        }
                    }
            }

            if let fb = onboardingFeedback {
                Text(fb)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(fb.contains("OK") ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryRed)
            }

            Button {
                WhoopTheme.hapticLight()
                let clean = onboardingKey.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else {
                    onboardingFeedback = "Please paste an API key first."
                    return
                }
                onboardingTesting = true
                onboardingFeedback = nil
                coach.saveConfiguration(
                    provider: onboardingProvider,
                    apiKey: clean,
                    model: onboardingProvider.defaultModel,
                    customURL: onboardingProvider.defaultBaseURL
                )
                Task {
                    let res = await coach.testConnection()
                    onboardingTesting = false
                    switch res {
                    case .success(let msg):
                        onboardingFeedback = msg
                    case .failure(let err):
                        onboardingFeedback = err.localizedDescription
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if onboardingTesting {
                        ProgressView().tint(WhoopTheme.bgPrimary).scaleEffect(0.85)
                    } else {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 12.5, weight: .bold))
                    }
                    Text(onboardingTesting ? "TESTING CONNECTION..." : "TEST & ACTIVATE COACH")
                        .font(.system(size: 11, weight: .heavy))
                        .tracking(1.3)
                }
                .foregroundColor(WhoopTheme.bgPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(WhoopTheme.recoveryGreen)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(onboardingTesting)

            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 12))
                    .foregroundColor(WhoopTheme.recoveryGreen)
                Text("Your key is encrypted inside iOS Keychain. Band MAC address and serial numbers are never sent.")
                    .font(.system(size: 10.5))
                    .foregroundColor(WhoopTheme.textMuted)
            }
        }
        .whoopCard(cornerRadius: 18, padding: 16, accent: WhoopTheme.recoveryGreen)
    }

    // MARK: - Chat Timeline

    private var chatArea: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    if coach.messages.isEmpty {
                        welcomePromptsCard
                    } else {
                        ForEach(coach.messages) { msg in
                            messageBubble(msg)
                                .id(msg.id)
                        }
                    }

                    if coach.isSending {
                        typingIndicator
                            .id("typing")
                    }

                    if let err = coach.lastError {
                        Text(err)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(WhoopTheme.recoveryRed)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(WhoopTheme.recoveryRed.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    Spacer(minLength: 10)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
            }
            .onChange(of: coach.messages.count) { _ in
                if let last = coach.messages.last {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            .onChange(of: coach.isSending) { sending in
                if sending {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("typing", anchor: .bottom)
                    }
                }
            }
        }
    }

    private var welcomePromptsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("WHAT WOULD YOU LIKE TO ANALYZE?")
                .whoopHeader(color: WhoopTheme.textSecondary, size: 10)

            Text("Vitro Coach uses your Recovery, HRV, Sleep, Stress, ECG, and Body Composition metrics to deliver actionable guidance.")
                .font(.system(size: 12.5))
                .foregroundColor(WhoopTheme.textSecondary)

            ForEach(quickPrompts, id: \.self) { prompt in
                Button {
                    WhoopTheme.hapticLight()
                    Task {
                        await coach.sendMessage(prompt, store: store)
                    }
                } label: {
                    HStack {
                        Text(prompt)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(WhoopTheme.textPrimary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(WhoopTheme.recoveryGreen)
                    }
                    .padding(12)
                    .background(WhoopTheme.bgCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.07), lineWidth: 0.75)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }

    private func messageBubble(_ msg: CoachMessage) -> some View {
        let isUser = msg.role == .user
        return HStack {
            if isUser { Spacer(minLength: 42) }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                Text(msg.content)
                    .font(.system(size: 13.5))
                    .foregroundColor(isUser ? WhoopTheme.bgPrimary : WhoopTheme.textPrimary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(isUser ? WhoopTheme.recoveryGreen : WhoopTheme.bgCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(isUser ? Color.clear : Color.white.opacity(0.07), lineWidth: 0.75)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                HStack(spacing: 8) {
                    Text(msg.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(WhoopTheme.textMuted)
                    if !isUser {
                        Button {
                            UIPasteboard.general.string = msg.content
                            WhoopTheme.hapticLight()
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9.5))
                                .foregroundColor(WhoopTheme.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !isUser { Spacer(minLength: 30) }
        }
    }

    private var typingIndicator: some View {
        HStack(spacing: 6) {
            ProgressView().tint(WhoopTheme.recoveryGreen).scaleEffect(0.75)
            Text("ANALYZING BIOMETRICS...")
                .font(.system(size: 9.5, weight: .heavy))
                .tracking(1.1)
                .foregroundColor(WhoopTheme.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(WhoopTheme.bgCard)
        .clipShape(Capsule())
    }

    // MARK: - Message Composer (above Obsidian Dock)

    private var composerBar: some View {
        HStack(spacing: 8) {
            TextField("Ask anything about your metrics...", text: $draftMessage, axis: .vertical)
                .lineLimit(1...3)
                .focused($inputFocused)
                .font(.system(size: 13.5))
                .foregroundColor(WhoopTheme.textPrimary)
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(WhoopTheme.bgElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.09), lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Button {
                let text = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, !coach.isSending else { return }
                WhoopTheme.hapticLight()
                draftMessage = ""
                inputFocused = false
                Task {
                    await coach.sendMessage(text, store: store)
                }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .black))
                    .foregroundColor(WhoopTheme.bgPrimary)
                    .frame(width: 38, height: 38)
                    .background(draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || coach.isSending ? WhoopTheme.textMuted.opacity(0.45) : WhoopTheme.recoveryGreen)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(coach.isSending)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 76)
        .background(
            LinearGradient(
                colors: [WhoopTheme.bgPrimary.opacity(0.0), WhoopTheme.bgPrimary.opacity(0.95), WhoopTheme.bgPrimary],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}
