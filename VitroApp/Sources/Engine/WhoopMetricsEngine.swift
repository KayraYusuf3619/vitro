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
            sixthMetric = HealthMonitorMetric(
                title: "STRESS",
                valueText: "\(stress)",
                baselineText: stress < 35 ? "Low" : (stress < 65 ? "Moderate" : "High"),
                status: status,
                sfSymbol: "brain.head.profile"
            )
        } else {
            sixthMetric = HealthMonitorMetric(
                title: "CALORIES",
                valueText: "\(day.calories)",
                baselineText: "kcal today",
                status: .withinRange,
                sfSymbol: "flame.fill"
            )
        }

        return [
            HealthMonitorMetric(
                title: "HRV",
                valueText: day.hrvMs > 0 ? "\(day.hrvMs) ms" : "—",
                baselineText: baseHRV.map { String(format: "avg %.0f", $0) } ?? "Calibrating",
                status: hrvStatus,
                sfSymbol: "waveform.path.ecg"
            ),
            HealthMonitorMetric(
                title: "RHR",
                valueText: day.restingHR > 0 ? "\(day.restingHR) bpm" : "—",
                baselineText: baseRHR.map { String(format: "avg %.0f", $0) } ?? "Calibrating",
                status: rhrStatus,
                sfSymbol: "heart.fill"
            ),
            HealthMonitorMetric(
                title: "SpO₂",
                valueText: day.avgSpO2 > 0 ? String(format: "%.1f%%", day.avgSpO2) : "—",
                baselineText: baseSpO2.map { String(format: "avg %.1f%%", $0) } ?? "Calibrating",
                status: spo2Status,
                sfSymbol: "drop.fill"
            ),
            HealthMonitorMetric(
                title: "SKIN TEMP",
                valueText: (day.skinTempC ?? 0) > 0 ? String(format: "%.1f°C", day.skinTempC ?? 0) : "—",
                baselineText: baseTemp.map { String(format: "avg %.1f°", $0) } ?? "Calibrating",
                status: tempStatus,
                sfSymbol: "thermometer.medium"
            ),
            HealthMonitorMetric(
                title: "STEPS",
                valueText: "\(day.steps)",
                baselineText: baseSteps.map { String(format: "avg %.0f", $0) } ?? "Calibrating",
                status: stepsStatus,
                sfSymbol: "figure.walk"
            ),
            sixthMetric
        ]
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
