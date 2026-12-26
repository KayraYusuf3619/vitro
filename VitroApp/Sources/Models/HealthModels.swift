import Foundation

enum RecoveryZone: String, Codable, CaseIterable {
    case green
    case yellow
    case red

    var title: String {
        switch self {
        case .green: return "PRIMED TO PERFORM"
        case .yellow: return "ADEQUATE RECOVERY"
        case .red: return "PRIORITIZE REST"
        }
    }

    var shortLabel: String {
        switch self {
        case .green: return "High"
        case .yellow: return "Moderate"
        case .red: return "Low"
        }
    }
}

enum MetricRangeStatus: String, Codable {
    case withinRange
    case elevated
    case low
}

enum BandPowerMode: String, Codable {
    case normal
    case charging
    case lowPressure
    case fullyCharged
    case unknown
}

struct BandDeviceInfo: Codable, Equatable {
    var name: String = "VITRO"
    var macAddress: String = ""
    var firmwareVersion: String = "—"
    var deviceNumber: Int = 0
    var batteryPercent: Int? = nil
    var batteryLevel: Int? = nil
    var powerMode: BandPowerMode = .unknown
    var isLowVoltage: Bool = false
    var rssi: Int = 0
    var lastSyncDate: Date? = nil
    var autoHRMonitoring: Bool = false
    var autoHRVMonitoring: Bool = false
    var autoSpO2Monitoring: Bool = false
    var autoTempMonitoring: Bool = false
    var wearDetectionEnabled: Bool = false
    var ecgType: Int = 11
    var bodyCompositionType: Int = 1

    init() {}

    private enum CodingKeys: String, CodingKey {
        case name, macAddress, firmwareVersion, deviceNumber
        case batteryPercent, batteryLevel, powerMode, isLowVoltage
        case rssi, lastSyncDate
        case autoHRMonitoring, autoHRVMonitoring, autoSpO2Monitoring, autoTempMonitoring
        case wearDetectionEnabled, ecgType, bodyCompositionType
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "VITRO"
        macAddress = try c.decodeIfPresent(String.self, forKey: .macAddress) ?? ""
        firmwareVersion = try c.decodeIfPresent(String.self, forKey: .firmwareVersion) ?? "—"
        deviceNumber = try c.decodeIfPresent(Int.self, forKey: .deviceNumber) ?? 0
        batteryPercent = try c.decodeIfPresent(Int.self, forKey: .batteryPercent)
        batteryLevel = try c.decodeIfPresent(Int.self, forKey: .batteryLevel)
        powerMode = try c.decodeIfPresent(BandPowerMode.self, forKey: .powerMode) ?? .unknown
        isLowVoltage = try c.decodeIfPresent(Bool.self, forKey: .isLowVoltage) ?? false
        rssi = try c.decodeIfPresent(Int.self, forKey: .rssi) ?? 0
        lastSyncDate = try c.decodeIfPresent(Date.self, forKey: .lastSyncDate)
        autoHRMonitoring = try c.decodeIfPresent(Bool.self, forKey: .autoHRMonitoring) ?? false
        autoHRVMonitoring = try c.decodeIfPresent(Bool.self, forKey: .autoHRVMonitoring) ?? false
        autoSpO2Monitoring = try c.decodeIfPresent(Bool.self, forKey: .autoSpO2Monitoring) ?? false
        autoTempMonitoring = try c.decodeIfPresent(Bool.self, forKey: .autoTempMonitoring) ?? false
        wearDetectionEnabled = try c.decodeIfPresent(Bool.self, forKey: .wearDetectionEnabled) ?? false
        ecgType = try c.decodeIfPresent(Int.self, forKey: .ecgType) ?? 11
        bodyCompositionType = try c.decodeIfPresent(Int.self, forKey: .bodyCompositionType) ?? 1
    }
}

struct HeartRateSample: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var bpm: Int
}

struct SpO2Sample: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date
    var percent: Int
}

struct OriginIntervalRecord: Identifiable, Codable, Equatable {
    var id: String { "\(Int(timestamp.timeIntervalSince1970))" }
    var timestamp: Date
    var heartRates: [Int]
    var avgHeartRate: Int {
        let valid = heartRates.filter { $0 >= 30 && $0 <= 230 }
        guard !valid.isEmpty else { return 0 }
        return valid.reduce(0, +) / valid.count
    }
    var steps: Int
    var movement: Int
    var distanceMeters: Int
    var calories: Int
    var spo2: Int?
    var hrvMs: Int?
    var bodyTempC: Double?
    var surfaceTempC: Double?
    var stress: Int?
    var worn: Bool
}

