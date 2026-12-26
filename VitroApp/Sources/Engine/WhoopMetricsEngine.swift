import Foundation

/// Pure deterministic on-device WHOOP-inspired scoring engine.
/// Computes Recovery (1–99%), Day Strain (0.0–21.0), Sleep Performance (0–100%),
/// Heart Rate Zone distributions, and Health Monitor baseline checks.
enum WhoopMetricsEngine {

    static func recoveryZone(for score: Int) -> RecoveryZone {
        if score >= 67 { return .green }
        if score >= 34 { return .yellow }
        return .red
    }

    /// Computes Recovery (1–99%) from overnight HRV, RHR, optional Sleep Performance, and SpO2 vs personal baselines.
    /// When `sleepPerformance` is nil or `<= 0`, weights re-normalize cleanly across HRV (60%), RHR (30%), and SpO2 (10%).
    static func computeRecovery(
        hrvMs: Int,
        baselineHRV: Double,
        restingHR: Int,
        baselineRHR: Double,
        sleepPerformance: Int?,
        avgSpO2: Double
    ) -> Int {
        let safeBaseHRV = max(20.0, baselineHRV)
        let safeBaseRHR = max(40.0, baselineRHR)

        // HRV deviation (strongest WHOOP-like driver)
        let hrvRatio = (Double(hrvMs) - safeBaseHRV) / safeBaseHRV
        let hrvScore = clamp(65.0 + hrvRatio * 110.0, min: 1.0, max: 99.0)

        // RHR deviation (lower RHR = better recovery)
        let rhrDelta = safeBaseRHR - Double(restingHR)
        let rhrScore = clamp(65.0 + rhrDelta * 4.5, min: 1.0, max: 99.0)

        // SpO2 adjustment
        let spo2Score: Double
        if avgSpO2 >= 96.0 {
            spo2Score = 92.0
        } else if avgSpO2 >= 94.0 {
            spo2Score = 70.0
        } else if avgSpO2 >= 90.0 {
            spo2Score = 38.0
        } else {
            spo2Score = 15.0
        }

        let weighted: Double
        if let sleepPerf = sleepPerformance, sleepPerf > 0 {
            let sleepScore = clamp(Double(sleepPerf), min: 1.0, max: 100.0)
            weighted = hrvScore * 0.50 + rhrScore * 0.25 + sleepScore * 0.20 + spo2Score * 0.05
        } else {
            weighted = hrvScore * 0.60 + rhrScore * 0.30 + spo2Score * 0.10
        }
        return Int(clamp(weighted.rounded(), min: 1.0, max: 99.0))
    }

    /// Computes logarithmic Day Strain on WHOOP's 0.0–21.0 scale from heart-rate samples.
    /// Each sample represents approximately `minutesPerSample` minutes of effort.
    static func computeStrain(
        heartRates: [Int],
        maxHR: Int,
        minutesPerSample: Double = 1.0
    ) -> Double {
        let weighted = heartRates.map { (bpm: $0, minutes: minutesPerSample) }
        return computeStrain(weightedSamples: weighted, maxHR: maxHR)
    }

    /// Computes Day Strain from 5-minute VITRO `0xDF` records.
    /// Each record spans 5 minutes; valid HR bytes inside that slot split those 5 minutes equally.
    static func computeStrain(from records: [OriginIntervalRecord], maxHR: Int) -> Double {
        var weighted: [(bpm: Int, minutes: Double)] = []
        for rec in records {
            let valid = rec.heartRates.filter { $0 >= 35 && $0 <= 230 }
            guard !valid.isEmpty else { continue }
            let weight = 5.0 / Double(valid.count)
            for bpm in valid {
                weighted.append((bpm: bpm, minutes: weight))
            }
        }
        return computeStrain(weightedSamples: weighted, maxHR: maxHR)
    }

    private static func computeStrain(weightedSamples: [(bpm: Int, minutes: Double)], maxHR: Int) -> Double {
        let valid = weightedSamples.filter { $0.bpm >= 35 && $0.bpm <= 230 }
        guard !valid.isEmpty else { return 0.0 }
        let safeMax = Double(max(130, maxHR))

        var load = 0.0
        for item in valid {
            let pct = Double(item.bpm) / safeMax
            let weight: Double
            if pct >= 0.90 {
                weight = 4.2
            } else if pct >= 0.80 {
                weight = 2.6
            } else if pct >= 0.70 {
                weight = 1.4
            } else if pct >= 0.60 {
                weight = 0.65
            } else if pct >= 0.50 {
                weight = 0.22
            } else {
                weight = 0.04
            }
            load += weight * item.minutes
        }

        // Smooth logarithmic mapping approaching 21.0 asymptotically
        let raw = 21.0 * (1.0 - exp(-load / 145.0))
        let rounded = (raw * 10.0).rounded() / 10.0
        return clamp(rounded, min: 0.0, max: 21.0)
    }

