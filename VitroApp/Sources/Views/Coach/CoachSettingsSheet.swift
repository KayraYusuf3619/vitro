import SwiftUI

struct CoachSettingsSheet: View {
    @ObservedObject var coach: AICoachService
    @Environment(\.dismiss) private var dismiss

    @State private var selectedProvider: AIProvider = .gemini
    @State private var apiKeyInput: String = ""
    @State private var modelInput: String = ""
    @State private var customURLInput: String = ""
    @State private var revealKey: Bool = false
    @State private var isTesting: Bool = false
    @State private var testStatus: String?
    @State private var testSucceeded: Bool = false

    var body: some View {
        ZStack {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text("VITRO COACH SETTINGS")
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 12)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Text("DONE")
                            .font(.system(size: 10.5, weight: .heavy))
                            .tracking(1.3)
                            .foregroundColor(WhoopTheme.bgPrimary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .background(WhoopTheme.textPrimary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        providerCard
                        credentialsCard
                        actionsCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
        }
        .onAppear {
            selectedProvider = coach.provider
            modelInput = coach.modelName
            customURLInput = coach.customBaseURL
            apiKeyInput = coach.currentAPIKey() ?? ""
        }
    }

    private var providerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AI PROVIDER")
                .whoopHeader()

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(AIProvider.allCases) { p in
                    let active = selectedProvider == p
                    Button {
                        WhoopTheme.hapticLight()
                        selectedProvider = p
                        modelInput = p.defaultModel
                        if p != .custom {
                            customURLInput = p.defaultBaseURL
                        }
                    } label: {
                        HStack {
                            Text(p.displayName)
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(active ? WhoopTheme.bgPrimary : WhoopTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            if active {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(WhoopTheme.bgPrimary)
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 10)
                        .background(active ? WhoopTheme.recoveryGreen : WhoopTheme.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .whoopCard()
    }

    private var credentialsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("KEYCHAIN API KEY & MODEL")
                .whoopHeader()

            VStack(alignment: .leading, spacing: 5) {
                Text("API KEY")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.0)
                    .foregroundColor(WhoopTheme.textMuted)
                HStack {
                    Group {
                        if revealKey {
                            TextField(selectedProvider.apiKeyPlaceholder, text: $apiKeyInput)
                        } else {
                            SecureField(selectedProvider.apiKeyPlaceholder, text: $apiKeyInput)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(WhoopTheme.textPrimary)
                    .onChange(of: apiKeyInput) { val in
                        if let detected = AICoachService.detectProvider(forKey: val) {
                            selectedProvider = detected
                            modelInput = detected.defaultModel
                        }
                    }

                    Button {
                        revealKey.toggle()
                    } label: {
                        Image(systemName: revealKey ? "eye.slash" : "eye")
                            .font(.system(size: 12))
                            .foregroundColor(WhoopTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(11)
                .background(WhoopTheme.bgElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("MODEL ID")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.0)
                    .foregroundColor(WhoopTheme.textMuted)
                TextField(selectedProvider.defaultModel, text: $modelInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(WhoopTheme.textPrimary)
                    .padding(11)
                    .background(WhoopTheme.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(selectedProvider.recommendedModels, id: \.self) { m in
                            Button {
                                modelInput = m
                            } label: {
                                Text(m)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(modelInput == m ? WhoopTheme.recoveryGreen : WhoopTheme.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(WhoopTheme.bgElevated)
                                    .overlay(Capsule().stroke(modelInput == m ? WhoopTheme.recoveryGreen.opacity(0.5) : Color.white.opacity(0.06), lineWidth: 0.8))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if selectedProvider == .custom {
                VStack(alignment: .leading, spacing: 5) {
                    Text("CUSTOM ENDPOINT URL")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.0)
                        .foregroundColor(WhoopTheme.textMuted)
                    TextField("https://.../v1/chat/completions", text: $customURLInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundColor(WhoopTheme.textPrimary)
                        .padding(11)
                        .background(WhoopTheme.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            Text("Stored solely inside iOS Keychain. Band MAC address and hardware serial numbers are stripped from every prompt.")
                .font(.system(size: 10.5))
                .foregroundColor(WhoopTheme.textMuted)
        }
        .whoopCard()
    }

    private var actionsCard: some View {
        VStack(spacing: 10) {
            if let status = testStatus {
                HStack(spacing: 8) {
                    Image(systemName: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(testSucceeded ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryRed)
                    Text(status)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(testSucceeded ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryRed)
                    Spacer()
                }
                .padding(10)
                .background((testSucceeded ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryRed).opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Button {
                WhoopTheme.hapticLight()
                coach.saveConfiguration(
                    provider: selectedProvider,
                    apiKey: apiKeyInput,
                    model: modelInput,
                    customURL: customURLInput
                )
                isTesting = true
                testStatus = nil
                Task {
                    let res = await coach.testConnection()
                    isTesting = false
                    switch res {
                    case .success(let msg):
                        testSucceeded = true
                        testStatus = msg
                    case .failure(let err):
                        testSucceeded = false
                        testStatus = err.localizedDescription
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if isTesting { ProgressView().tint(WhoopTheme.bgPrimary).scaleEffect(0.85) }
                    Text(isTesting ? "TESTING..." : "SAVE & TEST CONNECTION")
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
            .disabled(isTesting)

            if coach.hasAPIKey {
                Button(role: .destructive) {
                    WhoopTheme.hapticLight()
                    coach.clearAPIKey()
                    apiKeyInput = ""
                    testStatus = "API key removed from Keychain."
                    testSucceeded = true
                } label: {
                    Text("REMOVE API KEY")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.2)
                        .foregroundColor(WhoopTheme.recoveryRed)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .whoopCard()
    }
}