enum SleepStageType: String, Codable, CaseIterable {
    case awake
    case light
    case deep
    case rem

    var displayName: String {
        switch self {
        case .awake: return "Awake"
        case .light: return "Light"
        case .deep: return "Deep (SWS)"
        case .rem: return "REM"
        }
    }

    var sortOrder: Int {
        switch self {
        case .awake: return 3
        case .rem: return 2
        case .light: return 1
        case .deep: return 0
        }
    }
}

struct SleepStageSegment: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var stage: SleepStageType
    var startDate: Date
    var endDate: Date

    var durationMinutes: Int {
        max(0, Int(endDate.timeIntervalSince(startDate) / 60.0))
    }
}

struct SleepSession: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var bedtime: Date
    var wakeTime: Date
    var awakeMinutes: Int
    var lightMinutes: Int
    var deepMinutes: Int
    var remMinutes: Int
    var qualityScore: Int
    var efficiencyPercent: Int
    var sleepNeedMinutes: Int
    var segments: [SleepStageSegment]

    var totalSleepMinutes: Int {
        lightMinutes + deepMinutes + remMinutes
    }

    var totalInBedMinutes: Int {
        awakeMinutes + totalSleepMinutes
    }

    var restorativeMinutes: Int {
        deepMinutes + remMinutes
    }

    var sleepPerformancePercent: Int {
        guard sleepNeedMinutes > 0 else { return 0 }
        return min(100, max(0, Int((Double(totalSleepMinutes) / Double(sleepNeedMinutes) * 100.0).rounded())))
    }
}

enum WorkoutActivityType: String, Codable, CaseIterable, Identifiable {
    case running = "Running"
    case cycling = "Cycling"
    case strength = "Strength Training"
    case walking = "Walking"
    case hiit = "HIIT"
    case yoga = "Yoga"
    case swimming = "Swimming"
    case functional = "Functional Fitness"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .running: return "figure.run"
        case .cycling: return "figure.outdoor.cycle"
        case .strength: return "dumbbell.fill"
        case .walking: return "figure.walk"
        case .hiit: return "flame.fill"
        case .yoga: return "figure.mind.and.body"
        case .swimming: return "figure.pool.swim"
        case .functional: return "bolt.heart.fill"
        }
    }
}

struct WorkoutSession: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var activityType: WorkoutActivityType
    var startDate: Date
    var endDate: Date
    var avgHR: Int
    var maxHR: Int
    var strain: Double
    var calories: Int
    var hrSamples: [HeartRateSample]

    var durationMinutes: Int {
        max(1, Int(endDate.timeIntervalSince(startDate) / 60.0))
    }
}

enum JournalTag: String, Codable, CaseIterable, Identifiable {
    case caffeine = "Caffeine"
    case alcohol = "Alcohol"
    case lateMeal = "Late Meal"
    case hydrated = "Hydrated"
    case highStress = "High Stress"
    case stretching = "Stretching"
    case magnesium = "Magnesium"
    case coldShower = "Cold Shower"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .caffeine: return "cup.and.saucer.fill"
        case .alcohol: return "wineglass.fill"
        case .lateMeal: return "fork.knife"
        case .hydrated: return "drop.fill"
        case .highStress: return "brain.head.profile"
        case .stretching: return "figure.flexibility"
        case .magnesium: return "pills.fill"
        case .coldShower: return "snowflake"
        }
    }
}

struct JournalEntry: Codable, Equatable {
    var dateKey: String
    var tags: [JournalTag] = []
    var notes: String = ""
}

struct HealthMonitorMetric: Identifiable, Equatable {
    var id: String { title }
    var title: String
    var valueText: String
    var baselineText: String
    var status: MetricRangeStatus
    var sfSymbol: String
    var markerPosition: Double = 0.5
}

struct StressTimelinePoint: Identifiable, Equatable {
    var id: Date { timestamp }
    var timestamp: Date
    var score: Double
}

struct HRZoneBreakdown: Identifiable, Equatable {
    var id: Int { zone }
    var zone: Int
    var label: String
    var rangeText: String
    var minutes: Int
    var fraction: Double
}