    static func optimalStrainRange(for recoveryScore: Int) -> (low: Double, high: Double) {
        if recoveryScore >= 67 {
            let low = 13.5 + (Double(recoveryScore - 67) / 32.0) * 1.5
            let high = min(19.5, low + 3.6)
            return ((low * 10).rounded() / 10, (high * 10).rounded() / 10)
        } else if recoveryScore >= 34 {
            let low = 9.5 + (Double(recoveryScore - 34) / 32.0) * 2.5
            let high = low + 3.2
            return ((low * 10).rounded() / 10, (high * 10).rounded() / 10)
        } else {
            return (4.0, 8.5)
        }
    }

    static func sleepNeedMinutes(baseMinutes: Int, priorDayStrain: Double) -> Int {
        let strainBonus: Int
        if priorDayStrain >= 16.0 {
            strainBonus = 45
        } else if priorDayStrain >= 12.0 {
            strainBonus = 25
        } else if priorDayStrain >= 8.0 {
            strainBonus = 10
        } else {
            strainBonus = 0
        }
        return baseMinutes + strainBonus
    }

    static func computeHRZones(heartRates: [Int], maxHR: Int, minutesPerSample: Double = 1.0) -> [HRZoneBreakdown] {
        let weighted = heartRates.map { (bpm: $0, minutes: minutesPerSample) }
        return computeHRZones(weightedSamples: weighted, maxHR: maxHR)
    }

    /// Computes HR Zone minutes from 5-minute VITRO `0xDF` records.
    static func computeHRZones(from records: [OriginIntervalRecord], maxHR: Int) -> [HRZoneBreakdown] {
        var weighted: [(bpm: Int, minutes: Double)] = []
        for rec in records {
            let valid = rec.heartRates.filter { $0 >= 40 && $0 <= 230 }
            guard !valid.isEmpty else { continue }
            let mins = 5.0 / Double(valid.count)
            for bpm in valid {
                weighted.append((bpm: bpm, minutes: mins))
            }
        }
        return computeHRZones(weightedSamples: weighted, maxHR: maxHR)
    }

    private static func computeHRZones(weightedSamples: [(bpm: Int, minutes: Double)], maxHR: Int) -> [HRZoneBreakdown] {
        let safeMax = Double(max(130, maxHR))
        var counts = [0.0, 0.0, 0.0, 0.0, 0.0]

        for item in weightedSamples where item.bpm >= 40 && item.bpm <= 230 {
            let pct = Double(item.bpm) / safeMax
            if pct >= 0.90 { counts[4] += item.minutes }
            else if pct >= 0.80 { counts[3] += item.minutes }
            else if pct >= 0.70 { counts[2] += item.minutes }
            else if pct >= 0.60 { counts[1] += item.minutes }
            else if pct >= 0.50 { counts[0] += item.minutes }
        }

        let total = max(1.0, counts.reduce(0, +))
        let specs: [(Int, String)] = [
            (1, "RESTORATIVE"),
            (2, "LIGHT"),
            (3, "AEROBIC"),
            (4, "THRESHOLD"),
            (5, "ALL-OUT")
        ]
        return specs.enumerated().map { idx, spec in
            // Zone 1 = 50–60%, Zone 2 = 60–70%, ..., Zone 5 = 90–100%
            let lo = Int((safeMax * Double(5 + idx) * 0.1).rounded())
            let hi = Int((safeMax * Double(6 + idx) * 0.1).rounded())
            return HRZoneBreakdown(
                zone: spec.0,
                label: spec.1,
                rangeText: "\(lo)–\(hi) bpm",
                minutes: Int(counts[idx].rounded()),
                fraction: counts[idx] / total
            )
        }
    }

    static func hrZone(for bpm: Int, maxHR: Int) -> Int {
        let pct = Double(bpm) / Double(max(130, maxHR))
        if pct >= 0.90 { return 5 }
        if pct >= 0.80 { return 4 }
        if pct >= 0.70 { return 3 }
        if pct >= 0.60 { return 2 }
        return 1
    }

