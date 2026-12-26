import XCTest
@testable import Vitro

final class WhoopMetricsEngineTests: XCTestCase {

    func testRecoveryZonesBoundaries() {
        XCTAssertEqual(WhoopMetricsEngine.recoveryZone(for: 90), .green)
        XCTAssertEqual(WhoopMetricsEngine.recoveryZone(for: 67), .green)
        XCTAssertEqual(WhoopMetricsEngine.recoveryZone(for: 66), .yellow)
        XCTAssertEqual(WhoopMetricsEngine.recoveryZone(for: 34), .yellow)
        XCTAssertEqual(WhoopMetricsEngine.recoveryZone(for: 33), .red)
        XCTAssertEqual(WhoopMetricsEngine.recoveryZone(for: 10), .red)
    }

    func testRecoveryScoreHigherWhenHRVUpAndRHRDown() {
        let high = WhoopMetricsEngine.computeRecovery(
            hrvMs: 85, baselineHRV: 62,
            restingHR: 49, baselineRHR: 56,
            sleepPerformance: 96, avgSpO2: 98.0
        )
        let low = WhoopMetricsEngine.computeRecovery(
            hrvMs: 38, baselineHRV: 62,
            restingHR: 64, baselineRHR: 56,
            sleepPerformance: 62, avgSpO2: 94.0
        )
        XCTAssertGreaterThanOrEqual(high, 67)
        XCTAssertLessThanOrEqual(low, 40)
    }

    func testStrainBoundsAndMonotonicity() {
        let rest = WhoopMetricsEngine.computeStrain(heartRates: Array(repeating: 60, count: 30), maxHR: 193)
        let moderate = WhoopMetricsEngine.computeStrain(heartRates: Array(repeating: 145, count: 40), maxHR: 193)
        let extreme = WhoopMetricsEngine.computeStrain(heartRates: Array(repeating: 185, count: 180), maxHR: 193)

        XCTAssertGreaterThanOrEqual(rest, 0.0)
        XCTAssertGreaterThan(moderate, rest)
        XCTAssertGreaterThan(extreme, moderate)
        XCTAssertLessThanOrEqual(extreme, 21.0)
    }

    func testOptimalStrainRangeScalesWithRecovery() {
        let green = WhoopMetricsEngine.optimalStrainRange(for: 88)
        let red = WhoopMetricsEngine.optimalStrainRange(for: 22)
        XCTAssertGreaterThan(green.low, red.high)
    }

    func testHRZoneDistribution() {
        let hrs = Array(repeating: 150, count: 20) // ~78% of 193 -> Zone 3
        let zones = WhoopMetricsEngine.computeHRZones(heartRates: hrs, maxHR: 193, minutesPerSample: 1.0)
        XCTAssertEqual(zones.count, 5)
        XCTAssertEqual(zones[2].zone, 3)
        XCTAssertEqual(zones[2].minutes, 20)
        XCTAssertEqual(zones[0].rangeText, "97–116 bpm")
        XCTAssertEqual(zones[4].rangeText, "174–193 bpm")
    }

    func testRecoveryWithoutSleepDataRenormalizesWeights() {
        let high = WhoopMetricsEngine.computeRecovery(
            hrvMs: 85, baselineHRV: 62,
            restingHR: 49, baselineRHR: 56,
            sleepPerformance: nil, avgSpO2: 98.0
        )
        let low = WhoopMetricsEngine.computeRecovery(
            hrvMs: 38, baselineHRV: 62,
            restingHR: 64, baselineRHR: 56,
            sleepPerformance: nil, avgSpO2: 94.0
        )
        XCTAssertGreaterThanOrEqual(high, 67)
        XCTAssertLessThanOrEqual(low, 40)
    }

    func testZeroBaselinePriorDaysIgnoredAndHealthMonitorCalibrating() {
        let emptyPrior = DailySummary(
            dateKey: "2026-12-24",
            recoveryScore: 0,
            recoveryZone: .yellow,
            sleepPerformance: 0,
            dayStrain: 0,
            optimalStrainLow: 0,
            optimalStrainHigh: 0,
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
            journal: JournalEntry(dateKey: "2026-12-24")
        )
        let today = DailySummary(
            dateKey: "2026-12-25",
            recoveryScore: 65,
            recoveryZone: .yellow,
            sleepPerformance: 0,
            dayStrain: 4.2,
            optimalStrainLow: 10.0,
            optimalStrainHigh: 13.0,
            restingHR: 60,
            hrvMs: 74,
            avgSpO2: 97.0,
            skinTempC: 34.2,
            steps: 500,
            calories: 180,
            distanceMeters: 350,
            sleepSession: nil,
            originRecords: [],
            workouts: [],
            journal: JournalEntry(dateKey: "2026-12-25")
        )

        XCTAssertNil(WhoopMetricsEngine.rollingAverageHRV([emptyPrior, today], excluding: today.dateKey))
        XCTAssertNil(WhoopMetricsEngine.rollingAverageRHR([emptyPrior, today], excluding: today.dateKey))

        let metrics = WhoopMetricsEngine.buildHealthMonitor(for: today, history: [emptyPrior, today])
        XCTAssertEqual(metrics.count, 6)
        XCTAssertEqual(metrics[0].baselineText, "Calibrating")
        XCTAssertEqual(metrics[1].baselineText, "Calibrating")
        XCTAssertEqual(metrics[2].title, "Blood Oxygen (SpO₂)")
        XCTAssertEqual(metrics[5].title, "Calories")
        XCTAssertTrue(metrics.allSatisfy { $0.status == .withinRange })
    }

    func testFiveMinuteOriginRecordWeighting() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        // Each 5-min VITRO record holds only 1 valid HR value in zone 3 (150 bpm for maxHR=193)
        let records = (0..<6).map { i in
            OriginIntervalRecord(
                timestamp: base.addingTimeInterval(Double(i * 300)),
                heartRates: [150, 0, 0, 0, 0],
                steps: 100,
                movement: 10,
                distanceMeters: 70,
                calories: 25,
                spo2: 98,
                hrvMs: 74,
                bodyTempC: 36.4,
                surfaceTempC: 34.2,
                stress: 20,
                worn: true
            )
        }
        let zones = WhoopMetricsEngine.computeHRZones(from: records, maxHR: 193)
        XCTAssertEqual(zones[2].minutes, 30)

        let weightedStrain = WhoopMetricsEngine.computeStrain(from: records, maxHR: 193)
        let rawOneMinStrain = WhoopMetricsEngine.computeStrain(
            heartRates: records.flatMap { $0.heartRates },
            maxHR: 193,
            minutesPerSample: 1.0
        )
        XCTAssertGreaterThan(weightedStrain, rawOneMinStrain)

        let stress = WhoopMetricsEngine.computeStressMonitor(for: DailySummary(
            dateKey: "2026-12-25",
            recoveryScore: 68,
            recoveryZone: .green,
            sleepPerformance: 0,
            dayStrain: weightedStrain,
            optimalStrainLow: 13.5,
            optimalStrainHigh: 17.1,
            restingHR: 62,
            hrvMs: 74,
            avgSpO2: 97.5,
            skinTempC: 34.2,
            steps: 600,
            calories: 150,
            distanceMeters: 420,
            sleepSession: nil,
            originRecords: records,
            workouts: [],
            journal: JournalEntry(dateKey: "2026-12-25")
        ))
        XCTAssertEqual(stress.level, "LOW")
        XCTAssertGreaterThan(stress.score, 0.0)
        XCTAssertLessThan(stress.score, 1.0)
        XCTAssertEqual(stress.points.count, 6)
    }
}