struct DailySummary: Identifiable, Codable, Equatable {
    var id: String { dateKey }
    var dateKey: String
    var recoveryScore: Int
    var recoveryZone: RecoveryZone
    var sleepPerformance: Int
    var dayStrain: Double
    var optimalStrainLow: Double
    var optimalStrainHigh: Double
    var restingHR: Int
    var hrvMs: Int
    var avgSpO2: Double
    var skinTempC: Double?
    var steps: Int
    var calories: Int
    var distanceMeters: Int
    var sleepSession: SleepSession?
    var originRecords: [OriginIntervalRecord]
    var workouts: [WorkoutSession]
    var journal: JournalEntry
}

struct UserProfile: Codable, Equatable {
    var name: String = "Athlete"
    var age: Int = 27
    var heightCm: Int = 180
    var weightKg: Int = 78
    var isMale: Bool = true
    var maxHR: Int = 193
    var baseSleepNeedMinutes: Int = 480
    var stepGoal: Int = 10000
    var useMetric: Bool = true
}

enum BLELogDirection: String, Codable {
    case tx = "TX"
    case rx = "RX"
    case info = "SYS"
}

struct BLELogEntry: Identifiable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var direction: BLELogDirection
    var hex: String
    var note: String
}

enum DateKeyFormatter {
    static func key(for date: Date) -> String {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    static func date(from key: String) -> Date {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date() }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        return Calendar.current.date(from: comps) ?? Date()
    }

    static func displayLabel(for key: String) -> String {
        let target = Calendar.current.startOfDay(for: date(from: key))
        let today = Calendar.current.startOfDay(for: Date())
        let diff = Calendar.current.dateComponents([.day], from: target, to: today).day ?? 0
        if diff == 0 { return "TODAY" }
        if diff == 1 { return "YESTERDAY" }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, MMM d"
        return df.string(from: target).uppercased()
    }
}

// MARK: - ECG Models

enum ECGRhythmClassification: String, Codable, CaseIterable {
    case sinusRhythm = "Sinus Rhythm"
    case bradycardia = "Low Heart Rate"
    case tachycardia = "Elevated Heart Rate"
    case inconclusive = "Inconclusive"

    var shortBadge: String {
        switch self {
        case .sinusRhythm: return "SINUS RHYTHM"
        case .bradycardia: return "LOW HR (<50)"
        case .tachycardia: return "HIGH HR (>100)"
        case .inconclusive: return "INCONCLUSIVE"
        }
    }

    var explanation: String {
        switch self {
        case .sinusRhythm:
            return "Heart rate between 50–100 BPM with a steady recording."
        case .bradycardia:
            return "Average heart rate fell below 50 BPM during the recording."
        case .tachycardia:
            return "Average heart rate rose above 100 BPM during the recording."
        case .inconclusive:
            return "Signal duration or electrode contact was insufficient for rhythm estimation."
        }
    }
}

struct ECGRecording: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var durationSeconds: Int
    var samplingRateHz: Int
    var averageBPM: Int
    var hrvMs: Int?
    var respiratoryRate: Int?
    var qtcMs: Int?
    var classification: ECGRhythmClassification
    var waveformMillivolts: [Double]
    var notes: String = ""
}

// MARK: - Smart Alarm Models

struct VitroAlarm: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var bandAlarmId: Int
    var hour: Int
    var minute: Int
    var isEnabled: Bool = true
    /// 1 = Monday ... 7 = Sunday; empty = one-time alarm
    var repeatWeekdays: Set<Int> = []
    var label: String = "Vitro Alarm"
    var syncToBand: Bool = true
    var syncToIOS: Bool = true
    var syncedToBandAt: Date? = nil

    var timeString: String {
        String(format: "%02d:%02d", max(0, min(23, hour)), max(0, min(59, minute)))
    }

    /// Veepoo/VITRO 0xB9 repeat mask: bit 0 = Mon (0x01) ... bit 6 = Sun (0x40).
    var repeatMask: UInt8 {
        var mask: UInt8 = 0
        for day in repeatWeekdays where (1...7).contains(day) {
            mask |= (1 << UInt8(day - 1))
        }
        return mask
    }

    static func weekdays(fromMask mask: UInt8) -> Set<Int> {
        var days: Set<Int> = []
        for bit in 0..<7 where (mask & (1 << UInt8(bit))) != 0 {
            days.insert(bit + 1)
        }
        return days
    }

    var repeatSummary: String {
        let sorted = repeatWeekdays.sorted()
        if sorted.isEmpty { return "Once" }
        if sorted == [1, 2, 3, 4, 5, 6, 7] { return "Every Day" }
        if sorted == [1, 2, 3, 4, 5] { return "Weekdays" }
        if sorted == [6, 7] { return "Weekends" }
        let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return sorted.compactMap { (1...7).contains($0) ? names[$0 - 1] : nil }.joined(separator: ", ")
    }
}

