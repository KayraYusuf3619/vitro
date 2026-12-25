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

    /// Computes Recovery (1–99%) from overnight HRV, RHR, Sleep Performance, and SpO2 vs personal baselines.
    static func computeRecovery(
        hrvMs: Int,
        baselineHRV: Double,
        restingHR: Int,
        baselineRHR: Double,
        sleepPerformance: Int,
        avgSpO2: Double
    ) -> Int {
        let safeBaseHRV = max(20.0, baselineHRV)
        let safeBaseRHR = max(40.0, baselineRHR)

        // HRV deviation (strongest WHOOP-like driver: ~50% weight)
        let hrvRatio = (Double(hrvMs) - safeBaseHRV) / safeBaseHRV
        let hrvScore = clamp(65.0 + hrvRatio * 110.0, min: 1.0, max: 99.0)

        // RHR deviation (lower RHR = better recovery: ~25% weight)
        let rhrDelta = safeBaseRHR - Double(restingHR)
        let rhrScore = clamp(65.0 + rhrDelta * 4.5, min: 1.0, max: 99.0)

        // Sleep performance (~20% weight)
        let sleepScore = clamp(Double(sleepPerformance), min: 1.0, max: 100.0)

        // SpO2 adjustment (~5% weight / penalty if low)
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

        let weighted = hrvScore * 0.50 + rhrScore * 0.25 + sleepScore * 0.20 + spo2Score * 0.05
        return Int(clamp(weighted.rounded(), min: 1.0, max: 99.0))
    }

    /// Computes logarithmic Day Strain on WHOOP's 0.0–21.0 scale from heart-rate samples.
    /// Each sample represents approximately `minutesPerSample` minutes of effort.
    static func computeStrain(
        heartRates: [Int],
        maxHR: Int,
        minutesPerSample: Double = 1.0
    ) -> Double {
        let valid = heartRates.filter { $0 >= 35 && $0 <= 230 }
        guard !valid.isEmpty else { return 0.0 }
        let safeMax = Double(max(130, maxHR))

        var load = 0.0
        for bpm in valid {
            let pct = Double(bpm) / safeMax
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
            load += weight * minutesPerSample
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
        let safeMax = Double(max(130, maxHR))
        var counts = [0.0, 0.0, 0.0, 0.0, 0.0]

        for bpm in heartRates where bpm >= 40 && bpm <= 230 {
            let pct = Double(bpm) / safeMax
            if pct >= 0.90 { counts[4] += minutesPerSample }
            else if pct >= 0.80 { counts[3] += minutesPerSample }
            else if pct >= 0.70 { counts[2] += minutesPerSample }
            else if pct >= 0.60 { counts[1] += minutesPerSample }
            else if pct >= 0.50 { counts[0] += minutesPerSample }
        }

        let total = max(1.0, counts.reduce(0, +))
        let specs: [(Int, String, String)] = [
            (1, "RESTORATIVE", "50–60%"),
            (2, "LIGHT", "60–70%"),
            (3, "AEROBIC", "70–80%"),
            (4, "THRESHOLD", "80–90%"),
            (5, "ALL-OUT", "90–100%")
        ]
        return specs.enumerated().map { idx, spec in
            let lo = Int((safeMax * Double(4 + idx) * 0.1).rounded())
            let hi = Int((safeMax * Double(5 + idx) * 0.1).rounded())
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

    /// Evaluates 5 WHOOP Health Monitor metrics against rolling baseline.
    static func buildHealthMonitor(for day: DailySummary, history: [DailySummary]) -> [HealthMonitorMetric] {
        let prior = history.filter { $0.dateKey != day.dateKey }
        let baseHRV = average(prior.map { Double($0.hrvMs) }) ?? Double(day.hrvMs)
        let baseRHR = average(prior.map { Double($0.restingHR) }) ?? Double(day.restingHR)
        let baseSpO2 = average(prior.map { $0.avgSpO2 }) ?? day.avgSpO2
        let baseTemp = average(prior.compactMap { $0.skinTempC }) ?? (day.skinTempC ?? 36.4)
        let baseSteps = average(prior.map { Double($0.steps) }) ?? Double(max(1, day.steps))

        let hrvStatus: MetricRangeStatus = {
            if Double(day.hrvMs) < baseHRV * 0.82 { return .low }
            if Double(day.hrvMs) > baseHRV * 1.25 { return .elevated }
            return .withinRange
        }()

        let rhrStatus: MetricRangeStatus = {
            if Double(day.restingHR) > baseRHR + 5.0 { return .elevated }
            if Double(day.restingHR) < baseRHR - 6.0 { return .low }
            return .withinRange
        }()

        let spo2Status: MetricRangeStatus = day.avgSpO2 < 94.0 ? .low : .withinRange

        let tempValue = day.skinTempC ?? 36.4
        let tempStatus: MetricRangeStatus = {
            if abs(tempValue - baseTemp) > 0.6 { return tempValue > baseTemp ? .elevated : .low }
            return .withinRange
        }()

        let stepsStatus: MetricRangeStatus = Double(day.steps) < baseSteps * 0.45 ? .low : .withinRange

        return [
            HealthMonitorMetric(
                title: "HRV",
                valueText: "\(day.hrvMs) ms",
                baselineText: String(format: "avg %.0f", baseHRV),
                status: hrvStatus,
                sfSymbol: "waveform.path.ecg"
            ),
            HealthMonitorMetric(
                title: "RHR",
                valueText: "\(day.restingHR) bpm",
                baselineText: String(format: "avg %.0f", baseRHR),
                status: rhrStatus,
                sfSymbol: "heart.fill"
            ),
            HealthMonitorMetric(
                title: "SpO₂",
                valueText: String(format: "%.1f%%", day.avgSpO2),
                baselineText: String(format: "avg %.1f%%", baseSpO2),
                status: spo2Status,
                sfSymbol: "lungs.fill"
            ),
            HealthMonitorMetric(
                title: "SKIN TEMP",
                valueText: String(format: "%.1f°C", tempValue),
                baselineText: String(format: "avg %.1f°", baseTemp),
                status: tempStatus,
                sfSymbol: "thermometer.medium"
            ),
            HealthMonitorMetric(
                title: "STEPS",
                valueText: "\(day.steps)",
                baselineText: String(format: "avg %.0f", baseSteps),
                status: stepsStatus,
                sfSymbol: "figure.walk"
            )
        ]
    }

    static func rollingAverageHRV(_ history: [DailySummary], excluding dateKey: String) -> Double {
        average(history.filter { $0.dateKey != dateKey }.map { Double($0.hrvMs) }) ?? 62.0
    }

    static func rollingAverageRHR(_ history: [DailySummary], excluding dateKey: String) -> Double {
        average(history.filter { $0.dateKey != dateKey }.map { Double($0.restingHR) }) ?? 55.0
    }

    private static func average(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func clamp(_ v: Double, min lo: Double, max hi: Double) -> Double {
        Swift.max(lo, Swift.min(hi, v))
    }
}
