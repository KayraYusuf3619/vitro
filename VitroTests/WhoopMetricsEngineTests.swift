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
    }
}