    /// Evaluates 6 WHOOP Health Monitor metrics against rolling non-zero baseline (symmetric 2x3 grid).
    static func buildHealthMonitor(for day: DailySummary, history: [DailySummary]) -> [HealthMonitorMetric] {
        let prior = history.filter { $0.dateKey != day.dateKey }
        let baseHRV = averagePositive(prior.map { Double($0.hrvMs) })
        let baseRHR = averagePositive(prior.map { Double($0.restingHR) })
        let baseSpO2 = averagePositive(prior.map { $0.avgSpO2 })
        let baseTemp = averagePositive(prior.compactMap { $0.skinTempC })
        let baseSteps = averagePositive(prior.map { Double($0.steps) })

        let hrvStatus: MetricRangeStatus = {
            guard let b = baseHRV, day.hrvMs > 0 else { return .withinRange }
            if Double(day.hrvMs) < b * 0.82 { return .low }
            if Double(day.hrvMs) > b * 1.25 { return .elevated }
            return .withinRange
        }()

        let rhrStatus: MetricRangeStatus = {
            guard let b = baseRHR, day.restingHR > 0 else { return .withinRange }
            if Double(day.restingHR) > b + 5.0 { return .elevated }
            if Double(day.restingHR) < b - 6.0 { return .low }
            return .withinRange
        }()

        let spo2Status: MetricRangeStatus = {
            guard day.avgSpO2 > 0 else { return .withinRange }
            return day.avgSpO2 < 94.0 ? .low : .withinRange
        }()

        let tempStatus: MetricRangeStatus = {
            guard let t = day.skinTempC, t > 0, let b = baseTemp else { return .withinRange }
            if abs(t - b) > 0.6 { return t > b ? .elevated : .low }
            return .withinRange
        }()

        let stepsStatus: MetricRangeStatus = {
            guard let b = baseSteps else { return .withinRange }
            return Double(day.steps) < b * 0.45 ? .low : .withinRange
        }()

        let stressValues = day.originRecords.compactMap { $0.stress }.filter { $0 > 0 }
        let avgStress = stressValues.isEmpty ? nil : (stressValues.reduce(0, +) / stressValues.count)

        let sixthMetric: HealthMonitorMetric
        if let stress = avgStress {
            let status: MetricRangeStatus = stress >= 70 ? .elevated : .withinRange
            let pos = clamp(0.22 + (Double(stress) / 100.0) * 0.68, min: 0.12, max: 0.90)
            sixthMetric = HealthMonitorMetric(
                title: "Stress",
                valueText: String(format: "%.1f / 3.0", min(3.0, Double(stress) / 33.3)),
                baselineText: stress < 35 ? "Low" : (stress < 65 ? "Moderate" : "High"),
                status: status,
                sfSymbol: "brain.head.profile",
                markerPosition: pos
            )
        } else {
            sixthMetric = HealthMonitorMetric(
                title: "Calories",
                valueText: "\(WhoopTheme.formatInt(day.calories)) kcal",
                baselineText: "Active burn",
                status: .withinRange,
                sfSymbol: "flame.fill",
                markerPosition: 0.52
            )
        }

        let hrvPos: Double = {
            guard let b = baseHRV, b > 0, day.hrvMs > 0 else { return 0.5 }
            return clamp(0.5 + ((Double(day.hrvMs) - b) / (b * 0.65)) * 0.35, min: 0.10, max: 0.90)
        }()

        let rhrPos: Double = {
            guard let b = baseRHR, b > 0, day.restingHR > 0 else { return 0.5 }
            return clamp(0.5 + ((Double(day.restingHR) - b) / 14.0) * 0.35, min: 0.10, max: 0.90)
        }()

        let spo2Pos: Double = {
            guard day.avgSpO2 > 0 else { return 0.5 }
            if day.avgSpO2 < 94.0 { return 0.15 }
            return clamp(0.38 + ((day.avgSpO2 - 95.0) / 5.0) * 0.28, min: 0.30, max: 0.70)
        }()

        let tempPos: Double = {
            guard let t = day.skinTempC, t > 0, let b = baseTemp else { return 0.5 }
            return clamp(0.5 + ((t - b) / 1.4) * 0.36, min: 0.10, max: 0.90)
        }()

        let stepsPos: Double = {
            guard let b = baseSteps, b > 0 else { return 0.5 }
            return clamp(0.32 + (Double(day.steps) / (b * 1.6)) * 0.38, min: 0.12, max: 0.85)
        }()

        return [
            HealthMonitorMetric(
                title: "Heart Rate Variability",
                valueText: day.hrvMs > 0 ? "\(day.hrvMs) ms" : "—",
                baselineText: baseHRV.map { String(format: "Avg %.0f", $0) } ?? "Calibrating",
                status: hrvStatus,
                sfSymbol: "waveform.path.ecg",
                markerPosition: hrvPos
            ),
            HealthMonitorMetric(
                title: "Resting Heart Rate",
                valueText: day.restingHR > 0 ? "\(day.restingHR) bpm" : "—",
                baselineText: baseRHR.map { String(format: "Avg %.0f", $0) } ?? "Calibrating",
                status: rhrStatus,
                sfSymbol: "heart.fill",
                markerPosition: rhrPos
            ),
            HealthMonitorMetric(
                title: "Blood Oxygen (SpO₂)",
                valueText: day.avgSpO2 > 0 ? String(format: "%.1f%%", day.avgSpO2) : "—",
                baselineText: baseSpO2.map { String(format: "Avg %.1f%%", $0) } ?? "Calibrating",
                status: spo2Status,
                sfSymbol: "drop.fill",
                markerPosition: spo2Pos
            ),
            HealthMonitorMetric(
                title: "Skin Temperature",
                valueText: (day.skinTempC ?? 0) > 0 ? String(format: "%.1f°C", day.skinTempC ?? 0) : "—",
                baselineText: baseTemp.map { String(format: "Avg %.1f°", $0) } ?? "Calibrating",
                status: tempStatus,
                sfSymbol: "thermometer.medium",
                markerPosition: tempPos
            ),
            HealthMonitorMetric(
                title: "Steps",
                valueText: WhoopTheme.formatInt(day.steps),
                baselineText: baseSteps.map { "Avg \(WhoopTheme.formatInt(Int($0.rounded())))" } ?? "Calibrating",
                status: stepsStatus,
                sfSymbol: "figure.walk",
                markerPosition: stepsPos
            ),
            sixthMetric
        ]
    }

