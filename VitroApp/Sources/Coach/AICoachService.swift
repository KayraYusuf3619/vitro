import Foundation
import Combine

/// Opt-in BYOK AI Personal Coach ("VITRO COACH").
/// This is the ONLY file in the entire codebase permitted to perform network requests via URLSession,
/// and it ONLY connects to the AI provider explicitly configured by the user when they press Send.
@MainActor
final class AICoachService: ObservableObject {
    @Published var provider: AIProvider = .gemini
    @Published var modelName: String = AIProvider.gemini.defaultModel
    @Published var customBaseURL: String = AIProvider.custom.defaultBaseURL
    @Published var messages: [CoachMessage] = []
    @Published var isSending: Bool = false
    @Published var lastError: String? = nil
    @Published var hasAPIKey: Bool = false

    private let keychainAccount = "vitro_coach_api_key"
    private let providerKey = "vitro.coach.provider"
    private let modelKey = "vitro.coach.model"
    private let customURLKey = "vitro.coach.customURL"
    private let chatFileURL: URL
    private let defaults = UserDefaults.standard

    enum CoachError: LocalizedError {
        case missingAPIKey
        case invalidURL
        case badHTTPStatus(Int, String)
        case emptyResponse

        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                return "Please enter an API key first."
            case .invalidURL:
                return "Invalid API endpoint URL."
            case .badHTTPStatus(let code, let body):
                let short = body.prefix(180)
                return "API error (\(code)): \(short)"
            case .emptyResponse:
                return "The model returned an empty response."
            }
        }
    }

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.chatFileURL = docs.appendingPathComponent("vitro_coach_chat.json")

        if let raw = defaults.string(forKey: providerKey), let p = AIProvider(rawValue: raw) {
            self.provider = p
        }
        if let m = defaults.string(forKey: modelKey), !m.isEmpty {
            // Auto-migrate deprecated Gemini models to gemini-3.5-flash-lite
            if self.provider == .gemini && (m == "gemini-2.5-flash" || m == "gemini-2.0-flash" || m == "gemini-1.5-flash") {
                self.modelName = AIProvider.gemini.defaultModel
                defaults.set(self.modelName, forKey: modelKey)
            } else {
                self.modelName = m
            }
        } else {
            self.modelName = provider.defaultModel
        }
        if let u = defaults.string(forKey: customURLKey), !u.isEmpty {
            self.customBaseURL = u
        }
        self.hasAPIKey = KeychainHelper.read(account: keychainAccount) != nil
        loadChat()
    }

    // MARK: - Provider Auto-Detection

    static func detectProvider(forKey key: String) -> AIProvider? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("AIza") { return .gemini }
        if trimmed.hasPrefix("sk-ant-") { return .anthropic }
        if trimmed.hasPrefix("gsk_") { return .groq }
        if trimmed.hasPrefix("sk-or-") { return .openrouter }
        if trimmed.hasPrefix("sk-") { return .openai }
        return nil
    }

    func currentAPIKey() -> String? {
        KeychainHelper.read(account: keychainAccount)
    }

    func saveConfiguration(provider: AIProvider, apiKey: String, model: String, customURL: String) {
        self.provider = provider
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.modelName = cleanModel.isEmpty ? provider.defaultModel : cleanModel
        let cleanURL = customURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customBaseURL = cleanURL.isEmpty ? provider.defaultBaseURL : cleanURL

        defaults.set(provider.rawValue, forKey: providerKey)
        defaults.set(self.modelName, forKey: modelKey)
        defaults.set(self.customBaseURL, forKey: customURLKey)

        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanKey.isEmpty {
            hasAPIKey = KeychainHelper.save(key: cleanKey, account: keychainAccount)
        }
        lastError = nil
    }

    func clearAPIKey() {
        KeychainHelper.delete(account: keychainAccount)
        hasAPIKey = false
        lastError = nil
    }

    func clearHistory() {
        messages.removeAll()
        try? FileManager.default.removeItem(at: chatFileURL)
        lastError = nil
    }

    // MARK: - Anonymized Physiology Context Builder

    /// Builds a concise physiological summary grounded in the user's on-device metrics.
    /// STRICT PRIVACY: Never includes device MAC address, hardware serial, or deviceNumber.
    static func buildPhysiologyContext(store: LocalHealthStore) -> String {
        let profile = store.profile
        let today = store.currentSummary
        let history = store.sortedSummaries
        let recent7 = Array(history.suffix(7))

        let avgHRV = recent7.map(\.hrvMs).filter { $0 > 0 }
        let avgRHR = recent7.map(\.restingHR).filter { $0 > 0 }
        let avgStrain = recent7.map(\.dayStrain).filter { $0 > 0 }
        let stress = WhoopMetricsEngine.computeStressMonitor(for: today, liveBPM: nil)

        var lines: [String] = []
        lines.append("ATHLETE PROFILE:")
        lines.append("- Age: \(profile.age), Sex: \(profile.isMale ? "Male" : "Female"), Height: \(profile.heightCm) cm, Weight: \(profile.weightKg) kg, Max HR: \(profile.maxHR) bpm, Base Sleep Need: \(profile.baseSleepNeedMinutes) min, Step Goal: \(profile.stepGoal)")

        lines.append("\nSELECTED DAY (\(today.dateKey)):")
        lines.append("- Recovery: \(today.recoveryScore)% (\(today.recoveryZone.rawValue.uppercased()))")
        lines.append("- Day Strain: \(String(format: "%.1f", today.dayStrain)) / 21.0 (Optimal target: \(String(format: "%.1f-%.1f", today.optimalStrainLow, today.optimalStrainHigh)))")
        lines.append("- HRV: \(today.hrvMs) ms, Resting HR: \(today.restingHR) bpm, SpO2: \(String(format: "%.1f", today.avgSpO2))%")
        if let temp = today.skinTempC {
            lines.append("- Skin Temp: \(String(format: "%.1f", temp)) C")
        }
        lines.append("- Stress Monitor: \(String(format: "%.1f", stress.score)) / 3.0 (\(stress.level))")
        lines.append("- Steps: \(today.steps), Distance: \(today.distanceMeters) m, Calories: \(today.calories) kcal")

        if let sleep = today.sleepSession {
            lines.append("- Sleep: \(sleep.totalSleepMinutes) min asleep (\(sleep.sleepPerformancePercent)% of \(sleep.sleepNeedMinutes) min need), Efficiency \(sleep.efficiencyPercent)%, Deep \(sleep.deepMinutes)m, REM \(sleep.remMinutes)m, Light \(sleep.lightMinutes)m, Awake \(sleep.awakeMinutes)m")
        } else {
            lines.append("- Sleep: Not yet recorded for this day")
        }

        if !today.workouts.isEmpty {
            let wList = today.workouts.map { "\($0.title) (\($0.durationMinutes)m, avg \($0.avgHR) bpm, strain \(String(format: "%.1f", $0.strain)))" }.joined(separator: "; ")
            lines.append("- Workouts: \(wList)")
        }

        if !today.journal.tags.isEmpty || !today.journal.notes.isEmpty {
            let tags = today.journal.tags.map(\.rawValue).joined(separator: ", ")
            lines.append("- Journal tags: \(tags.isEmpty ? "none" : tags). Notes: \(today.journal.notes)")
        }

        lines.append("\n7-DAY AVERAGES:")
        if !avgHRV.isEmpty { lines.append("- Avg HRV: \(avgHRV.reduce(0, +) / avgHRV.count) ms") }
        if !avgRHR.isEmpty { lines.append("- Avg RHR: \(avgRHR.reduce(0, +) / avgRHR.count) bpm") }
        if !avgStrain.isEmpty { lines.append("- Avg Strain: \(String(format: "%.1f", avgStrain.reduce(0, +) / Double(avgStrain.count)))") }

        let activeAlarms = store.alarms.filter(\.isEnabled)
        if !activeAlarms.isEmpty {
            let alarmSummary = activeAlarms.map { "\($0.timeString) (\($0.repeatSummary), \($0.label))" }.joined(separator: "; ")
            lines.append("\nACTIVE WAKE ALARMS: \(alarmSummary)")
        }

        let recentECGs = Array(store.ecgRecordings.prefix(3))
        if !recentECGs.isEmpty {
            lines.append("\nRECENT ECG RECORDINGS (Non-medical wellness screening):")
            for rec in recentECGs {
                let df = ISO8601DateFormatter()
                lines.append("- \(df.string(from: rec.timestamp)): \(rec.classification.rawValue), \(rec.averageBPM) BPM, \(rec.durationSeconds)s, HRV: \(rec.hrvMs.map { "\($0) ms" } ?? "n/a"), QTc: \(rec.qtcMs.map { "\($0) ms" } ?? "n/a"), Resp: \(rec.respiratoryRate.map { "\($0)/min" } ?? "n/a")")
            }
        }

        if let bia = store.bodyCompositions.first {
            let df = ISO8601DateFormatter()
            lines.append("\nLATEST BODY COMPOSITION (Single-channel wrist BIA trend):")
            lines.append("- \(df.string(from: bia.timestamp)): Body Fat \(String(format: "%.1f", bia.bodyFatPercent))% (\(String(format: "%.1f", bia.fatMassKg)) kg), Muscle Mass \(String(format: "%.1f", bia.muscleMassKg)) kg, Lean Mass \(String(format: "%.1f", bia.leanBodyMassKg)) kg, Body Water \(String(format: "%.1f", bia.bodyWaterPercent))%, Bone Mass \(String(format: "%.1f", bia.boneMassKg)) kg, BMI \(String(format: "%.1f", bia.bmi)), BMR \(Int(bia.basalMetabolicRateKcal.rounded())) kcal")
        }

        return lines.joined(separator: "\n")
    }

    private func systemPrompt(store: LocalHealthStore) -> String {
        let context = Self.buildPhysiologyContext(store: store)
        return """
        You are VITRO COACH, an elite sports physiologist and recovery coach inspired by WHOOP Coach.
        Respond concisely, clearly, and actionably in English (unless the user explicitly writes in another language).
        Always reference the athlete's real metrics below when giving training, recovery, sleep, stress, body composition, or alarm advice.
        When discussing ECG or body composition scans, include a brief wellness reminder that wrist sensors do not replace professional medical diagnostics.

        CURRENT ATHLETE DATA:
        \(context)
        """
    }

    // MARK: - Chat & Connection Test

    func testConnection() async -> Result<String, Error> {
        guard let apiKey = currentAPIKey(), !apiKey.isEmpty else {
            return .failure(CoachError.missingAPIKey)
        }
        let start = Date()
        do {
            let testReply = try await performRequest(
                apiKey: apiKey,
                system: "You are a connectivity test assistant. Reply with the single word OK.",
                history: [CoachMessage(role: .user, content: "ping")]
            )
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return .success("\(provider.shortName) • \(modelName) OK (\(ms) ms) — \(testReply.prefix(24))")
        } catch {
            return .failure(error)
        }
    }

    func sendMessage(_ text: String, store: LocalHealthStore) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        guard let apiKey = currentAPIKey(), !apiKey.isEmpty else {
            lastError = CoachError.missingAPIKey.localizedDescription
            return
        }

        let userMsg = CoachMessage(role: .user, content: clean)
        messages.append(userMsg)
        saveChat()
        lastError = nil
        isSending = true

        let historyWindow = Array(messages.suffix(16))
        let system = systemPrompt(store: store)

        do {
            let reply = try await performRequest(apiKey: apiKey, system: system, history: historyWindow)
            messages.append(CoachMessage(role: .assistant, content: reply))
            saveChat()
        } catch {
            lastError = error.localizedDescription
        }
        isSending = false
    }

    // MARK: - Multi-Provider HTTP Adapters

    private func performRequest(apiKey: String, system: String, history: [CoachMessage]) async throws -> String {
        switch provider {
        case .gemini:
            return try await callGemini(apiKey: apiKey, system: system, history: history)
        case .anthropic:
            return try await callAnthropic(apiKey: apiKey, system: system, history: history)
        case .openai, .groq, .openrouter, .custom:
            return try await callOpenAICompatible(apiKey: apiKey, system: system, history: history)
        }
    }

    private func callGemini(apiKey: String, system: String, history: [CoachMessage]) async throws -> String {
        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent"
        guard let url = URL(string: endpoint) else { throw CoachError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 40
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let contents: [[String: Any]] = history.map { msg in
            [
                "role": msg.role == .user ? "user" : "model",
                "parts": [["text": msg.content]]
            ]
        }
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": system]]],
            "contents": contents,
            "generationConfig": ["temperature": 0.65, "maxOutputTokens": 900]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw CoachError.badHTTPStatus(status, String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoachError.emptyResponse
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func callAnthropic(apiKey: String, system: String, history: [CoachMessage]) async throws -> String {
        guard let url = URL(string: provider.defaultBaseURL) else { throw CoachError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 40
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let msgs: [[String: String]] = history.map { msg in
            ["role": msg.role == .user ? "user" : "assistant", "content": msg.content]
        }
        let body: [String: Any] = [
            "model": modelName,
            "max_tokens": 1024,
            "system": system,
            "messages": msgs
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw CoachError.badHTTPStatus(status, String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]],
              let text = content.first?["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoachError.emptyResponse
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func callOpenAICompatible(apiKey: String, system: String, history: [CoachMessage]) async throws -> String {
        let baseStr = (provider == .custom) ? customBaseURL : provider.defaultBaseURL
        guard let url = URL(string: baseStr) else { throw CoachError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 40
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        var msgs: [[String: String]] = [["role": "system", "content": system]]
        for msg in history {
            msgs.append(["role": msg.role == .user ? "user" : "assistant", "content": msg.content])
        }
        let body: [String: Any] = [
            "model": modelName,
            "messages": msgs,
            "temperature": 0.65,
            "max_tokens": 900
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw CoachError.badHTTPStatus(status, String(data: data, encoding: .utf8) ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoachError.emptyResponse
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Local Chat Persistence

    private func saveChat() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(messages) {
            try? data.write(to: chatFileURL, options: .atomic)
        }
    }

    private func loadChat() {
        guard let data = try? Data(contentsOf: chatFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let loaded = try? decoder.decode([CoachMessage].self, from: data) {
            messages = loaded
        }
    }
}