// MARK: - AI Coach Models

enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case gemini
    case openai
    case anthropic
    case groq
    case openrouter
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gemini: return "Google Gemini"
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic Claude"
        case .groq: return "Groq"
        case .openrouter: return "OpenRouter"
        case .custom: return "Custom OpenAI-Compatible"
        }
    }

    var shortName: String {
        switch self {
        case .gemini: return "GEMINI"
        case .openai: return "OPENAI"
        case .anthropic: return "CLAUDE"
        case .groq: return "GROQ"
        case .openrouter: return "OPENROUTER"
        case .custom: return "CUSTOM"
        }
    }

    var defaultModel: String {
        switch self {
        case .gemini: return "gemini-3.5-flash-lite"
        case .openai: return "gpt-4o-mini"
        case .anthropic: return "claude-3-5-haiku-latest"
        case .groq: return "llama-3.3-70b-versatile"
        case .openrouter: return "google/gemini-3.5-flash-lite"
        case .custom: return "gpt-4o-mini"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/models"
        case .openai: return "https://api.openai.com/v1/chat/completions"
        case .anthropic: return "https://api.anthropic.com/v1/messages"
        case .groq: return "https://api.groq.com/openai/v1/chat/completions"
        case .openrouter: return "https://openrouter.ai/api/v1/chat/completions"
        case .custom: return "https://api.openai.com/v1/chat/completions"
        }
    }

    var apiKeyPlaceholder: String {
        switch self {
        case .gemini: return "AIza..."
        case .openai: return "sk-..."
        case .anthropic: return "sk-ant-..."
        case .groq: return "gsk_..."
        case .openrouter: return "sk-or-..."
        case .custom: return "Bearer API Key"
        }
    }

    var recommendedModels: [String] {
        switch self {
        case .gemini: return ["gemini-3.5-flash-lite", "gemini-3.5-flash", "gemini-3.5-pro", "gemini-2.5-pro"]
        case .openai: return ["gpt-4o-mini", "gpt-4o", "o4-mini"]
        case .anthropic: return ["claude-3-5-haiku-latest", "claude-sonnet-4-20250514"]
        case .groq: return ["llama-3.3-70b-versatile", "llama-3.1-8b-instant"]
        case .openrouter: return ["google/gemini-3.5-flash-lite", "openai/gpt-4o-mini", "anthropic/claude-3.5-haiku"]
        case .custom: return ["gpt-4o-mini"]
        }
    }
}

// MARK: - Body Composition (BIA) Models

struct BodyCompositionRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var bmi: Double
    var bodyFatPercent: Double
    var fatMassKg: Double
    var leanBodyMassKg: Double
    var muscleRatePercent: Double
    var muscleMassKg: Double
    var subcutaneousFatPercent: Double
    var bodyWaterPercent: Double
    var waterMassKg: Double
    var skeletalMuscleRatePercent: Double
    var boneMassKg: Double
    var proteinRatePercent: Double
    var proteinMassKg: Double
    var basalMetabolicRateKcal: Double

    func bodyFatCategory(isMale: Bool) -> String {
        if isMale {
            if bodyFatPercent < 14 { return "Athletic" }
            if bodyFatPercent < 18 { return "Fitness" }
            if bodyFatPercent < 25 { return "Average" }
            return "Elevated"
        } else {
            if bodyFatPercent < 21 { return "Athletic" }
            if bodyFatPercent < 25 { return "Fitness" }
            if bodyFatPercent < 32 { return "Average" }
            return "Elevated"
        }
    }
}

struct CoachMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable {
        case user
        case assistant
    }

    var id: UUID = UUID()
    var role: Role
    var content: String
    var timestamp: Date = Date()
}
