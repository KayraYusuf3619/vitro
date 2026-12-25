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
