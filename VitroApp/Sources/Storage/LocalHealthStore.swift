import Foundation
import Combine

/// 100% local-only JSON store inside the app's Documents directory.
/// Zero cloud sync, zero external requests.
@MainActor
final class LocalHealthStore: ObservableObject {
    @Published var summaries: [DailySummary] = []
    @Published var profile: UserProfile = UserProfile()
    @Published var deviceInfo: BandDeviceInfo = BandDeviceInfo()
    @Published var ecgRecordings: [ECGRecording] = []
    @Published var alarms: [VitroAlarm] = []
    @Published var bodyCompositions: [BodyCompositionRecord] = []
    @Published var selectedDateKey: String = DateKeyFormatter.key(for: Date())
    @Published var isDemoMode: Bool = true

    private let fileURL: URL
    private let defaults = UserDefaults.standard
    private let demoKey = "vitro.isDemoMode"

    private struct PersistedState: Codable {
        var summaries: [DailySummary]
        var profile: UserProfile
        var deviceInfo: BandDeviceInfo
        var ecgRecordings: [ECGRecording]
        var alarms: [VitroAlarm]
        var bodyCompositions: [BodyCompositionRecord]

        init(
            summaries: [DailySummary],
            profile: UserProfile,
            deviceInfo: BandDeviceInfo,
            ecgRecordings: [ECGRecording] = [],
            alarms: [VitroAlarm] = [],
            bodyCompositions: [BodyCompositionRecord] = []
        ) {
            self.summaries = summaries
            self.profile = profile
            self.deviceInfo = deviceInfo
            self.ecgRecordings = ecgRecordings
            self.alarms = alarms
            self.bodyCompositions = bodyCompositions
        }

