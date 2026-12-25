import XCTest
@testable import Vitro

final class VitroProtocolTests: XCTestCase {

    func testAuthCommandEncoding20Bytes() {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 25
        comps.hour = 18
        comps.minute = 30
        comps.second = 45
        let tz = TimeZone(secondsFromGMT: 4 * 3600)!
        var cal = Calendar.current
        cal.timeZone = tz
        let date = cal.date(from: comps)!

        let cmd = VitroProtocol.makeAuthCommand(date: date, timeZone: tz, isInitialPair: false)
        XCTAssertEqual(cmd.count, 20)
        XCTAssertEqual(cmd[0], 0xA1)
        XCTAssertEqual(cmd[1], 0x00)
        XCTAssertEqual(cmd[2], 0x00)
        XCTAssertEqual(cmd[3], 0x00)
        XCTAssertEqual(cmd[4], 0x07) // 2026 = 0x07EA
        XCTAssertEqual(cmd[5], 0xEA)
        XCTAssertEqual(cmd[6], 12)
        XCTAssertEqual(cmd[7], 25)
        XCTAssertEqual(cmd[8], 18)
        XCTAssertEqual(cmd[9], 30)
        XCTAssertEqual(cmd[10], 45)
        XCTAssertEqual(cmd[12], 0x01)
        XCTAssertEqual(cmd[13], 0x10) // UTC+4 = 16 quarter-hours
    }

    func testExtractMacFromVitroAdvertisement() {
        // Synthetic sample bytes matching VITRO F8F8 little-endian MAC advertising format
        let raw = Data([0xF8, 0xF8, 0xFF, 0xEE, 0xDD, 0xCC, 0xBB, 0xAA, 0xA1, 0x00])
        XCTAssertEqual(VitroProtocol.extractMac(fromManufacturerData: raw), "AA:BB:CC:DD:EE:FF")
    }

    func testBatteryResponseDecode() {
        let frame = Data([
            0xA0, 0x01, 0x00, 0x00, 0x00, 0x01, 84, 0x01,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        ])
        let event = VitroProtocol.decode(frame)
        guard case .battery(let bat) = event else {
            return XCTFail("Expected battery event")
        }
        XCTAssertEqual(bat.powerMode, .charging)
        XCTAssertTrue(bat.isPercent)
        XCTAssertEqual(bat.value, 84)
        XCTAssertFalse(bat.isLowVoltage)
    }

    func testStepsSummaryDecodeLittleEndian() {
        // steps = 9500 (0x0000251C), dist = 7200 (0x00001C20), kcal = 420 (0x000001A4)
        let frame = Data([
            0xD8, 0x00,
            0x1C, 0x25, 0x00, 0x00,
            0x20, 0x1C, 0x00, 0x00,
            0xA4, 0x01, 0x00, 0x00,
            0, 0, 0, 0, 0, 0
        ])
        guard case .summary(let s) = VitroProtocol.decode(frame) else {
            return XCTFail("Expected summary event")
        }
        XCTAssertEqual(s.dayOffset, 0)
        XCTAssertEqual(s.steps, 9500)
        XCTAssertEqual(s.distanceMeters, 7200)
        XCTAssertEqual(s.calories, 420)
    }