    /// Computes WHOOP-style 0.0–3.0 physiological Stress Monitor score & 24h timeline from VITRO 5-min records.
    static func computeStressMonitor(
        for day: DailySummary,
        liveBPM: Int? = nil
    ) -> (score: Double, level: String, updatedText: String, points: [StressTimelinePoint]) {
        let baseRHR = max(50, day.restingHR > 0 ? day.restingHR : 62)
        var pts: [StressTimelinePoint] = []

        // Downsample / smooth 5-min records into clean ~15-min intervals for crisp chart rendering
        let validRecords = day.originRecords.filter { ($0.stress ?? 0) > 0 || $0.avgHeartRate >= 38 }
        let strideStep = max(1, validRecords.count / 36)
        var idx = 0
        while idx < validRecords.count {
            let rec = validRecords[idx]
            let rawScore: Double
            if let s = rec.stress, s > 0 {
                rawScore = Double(s) / 33.33
            } else {
                let hrDelta = Double(max(0, rec.avgHeartRate - baseRHR))
                let hrvFactor: Double
                if let hrv = rec.hrvMs, hrv > 0, day.hrvMs > 0 {
                    hrvFactor = max(-0.3, min(0.5, Double(day.hrvMs - hrv) * 0.015))
                } else {
                    hrvFactor = 0.0
                }
                rawScore = 0.35 + hrDelta * 0.036 + hrvFactor
            }
            let clamped = (clamp(rawScore, min: 0.1, max: 3.0) * 10.0).rounded() / 10.0
            pts.append(StressTimelinePoint(timestamp: rec.timestamp, score: clamped))
            idx += strideStep
        }

        let currentScore: Double
        let updatedText: String
        if let live = liveBPM, live >= 38 {
            let liveDelta = Double(max(0, live - baseRHR))
            currentScore = (clamp(0.4 + liveDelta * 0.038, min: 0.1, max: 3.0) * 10.0).rounded() / 10.0
            updatedText = "LIVE"
        } else if let lastRec = validRecords.last, let lastPt = pts.last {
            currentScore = lastPt.score
            let df = DateFormatter()
            df.dateFormat = "HH:mm"
            updatedText = "UPDATED \(df.string(from: lastRec.timestamp))"
        } else {
            currentScore = 0.0
            updatedText = "NO DATA"
        }

        let level: String
        if currentScore < 1.0 {
            level = "LOW"
        } else if currentScore < 2.0 {
            level = "MEDIUM"
        } else {
            level = "HIGH"
        }

        return (currentScore, level, updatedText, pts)
    }

    static func rollingAverageHRV(_ history: [DailySummary], excluding dateKey: String) -> Double? {
        averagePositive(history.filter { $0.dateKey != dateKey }.map { Double($0.hrvMs) })
    }

    static func rollingAverageRHR(_ history: [DailySummary], excluding dateKey: String) -> Double? {
        averagePositive(history.filter { $0.dateKey != dateKey }.map { Double($0.restingHR) })
    }

    private static func averagePositive(_ values: [Double]) -> Double? {
        let valid = values.filter { $0 > 0 }
        guard !valid.isEmpty else { return nil }
        return valid.reduce(0, +) / Double(valid.count)
    }

    private static func clamp(_ v: Double, min lo: Double, max hi: Double) -> Double {
        Swift.max(lo, Swift.min(hi, v))
    }
}