        private enum CodingKeys: String, CodingKey {
            case summaries, profile, deviceInfo, ecgRecordings, alarms, bodyCompositions
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            summaries = try c.decodeIfPresent([DailySummary].self, forKey: .summaries) ?? []
            profile = try c.decodeIfPresent(UserProfile.self, forKey: .profile) ?? UserProfile()
            deviceInfo = try c.decodeIfPresent(BandDeviceInfo.self, forKey: .deviceInfo) ?? BandDeviceInfo()
            ecgRecordings = try c.decodeIfPresent([ECGRecording].self, forKey: .ecgRecordings) ?? []
            alarms = try c.decodeIfPresent([VitroAlarm].self, forKey: .alarms) ?? []
            bodyCompositions = try c.decodeIfPresent([BodyCompositionRecord].self, forKey: .bodyCompositions) ?? []
        }
    }

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fileURL = docs.appendingPathComponent("vitro_local_store.json")
        if defaults.object(forKey: demoKey) != nil {
            self.isDemoMode = defaults.bool(forKey: demoKey)
        }
        load()
        if summaries.isEmpty && isDemoMode {
            summaries = Self.generateDemoHistory(profile: profile)
        }
        if isDemoMode {
            if ecgRecordings.isEmpty {
                ecgRecordings = [Self.generateDemoECG()]
            }
            if alarms.isEmpty {
                alarms = [Self.generateDemoAlarm()]
            }
            if bodyCompositions.isEmpty {
                bodyCompositions = [Self.generateDemoBodyComposition(profile: profile)]
            }
        }
    }

    var currentSummary: DailySummary {
        if let found = summaries.first(where: { $0.dateKey == selectedDateKey }) {
            return found
        }
        return makeEmptySummary(for: selectedDateKey)
    }

    var sortedSummaries: [DailySummary] {
        summaries.sorted { $0.dateKey < $1.dateKey }
    }

    func switchDate(byDays delta: Int) {
        let cur = DateKeyFormatter.date(from: selectedDateKey)
        let next = Calendar.current.date(byAdding: .day, value: delta, to: cur) ?? cur
        let today = Calendar.current.startOfDay(for: Date())
        let clamped = next > today ? today : next
        selectedDateKey = DateKeyFormatter.key(for: clamped)
    }

    func setDemoMode(_ enabled: Bool) {
        isDemoMode = enabled
        defaults.set(enabled, forKey: demoKey)
        if enabled {
            summaries = Self.generateDemoHistory(profile: profile)
            if ecgRecordings.isEmpty { ecgRecordings = [Self.generateDemoECG()] }
            if alarms.isEmpty { alarms = [Self.generateDemoAlarm()] }
            if bodyCompositions.isEmpty { bodyCompositions = [Self.generateDemoBodyComposition(profile: profile)] }
        } else {
            load()
        }
    }

    func disableDemoModeForRealBand() {
        guard isDemoMode else { return }
        isDemoMode = false
        defaults.set(false, forKey: demoKey)
        summaries = []
        ecgRecordings = []
        alarms = []
        bodyCompositions = []
        save()
    }

    func updateTodayTotals(dayOffset: Int, steps: Int, calories: Int, distanceMeters: Int) {
        let key = dateKey(daysAgo: dayOffset)
        var day = summaryOrCreate(for: key)
        day.steps = max(day.steps, steps)
        day.calories = max(day.calories, calories)
        day.distanceMeters = max(day.distanceMeters, distanceMeters)
        recomputeScores(for: &day)
        upsert(day)
    }

    func updateSleep(dayOffset: Int, session: SleepSession) {
        let key = dateKey(daysAgo: dayOffset)
        var day = summaryOrCreate(for: key)
        day.sleepSession = session
        day.sleepPerformance = session.sleepPerformancePercent
        recomputeScores(for: &day)
        upsert(day)
    }

    func updateOriginRecords(dayOffset: Int, records: [OriginIntervalRecord]) {
        guard !records.isEmpty else { return }
        let key = dateKey(daysAgo: dayOffset)
        var day = summaryOrCreate(for: key)
        day.originRecords = records.sorted { $0.timestamp < $1.timestamp }

        let allHR = records.flatMap { $0.heartRates }.filter { $0 >= 35 && $0 <= 220 }
        if !allHR.isEmpty {
            let sorted = allHR.sorted()
            day.restingHR = sorted[max(0, sorted.count / 10)]
            day.dayStrain = WhoopMetricsEngine.computeStrain(from: records, maxHR: profile.maxHR)
        }
        let hrvVals = records.compactMap { $0.hrvMs }.filter { $0 > 0 }
        if !hrvVals.isEmpty {
            day.hrvMs = hrvVals.reduce(0, +) / hrvVals.count
        }
        let spo2Vals = records.compactMap { $0.spo2 }.filter { $0 >= 80 && $0 <= 100 }
        if !spo2Vals.isEmpty {
            day.avgSpO2 = Double(spo2Vals.reduce(0, +)) / Double(spo2Vals.count)
        }
        let tempVals = records.compactMap { $0.bodyTempC }.filter { $0 >= 34.0 && $0 <= 41.0 }
        if !tempVals.isEmpty {
            day.skinTempC = tempVals.reduce(0, +) / Double(tempVals.count)
        }
        recomputeScores(for: &day)
        upsert(day)
    }

    func addWorkout(_ workout: WorkoutSession) {
        let key = DateKeyFormatter.key(for: workout.startDate)
        var day = summaryOrCreate(for: key)
        day.workouts.insert(workout, at: 0)
        day.calories += workout.calories
        day.dayStrain = min(21.0, ((day.dayStrain + workout.strain * 0.42) * 10.0).rounded() / 10.0)
        upsert(day)
    }

    func toggleJournalTag(_ tag: JournalTag, for dateKey: String) {
        var day = summaryOrCreate(for: dateKey)
        if let idx = day.journal.tags.firstIndex(of: tag) {
            day.journal.tags.remove(at: idx)
        } else {
            day.journal.tags.append(tag)
        }
        upsert(day)
    }

    func updateJournalNotes(_ notes: String, for dateKey: String) {
        var day = summaryOrCreate(for: dateKey)
        day.journal.notes = notes
        upsert(day)
    }

    func updateProfile(_ newProfile: UserProfile) {
        profile = newProfile
        for i in summaries.indices {
            if !summaries[i].originRecords.isEmpty {
                summaries[i].dayStrain = WhoopMetricsEngine.computeStrain(from: summaries[i].originRecords, maxHR: profile.maxHR)
            }
            var copy = summaries[i]
            recomputeScores(for: &copy)
            summaries[i] = copy
        }
        if !isDemoMode {
            save()
        }
    }

    // MARK: - ECG Recordings

    func addECGRecording(_ recording: ECGRecording) {
        ecgRecordings.insert(recording, at: 0)
        if ecgRecordings.count > 50 {
            ecgRecordings.removeLast(ecgRecordings.count - 50)
        }
        if !isDemoMode {
            save()
        }
    }

    func deleteECGRecording(id: UUID) {
        ecgRecordings.removeAll { $0.id == id }
        if !isDemoMode {
            save()
        }
    }

    // MARK: - Smart Alarms

    func nextAvailableBandAlarmId() -> Int {
        let used = Set(alarms.map { $0.bandAlarmId })
        for candidate in 1...20 where !used.contains(candidate) {
            return candidate
        }
        return max(1, (alarms.map(\.bandAlarmId).max() ?? 0) + 1)
    }

    func upsertAlarm(_ alarm: VitroAlarm) {
        if let idx = alarms.firstIndex(where: { $0.id == alarm.id }) {
            alarms[idx] = alarm
        } else if let idx = alarms.firstIndex(where: { $0.bandAlarmId == alarm.bandAlarmId && alarm.bandAlarmId > 0 }) {
            var updated = alarm
            updated.id = alarms[idx].id
            alarms[idx] = updated
        } else {
            alarms.append(alarm)
        }
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        if !isDemoMode {
            save()
        }
    }

    func deleteAlarm(id: UUID) {
        alarms.removeAll { $0.id == id }
        if !isDemoMode {
            save()
        }
    }

    func mergeBandAlarms(_ bandAlarms: [VitroAlarm]) {
        for incoming in bandAlarms {
            if let idx = alarms.firstIndex(where: { $0.bandAlarmId == incoming.bandAlarmId }) {
                var merged = alarms[idx]
                merged.hour = incoming.hour
                merged.minute = incoming.minute
                merged.isEnabled = incoming.isEnabled
                merged.repeatWeekdays = incoming.repeatWeekdays
                if !incoming.label.isEmpty {
                    merged.label = incoming.label
                }
                merged.syncedToBandAt = Date()
                alarms[idx] = merged
            } else {
                var added = incoming
                added.syncToBand = true
                added.syncedToBandAt = Date()
                alarms.append(added)
            }
        }
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        if !isDemoMode {
            save()
        }
    }

    @discardableResult
    func importClockAlarms(_ imported: [VitroAlarm]) -> [VitroAlarm] {
        var result: [VitroAlarm] = []
        for var incoming in imported {
            if let idx = alarms.firstIndex(where: {
                $0.hour == incoming.hour && $0.minute == incoming.minute && $0.repeatWeekdays == incoming.repeatWeekdays
            }) {
                var updated = alarms[idx]
                updated.isEnabled = incoming.isEnabled
                if !incoming.label.isEmpty && incoming.label != "Vitro Alarm" {
                    updated.label = incoming.label
                }
                updated.syncToIOS = true
                alarms[idx] = updated
                result.append(updated)
            } else {
                incoming.bandAlarmId = nextAvailableBandAlarmId()
                incoming.syncToBand = true
                incoming.syncToIOS = true
                alarms.append(incoming)
                result.append(incoming)
            }
        }
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
        if !isDemoMode {
            save()
        }
        return result
    }

    var nextEnabledAlarm: VitroAlarm? {
        let enabled = alarms.filter(\.isEnabled)
        guard !enabled.isEmpty else { return nil }
        let cal = Calendar.current
        let now = Date()
        let nowMin = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        if let laterToday = enabled.first(where: { ($0.hour * 60 + $0.minute) > nowMin }) {
            return laterToday
        }
        return enabled.first
    }

    // MARK: - Body Composition Records (BIA)

    func addBodyComposition(_ record: BodyCompositionRecord) {
        bodyCompositions.insert(record, at: 0)
        if bodyCompositions.count > 100 {
            bodyCompositions.removeLast(bodyCompositions.count - 100)
        }
        if !isDemoMode {
            save()
        }
    }

    func deleteBodyComposition(id: UUID) {
        bodyCompositions.removeAll { $0.id == id }
        if !isDemoMode {
            save()
        }
    }

    func clearAllData() {
        summaries = []
        ecgRecordings = []
        alarms = []
        bodyCompositions = []
        deviceInfo = BandDeviceInfo()
        try? FileManager.default.removeItem(at: fileURL)
    }

    func exportJSONURL() -> URL? {
        let state = PersistedState(
            summaries: summaries,
            profile: profile,
            deviceInfo: deviceInfo,
            ecgRecordings: ecgRecordings,
            alarms: alarms,
            bodyCompositions: bodyCompositions
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return nil }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("Vitro_Health_Export.json")
        try? data.write(to: out, options: .atomic)
        return out
    }

    // MARK: - Private Helpers

    private func dateKey(daysAgo: Int) -> String {
        let d = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        return DateKeyFormatter.key(for: d)
    }

    private func summaryOrCreate(for key: String) -> DailySummary {
        summaries.first(where: { $0.dateKey == key }) ?? makeEmptySummary(for: key)
    }

    private func makeEmptySummary(for key: String) -> DailySummary {
        DailySummary(
            dateKey: key,
            recoveryScore: 0,
            recoveryZone: .yellow,
            sleepPerformance: 0,
            dayStrain: 0.0,
            optimalStrainLow: 8.0,
            optimalStrainHigh: 12.0,
            restingHR: 0,
            hrvMs: 0,
            avgSpO2: 0,
            skinTempC: nil,
            steps: 0,
            calories: 0,
            distanceMeters: 0,
            sleepSession: nil,
            originRecords: [],
            workouts: [],
            journal: JournalEntry(dateKey: key)
        )
    }

    private func recomputeScores(for day: inout DailySummary) {
        let baseHRV = WhoopMetricsEngine.rollingAverageHRV(summaries, excluding: day.dateKey)
            ?? (day.hrvMs > 0 ? Double(day.hrvMs) : 62.0)
        let baseRHR = WhoopMetricsEngine.rollingAverageRHR(summaries, excluding: day.dateKey)
            ?? (day.restingHR > 0 ? Double(day.restingHR) : 58.0)

        let hasSleep = day.sleepSession != nil && day.sleepPerformance > 0
        if day.hrvMs > 0 || day.restingHR > 0 || hasSleep {
            let rec = WhoopMetricsEngine.computeRecovery(
                hrvMs: day.hrvMs > 0 ? day.hrvMs : Int(baseHRV),
                baselineHRV: baseHRV,
                restingHR: day.restingHR > 0 ? day.restingHR : Int(baseRHR),
                baselineRHR: baseRHR,
                sleepPerformance: hasSleep ? day.sleepPerformance : nil,
                avgSpO2: day.avgSpO2 > 0 ? day.avgSpO2 : 97.5
            )
            day.recoveryScore = rec
            day.recoveryZone = WhoopMetricsEngine.recoveryZone(for: rec)
            let target = WhoopMetricsEngine.optimalStrainRange(for: rec)
            day.optimalStrainLow = target.low
            day.optimalStrainHigh = target.high
        }
    }

    private func upsert(_ day: DailySummary) {
        if let idx = summaries.firstIndex(where: { $0.dateKey == day.dateKey }) {
            summaries[idx] = day
        } else {
            summaries.append(day)
        }
        if !isDemoMode {
            save()
        }
    }

    private func save() {
        let state = PersistedState(
            summaries: summaries,
            profile: profile,
            deviceInfo: deviceInfo,
            ecgRecordings: ecgRecordings,
            alarms: alarms,
            bodyCompositions: bodyCompositions
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(state) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let state = try? decoder.decode(PersistedState.self, from: data) {
            summaries = state.summaries
            profile = state.profile
            deviceInfo = state.deviceInfo
            ecgRecordings = state.ecgRecordings
            alarms = state.alarms
            bodyCompositions = state.bodyCompositions
            // Recompute derived scores on load so formula upgrades fix cached summaries immediately
            for i in summaries.indices {
                if !summaries[i].originRecords.isEmpty {
                    summaries[i].dayStrain = WhoopMetricsEngine.computeStrain(from: summaries[i].originRecords, maxHR: profile.maxHR)
                }
                var copy = summaries[i]
                recomputeScores(for: &copy)
                summaries[i] = copy
            }
        }
    }

    // MARK: - Demo ECG & Alarm Seeds

    static func generateDemoECG() -> ECGRecording {
        let sampleRate = 125
        let duration = 30
        let count = sampleRate * duration
        let bpm = 64.0
        let beatPeriod = 60.0 / bpm
        var samples: [Double] = []
        samples.reserveCapacity(count)
        for i in 0..<count {
            let t = Double(i) / Double(sampleRate)
            samples.append(syntheticECGSample(at: t, beatPeriod: beatPeriod))
        }
        return ECGRecording(
            timestamp: Date().addingTimeInterval(-3600 * 3),
            durationSeconds: duration,
            samplingRateHz: sampleRate,
            averageBPM: 64,
            hrvMs: 74,
            respiratoryRate: 14,
            qtcMs: 398,
            classification: .sinusRhythm,
            waveformMillivolts: samples,
            notes: "Preview recording"
        )
    }

    static func syntheticECGSample(at time: Double, beatPeriod: Double) -> Double {
        let phase = (time.truncatingRemainder(dividingBy: beatPeriod)) / beatPeriod
        let p = 0.14 * exp(-pow((phase - 0.16) / 0.032, 2))
        let q = -0.16 * exp(-pow((phase - 0.285) / 0.011, 2))
        let r = 1.25 * exp(-pow((phase - 0.305) / 0.013, 2))
        let s = -0.34 * exp(-pow((phase - 0.328) / 0.012, 2))
        let tWave = 0.28 * exp(-pow((phase - 0.56) / 0.055, 2))
        let baseline = 0.02 * sin(time * 1.4)
        return p + q + r + s + tWave + baseline
    }

    static func generateDemoAlarm() -> VitroAlarm {
        VitroAlarm(
            bandAlarmId: 1,
            hour: 7,
            minute: 0,
            isEnabled: true,
            repeatWeekdays: [1, 2, 3, 4, 5],
            label: "Morning Wake",
            syncToBand: true,
            syncToIOS: true
        )
    }

    static func generateDemoBodyComposition(profile: UserProfile) -> BodyCompositionRecord {
        let w = Double(max(40, profile.weightKg))
        let hM = Double(max(120, profile.heightCm)) / 100.0
        let bmi = ((w / (hM * hM)) * 10.0).rounded() / 10.0
        let fatPct = profile.isMale ? 15.8 : 23.4
        let fatMass = ((w * fatPct / 100.0) * 10.0).rounded() / 10.0
        let leanMass = ((w - fatMass) * 10.0).rounded() / 10.0
        let waterPct = profile.isMale ? 59.2 : 53.6
        let waterMass = ((w * waterPct / 100.0) * 10.0).rounded() / 10.0
        let muscleMass = ((leanMass * 0.56) * 10.0).rounded() / 10.0
        let muscleRate = ((muscleMass / w * 100.0) * 10.0).rounded() / 10.0
        let boneMass = ((w * 0.042) * 10.0).rounded() / 10.0
        let proteinPct = 17.6
        let proteinMass = ((w * proteinPct / 100.0) * 10.0).rounded() / 10.0
        let bmr = ((10.0 * w + 6.25 * Double(profile.heightCm) - 5.0 * Double(profile.age) + (profile.isMale ? 5.0 : -161.0))).rounded()
        return BodyCompositionRecord(
            timestamp: Date().addingTimeInterval(-3600 * 6),
            bmi: bmi,
            bodyFatPercent: fatPct,
            fatMassKg: fatMass,
            leanBodyMassKg: leanMass,
            muscleRatePercent: muscleRate,
            muscleMassKg: muscleMass,
            subcutaneousFatPercent: ((fatPct * 0.72) * 10.0).rounded() / 10.0,
            bodyWaterPercent: waterPct,
            waterMassKg: waterMass,
            skeletalMuscleRatePercent: ((muscleRate * 0.88) * 10.0).rounded() / 10.0,
            boneMassKg: boneMass,
            proteinRatePercent: proteinPct,
            proteinMassKg: proteinMass,
            basalMetabolicRateKcal: bmr
        )
    }

    // MARK: - Rich 14-Day Preview Dataset

    static func generateDemoHistory(profile: UserProfile) -> [DailySummary] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let recoverySeeds = [74, 61, 82, 49, 29, 58, 79, 88, 66, 52, 71, 84, 68, 86]
        let hrvSeeds      = [68, 59, 77, 51, 41, 56, 73, 84, 63, 54, 69, 79, 64, 81]
        let rhrSeeds      = [54, 56, 51, 58, 63, 57, 52, 50, 55, 59, 53, 51, 54, 50]
        let strainSeeds   = [13.2, 16.8, 10.4, 15.1, 7.2, 12.6, 14.9, 17.4, 11.8, 14.2, 15.5, 11.0, 14.3, 12.4]
        let sleepMins     = [442, 398, 476, 381, 355, 428, 459, 488, 416, 405, 449, 471, 434, 468]
        let stepSeeds     = [9240, 13480, 7820, 11210, 4910, 8960, 10840, 14920, 8450, 10120, 11850, 8240, 10940, 9640]

        var results: [DailySummary] = []
        results.reserveCapacity(14)

        for idx in 0..<14 {
            let daysAgo = 13 - idx
            let dayDate = cal.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            let key = DateKeyFormatter.key(for: dayDate)

            let rec = recoverySeeds[idx]
            let zone = WhoopMetricsEngine.recoveryZone(for: rec)
            let hrv = hrvSeeds[idx]
            let rhr = rhrSeeds[idx]
            let strain = strainSeeds[idx]
            let totalSleep = sleepMins[idx]
            let deep = Int(Double(totalSleep) * 0.21)
            let rem = Int(Double(totalSleep) * 0.24)
            let light = max(0, totalSleep - deep - rem)
            let awake = 24 + (idx % 19)
            let anchor2PM = cal.date(byAdding: .hour, value: 14, to: dayDate) ?? dayDate
            let bedtime = cal.date(byAdding: .minute, value: -(totalSleep + awake + 410), to: anchor2PM) ?? dayDate
            let wakeTime = bedtime.addingTimeInterval(Double(totalSleep + awake) * 60.0)
            let sleepNeed = profile.baseSleepNeedMinutes + (idx % 2 == 0 ? 15 : 30)
            let effRaw = (Double(totalSleep) / Double(totalSleep + awake) * 100.0).rounded()
            let efficiency = min(97, Int(effRaw))

            let segments = buildDemoSleepSegments(bedtime: bedtime, wakeTime: wakeTime, totalMinutes: totalSleep + awake)
            let sleepSession = SleepSession(
                bedtime: bedtime,
                wakeTime: wakeTime,
                awakeMinutes: awake,
                lightMinutes: light,
                deepMinutes: deep,
                remMinutes: rem,
                qualityScore: min(98, 72 + rec / 4),
                efficiencyPercent: efficiency,
                sleepNeedMinutes: sleepNeed,
                segments: segments
            )

            let origin = buildDemoOriginRecords(dayDate: dayDate, rhr: rhr, maxHR: profile.maxHR, seed: idx)
            var workouts: [WorkoutSession] = []
            if idx == 13 {
                let runStart = cal.date(byAdding: .hour, value: 8, to: dayDate) ?? dayDate
                let runEnd = cal.date(byAdding: .minute, value: 522, to: dayDate) ?? dayDate
                var hrSamples: [HeartRateSample] = []
                for m in 0..<42 {
                    let bpm = min(176, 128 + Int(Double(m) * 0.9) + ((m % 5) * 3))
                    hrSamples.append(HeartRateSample(
                        timestamp: runStart.addingTimeInterval(Double(m * 60)),
                        bpm: bpm
                    ))
                }
                workouts.append(WorkoutSession(
                    title: "Morning Run",
                    activityType: .running,
                    startDate: runStart,
                    endDate: runEnd,
                    avgHR: 151,
                    maxHR: 176,
                    strain: 11.4,
                    calories: 468,
                    hrSamples: hrSamples
                ))
            }

            let target = WhoopMetricsEngine.optimalStrainRange(for: rec)
            let steps = stepSeeds[idx]
            let spo2 = 96.4 + Double(idx % 3) * 0.7
            let temp = 36.3 + Double((idx % 5) - 2) * 0.1
            let calories = 1850 + Int(strain * 62.0)
            let distance = Int(Double(steps) * 0.76)
            let tags: [JournalTag] = idx == 13 ? [.hydrated, .caffeine] : []

            results.append(DailySummary(
                dateKey: key,
                recoveryScore: rec,
                recoveryZone: zone,
                sleepPerformance: sleepSession.sleepPerformancePercent,
                dayStrain: strain,
                optimalStrainLow: target.low,
                optimalStrainHigh: target.high,
                restingHR: rhr,
                hrvMs: hrv,
                avgSpO2: spo2,
                skinTempC: temp,
                steps: steps,
                calories: calories,
                distanceMeters: distance,
                sleepSession: sleepSession,
                originRecords: origin,
                workouts: workouts,
                journal: JournalEntry(dateKey: key, tags: tags)
            ))
        }
        return results
    }

    private static func buildDemoSleepSegments(bedtime: Date, wakeTime: Date, totalMinutes: Int) -> [SleepStageSegment] {
        let pattern: [(SleepStageType, Int)] = [
            (.light, 28), (.deep, 46), (.light, 34), (.rem, 26), (.awake, 6),
            (.light, 40), (.deep, 38), (.light, 32), (.rem, 34), (.awake, 5),
            (.light, 44), (.deep, 18), (.light, 38), (.rem, 42), (.awake, 8),
            (.light, 36), (.rem, 28), (.light, 22)
        ]
        let sumPat = Double(pattern.reduce(0) { $0 + $1.1 })
        let totalSec = wakeTime.timeIntervalSince(bedtime)
        var cursor = bedtime
        return pattern.map { item in
            let dur = totalSec * (Double(item.1) / sumPat)
            let next = cursor.addingTimeInterval(dur)
            let seg = SleepStageSegment(stage: item.0, startDate: cursor, endDate: next)
            cursor = next
            return seg
        }
    }

    private static func buildDemoOriginRecords(dayDate: Date, rhr: Int, maxHR: Int, seed: Int) -> [OriginIntervalRecord] {
        let cal = Calendar.current
        var records: [OriginIntervalRecord] = []
        for hour in 0..<24 {
            for quarter in stride(from: 0, to: 60, by: 15) {
                guard let ts = cal.date(byAdding: .minute, value: hour * 60 + quarter, to: dayDate) else { continue }
                let isSleep = hour < 7
                let isWorkout = (hour == 8 && quarter <= 45)
                let baseHR: Int
                if isSleep {
                    baseHR = rhr + ((hour + seed) % 6)
                } else if isWorkout {
                    baseHR = min(maxHR - 12, 142 + (quarter / 2))
                } else {
                    baseHR = rhr + 16 + ((hour * 3 + seed) % 24)
                }
                records.append(OriginIntervalRecord(
                    timestamp: ts,
                    heartRates: [baseHR - 2, baseHR, baseHR + 2, baseHR - 1, baseHR + 1],
                    steps: isSleep ? 0 : (isWorkout ? 480 : 120),
                    movement: isSleep ? 1 : (isWorkout ? 60 : 12),
                    distanceMeters: isSleep ? 0 : (isWorkout ? 380 : 90),
                    calories: isSleep ? 12 : (isWorkout ? 120 : 22),
                    spo2: 96 + ((hour + seed) % 3),
                    hrvMs: isSleep ? 65 + (seed % 18) : nil,
                    bodyTempC: 36.2 + Double((hour % 4)) * 0.1,
                    surfaceTempC: 32.8 + Double((hour % 3)) * 0.2,
                    stress: isSleep ? 18 : 36 + ((hour + seed) % 22),
                    worn: true
                ))
            }
        }
        return records
    }
}