    func testLiveHeartRateAndNotWorn() {
        let worn = VitroProtocol.decode(Data([0xD0, 72, 0x00, 0x00, 0x00, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
        guard case .liveHR(let hr) = worn else { return XCTFail("Expected liveHR") }
        XCTAssertEqual(hr.bpm, 72)
        XCTAssertTrue(hr.isWorn)

        let off = VitroProtocol.decode(Data([0xD0, 0x01, 0x00, 0x00, 0x00, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
        guard case .liveHR(let hrOff) = off else { return XCTFail("Expected liveHR") }
        XCTAssertFalse(hrOff.isWorn)
    }

    func testLiveSpO2Decode() {
        let pkt = VitroProtocol.decode(Data([0x80, 0x01, 0x00, 98, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
        guard case .liveSpO2(let o2) = pkt else { return XCTFail("Expected liveSpO2") }
        XCTAssertEqual(o2.percent, 98)
        XCTAssertTrue(o2.isWorn)
        XCTAssertFalse(o2.isBusy)
    }

    func testOriginTLVRecordDecode() {
        let bytes: [UInt8] = [
            0xB1, 0x04, 12, 25, 14, 30,
            0xB2, 0x0A, 0x00, 0xFA, 0x00, 0x20, 0x00, 0xBE, 0x00, 0x0F, 0x00, 0x00,
            0xB4, 0x05, 68, 70, 72, 69, 71,
            0xB9, 0x05, 97, 98, 97, 98, 97,
            0xC3, 0x04, 0x48, 0x01, 0x6C, 0x01 // surface 32.8C, body 36.4C
        ]
        let rec = VitroProtocol.parseOriginRecord(bytes)
        XCTAssertNotNil(rec)
        XCTAssertEqual(rec?.steps, 250)
        XCTAssertEqual(rec?.distanceMeters, 190)
        XCTAssertEqual(rec?.calories, 15)
        XCTAssertEqual(rec?.avgHeartRate, 70)
        XCTAssertEqual(rec?.spo2, 97)
        XCTAssertEqual(rec?.bodyTempC ?? 0, 36.4, accuracy: 0.01)
        XCTAssertEqual(rec?.surfaceTempC ?? 0, 32.8, accuracy: 0.01)
        XCTAssertTrue(rec?.worn ?? false)
    }

    func testOriginEndSentinel() {
        // Real end sentinel captured from VITRO fw 00.42.07.00-5875
        let frame = Data([
            0xDF, 0xFF, 0xFF, 0xDD, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        ])
        guard case .originChunk(let chunk) = VitroProtocol.decode(frame) else {
            return XCTFail("Expected originChunk")
        }
        XCTAssertTrue(chunk.isEndSentinel)
    }

    func testRealHardwareAuthBatterySummaryAndSteps() {
        // Real 0xA1 RX from physical VITRO
        let authFrame = Data([
            0xA1, 0x00, 0x00, 0x06, 0x16, 0xF3, 0x00, 0x42, 0x07, 0x00,
            0x00, 0x01, 0xFF, 0xEE, 0xDD, 0xCC, 0xBB, 0xAA, 0x00, 0x00
        ])
        guard case .auth(let auth) = VitroProtocol.decode(authFrame) else {
            return XCTFail("Expected auth")
        }
        XCTAssertTrue(auth.isVerified)
        XCTAssertEqual(auth.firmwareVersion, "00.42.07.00-5875")
        XCTAssertEqual(auth.macAddress, "AA:BB:CC:DD:EE:FF")

        // Real 0xA0 RX (70% normal)
        let batFrame = Data([
            0xA0, 0x00, 0x00, 0x00, 0x46, 0x01, 0x46, 0x01, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        ])
        guard case .battery(let bat) = VitroProtocol.decode(batFrame) else {
            return XCTFail("Expected battery")
        }
        XCTAssertEqual(bat.value, 70)
        XCTAssertTrue(bat.isPercent)
        XCTAssertEqual(bat.powerMode, .normal)

        // Real 0xD8 RX (352 steps, 249m, 169 kcal)
        let sumFrame = Data([
            0xD8, 0x00, 0x60, 0x01, 0x00, 0x00, 0xF9, 0x00, 0x00, 0x00,
            0xA9, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        ])
        guard case .summary(let s) = VitroProtocol.decode(sumFrame) else {
            return XCTFail("Expected summary")
        }
        XCTAssertEqual(s.steps, 352)
        XCTAssertEqual(s.distanceMeters, 249)
        XCTAssertEqual(s.calories, 169)

        // Real 0xA8 RX (352 steps BE)
        let stepFrame = Data([
            0xA8, 0x00, 0x00, 0x01, 0x60, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        ])
        guard case .steps(let day, let steps) = VitroProtocol.decode(stepFrame) else {
            return XCTFail("Expected steps")
        }
        XCTAssertEqual(day, 0)
        XCTAssertEqual(steps, 352)
    }

    func testRealHardwareWornOriginAndZeroTempGuard() {
        // Real worn record fields from VITRO pkg=151 (HR=68, SpO2=98%, HRV RR50=[90,82,84,77], C3 empty)
        let wornBytes: [UInt8] = [
            0xB1, 0x04, 0x0C, 0x19, 0x0C, 0x1E,
            0xB2, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4A, 0x00,
            0xB4, 0x05, 0x44, 0x00, 0x00, 0x00, 0x00,
            0xB7, 0x06, 0x00, 0xFF, 0x5A, 0x52, 0x54, 0x4D,
            0xB9, 0x05, 0x62, 0x00, 0x00, 0x00, 0x00,
            0xC1, 0x01, 0x0D,
            0xC3, 0x04, 0x00, 0x00, 0x00, 0x00
        ]
        let rec = VitroProtocol.parseOriginRecord(wornBytes)
        XCTAssertNotNil(rec)
        XCTAssertTrue(rec?.worn ?? false)
        XCTAssertEqual(rec?.avgHeartRate, 68)
        XCTAssertEqual(rec?.spo2, 98)
        XCTAssertEqual(rec?.stress, 13)
        XCTAssertNil(rec?.bodyTempC)
        XCTAssertNil(rec?.surfaceTempC)
        XCTAssertNotNil(rec?.hrvMs)

        // Real off-wrist record B2[9] = 0x02
        let offBytes: [UInt8] = [
            0xB1, 0x04, 0x0C, 0x19, 0x00, 0x00,
            0xB2, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4A, 0x02,
            0xC3, 0x04, 0x56, 0x01, 0x6B, 0x01 // pkg=199: 34.2C surface, 36.3C body
        ]
        let offRec = VitroProtocol.parseOriginRecord(offBytes)
        XCTAssertFalse(offRec?.worn ?? true)
        XCTAssertEqual(offRec?.surfaceTempC ?? 0, 34.2, accuracy: 0.01)
        XCTAssertEqual(offRec?.bodyTempC ?? 0, 36.3, accuracy: 0.01)
    }
}
