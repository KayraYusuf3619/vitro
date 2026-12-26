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

    func testECGStartStopAndCapabilitiesDecode() {
        let start = VitroProtocol.makeECGMeasureCommand(start: true)
        XCTAssertEqual(start.count, 20)
        XCTAssertEqual(Array(start.prefix(5)), [0x93, 0x01, 0x01, 0x01, 0x00])

        let stop = VitroProtocol.makeECGMeasureCommand(start: false)
        XCTAssertEqual(Array(stop.prefix(5)), [0x93, 0x01, 0x02, 0x01, 0x00])

        // Real 0xA7 package 2 captured from VITRO fw 00.42.07.00-5875 (ecgType = 0x0B = 11)
        let capPkg2 = Data([
            0xA7, 0x00, 0x03, 0x04, 0x00, 0x03, 0x00, 0x00, 0x03, 0x00,
            0x05, 0x01, 0x00, 0x01, 0x02, 0x0B, 0x05, 0x00, 0x01, 0x02
        ])
        guard case .capabilities(let cap) = VitroProtocol.decode(capPkg2) else {
            return XCTFail("Expected capabilities")
        }
        XCTAssertEqual(cap.packageNumber, 2)
        XCTAssertEqual(cap.ecgType, 11)
    }

    func testECGStatusAndADC24BitUnpack() {
        // dataType = 0x00 (250 Hz)
        let cfg = Data([0x93, 0x01, 0x01, 0x00, 0xFA, 0x00, 0x00, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5])
        guard case .ecgStatus(let st0) = VitroProtocol.decode(cfg) else {
            return XCTFail("Expected ecgStatus cfg")
        }
        XCTAssertEqual(st0.samplingRateHz, 250)
        XCTAssertEqual(st0.progress, 5)

        // dataType = 0x01 (live HR=68, HRV=74, BR=14, leadOn=0, QTc=400 = 0x0190)
        let live = Data([0x93, 0x01, 0x01, 0x01, 0x00, 68, 68, 74, 0, 0, 14, 14, 0, 0, 0x90, 0x01, 0, 0, 0, 45])
        guard case .ecgStatus(let st1) = VitroProtocol.decode(live) else {
            return XCTFail("Expected ecgStatus live")
        }
        XCTAssertEqual(st1.heartRate, 68)
        XCTAssertEqual(st1.hrvMs, 74)
        XCTAssertEqual(st1.respiratoryRate, 14)
        XCTAssertEqual(st1.qtcMs, 400)
        XCTAssertFalse(st1.leadOff)
        XCTAssertEqual(st1.progress, 45)

        // dataType = 0x04 completion + final diagnostic buffer
        let complete = Data([0x93, 0x01, 0x01, 0x04, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 100])
        guard case .ecgStatus(let st4) = VitroProtocol.decode(complete) else {
            return XCTFail("Expected ecgStatus complete")
        }
        XCTAssertTrue(st4.isComplete)
        let diag = VitroProtocol.parseECGFinalDiagnosticBuffer([0x00, 0, 0, 0, 0, 0, 0, 0, 0, 64, 15, 72, 0x8A, 0x01])
        XCTAssertFalse(diag.leadOff)
        XCTAssertEqual(diag.heartRate, 64)
        XCTAssertEqual(diag.respiratoryRate, 15)
        XCTAssertEqual(diag.hrvMs, 72)
        XCTAssertEqual(diag.qtcMs, 394)

        // 0x88 raw ADC packet: positive sample (+131072 => +90 mV? wait: 131072 * 1000 * 1.8 / (20 * 131072) = 90.0 mV)
        // sentinel 0xFFFFFF (must skip), negative sample (-1000 => ~ -0.6866 mV)
        let adc = Data([
            0x88,
            0x00, 0x03, 0xE8, // +1000
            0xFF, 0xFF, 0xFF, // sentinel -> skipped
            0xFF, 0xFC, 0x18, // -1000 two's complement
            0x00, 0x00, 0x00, 0x00 // 4-byte trailer
        ])
        let mvs = VitroProtocol.parseECGADCPacket(adc, ecgType: 11)
        XCTAssertEqual(mvs.count, 2)
        XCTAssertGreaterThan(mvs[0], 0)
        XCTAssertLessThan(mvs[1], 0)
        XCTAssertEqual(mvs[0], -mvs[1], accuracy: 0.0001)
    }

    func testAlarmCRC16AndRoundTripEncodingDecoding() {
        // Standard CRC-16/MODBUS check vector "123456789" == 0x4B37
        let vec = Array("123456789".utf8)
        XCTAssertEqual(VitroProtocol.crc16Modbus(vec), 0x4B37)

        let alarm = VitroAlarm(
            bandAlarmId: 3,
            hour: 7,
            minute: 30,
            isEnabled: true,
            repeatWeekdays: [1, 2, 3, 4, 5],
            label: "Gym Wake"
        )
        XCTAssertEqual(alarm.repeatMask, 0x1F)
        XCTAssertEqual(VitroAlarm.weekdays(fromMask: 0x1F), [1, 2, 3, 4, 5])

        let frame = VitroProtocol.makeSetAlarmCommand(alarm)
        XCTAssertEqual(frame[0], 0xB9)
        XCTAssertEqual(frame[1], 0x02)
        XCTAssertEqual(frame[4], 0xA0)
        XCTAssertEqual(frame[5], 0x02)
        XCTAssertGreaterThan(frame.count, 20) // variable-length, NOT truncated

        // Simulate read response (0xB9 0x03 0x01 0x01 <payload>)
        var rxBytes = [UInt8](frame)
        rxBytes[1] = 0x03
        guard case .alarms(let decoded) = VitroProtocol.decode(Data(rxBytes)) else {
            return XCTFail("Expected alarms event")
        }
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].bandAlarmId, 3)
        XCTAssertEqual(decoded[0].hour, 7)
        XCTAssertEqual(decoded[0].minute, 30)
        XCTAssertTrue(decoded[0].isEnabled)
        XCTAssertEqual(decoded[0].repeatWeekdays, [1, 2, 3, 4, 5])
        XCTAssertEqual(decoded[0].label, "Gym Wake")
    }

    func testBackwardCompatibleDeviceInfoDecoding() throws {
        // Legacy JSON missing ecgType must decode cleanly with default ecgType = 11
        let legacyJSON = """
        {"name":"VITRO","macAddress":"","firmwareVersion":"00.42.07.00-5875","deviceNumber":5875,"powerMode":"normal","isLowVoltage":false,"rssi":-60,"autoHRMonitoring":true,"autoHRVMonitoring":true,"autoSpO2Monitoring":false,"autoTempMonitoring":true,"wearDetectionEnabled":false}
        """.data(using: .utf8)!
        let info = try JSONDecoder().decode(BandDeviceInfo.self, from: legacyJSON)
        XCTAssertEqual(info.ecgType, 11)
        XCTAssertEqual(info.firmwareVersion, "00.42.07.00-5875")
    }

    @MainActor
    func testCoachProviderDetectionAndAnonymizedContext() {
        XCTAssertEqual(AICoachService.detectProvider(forKey: "AIzaSyExample"), .gemini)
        XCTAssertEqual(AICoachService.detectProvider(forKey: "sk-ant-api03-xyz"), .anthropic)
        XCTAssertEqual(AICoachService.detectProvider(forKey: "gsk_example123"), .groq)
        XCTAssertEqual(AICoachService.detectProvider(forKey: "sk-or-v1-abc"), .openrouter)
        XCTAssertEqual(AICoachService.detectProvider(forKey: "sk-proj-abc"), .openai)

        let store = LocalHealthStore()
        store.deviceInfo.macAddress = "AA:BB:CC:DD:EE:FF"
        store.deviceInfo.deviceNumber = 5875
        let context = AICoachService.buildPhysiologyContext(store: store)
        XCTAssertTrue(context.contains("Recovery:"))
        XCTAssertTrue(context.contains("HRV:"))
        XCTAssertFalse(context.contains("AA:BB:CC:DD:EE:FF"))
        XCTAssertFalse(context.contains("5875"))
    }

    func testIOSClockSyncURLParser() {
        let url = URL(string: "vitro://sync-alarms?items=07:30|1|31|Wake,09:00|0|96|Weekend")!
        let parsed = IOSAlarmSyncManager.parseClockSyncURL(url)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].hour, 7)
        XCTAssertEqual(parsed[0].minute, 30)
        XCTAssertTrue(parsed[0].isEnabled)
        XCTAssertEqual(parsed[0].repeatWeekdays, [1, 2, 3, 4, 5])
        XCTAssertEqual(parsed[0].label, "Wake")
        XCTAssertEqual(parsed[1].hour, 9)
        XCTAssertFalse(parsed[1].isEnabled)
        XCTAssertEqual(parsed[1].repeatWeekdays, [6, 7])
        XCTAssertEqual(parsed[1].label, "Weekend")
    }

    func testBodyCompositionCommandCapabilitiesAnd14MetricDecode() {
        let startCmd = VitroProtocol.makeBodyCompositionCommand(start: true)
        XCTAssertEqual(startCmd.count, 20)
        XCTAssertEqual(Array(startCmd.prefix(3)), [0x93, 0x04, 0x01])

        let stopCmd = VitroProtocol.makeBodyCompositionCommand(start: false)
        XCTAssertEqual(Array(stopCmd.prefix(3)), [0x93, 0x04, 0x02])

        // 0xA7 package 4 with bodyCompositionType = 1 at index 2
        var cap4 = [UInt8](repeating: 0, count: 20)
        cap4[0] = 0xA7
        cap4[2] = 0x01
        cap4[19] = 0x04
        guard case .capabilities(let cap) = VitroProtocol.decode(Data(cap4)) else {
            return XCTFail("Expected capabilities pkg 4")
        }
        XCTAssertEqual(cap.packageNumber, 4)
        XCTAssertEqual(cap.bodyCompositionType, 1)

        // Progress frame (0x93 0x04 0x01 0x00 progress=65 lead=0)
        let prog = Data([0x93, 0x04, 0x01, 0x00, 65, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        guard case .bodyComposition(let biaProg) = VitroProtocol.decode(prog) else {
            return XCTFail("Expected bodyComposition progress")
        }
        XCTAssertTrue(biaProg.isProgress)
        XCTAssertEqual(biaProg.progress, 65)
        XCTAssertFalse(biaProg.leadOff)

        // Build 30-byte buffer with 14 UInt16LE metrics (x10) starting at offset 2
        var buf: [UInt8] = [0xA1, 0x1C]
        let rawValues: [UInt16] = [
            241,  // BMI 24.1
            165,  // Body Fat 16.5%
            129,  // Fat Mass 12.9 kg
            651,  // Lean Mass 65.1 kg
            468,  // Muscle Rate 46.8%
            365,  // Muscle Mass 36.5 kg
            118,  // Subcutaneous Fat 11.8%
            584,  // Body Water 58.4%
            456,  // Water Mass 45.6 kg
            412,  // Skeletal Muscle 41.2%
            33,   // Bone Mass 3.3 kg
            174,  // Protein Rate 17.4%
            136,  // Protein Mass 13.6 kg
            17850 // BMR 1785.0 kcal
        ]
        for v in rawValues {
            buf.append(UInt8(v & 0xFF))
            buf.append(UInt8((v >> 8) & 0xFF))
        }
        guard let rec = VitroProtocol.parseBodyCompositionBuffer(buf) else {
            return XCTFail("Expected BodyCompositionRecord")
        }
        XCTAssertEqual(rec.bmi, 24.1, accuracy: 0.01)
        XCTAssertEqual(rec.bodyFatPercent, 16.5, accuracy: 0.01)
        XCTAssertEqual(rec.fatMassKg, 12.9, accuracy: 0.01)
        XCTAssertEqual(rec.leanBodyMassKg, 65.1, accuracy: 0.01)
        XCTAssertEqual(rec.muscleRatePercent, 46.8, accuracy: 0.01)
        XCTAssertEqual(rec.muscleMassKg, 36.5, accuracy: 0.01)
        XCTAssertEqual(rec.subcutaneousFatPercent, 11.8, accuracy: 0.01)
        XCTAssertEqual(rec.bodyWaterPercent, 58.4, accuracy: 0.01)
        XCTAssertEqual(rec.waterMassKg, 45.6, accuracy: 0.01)
        XCTAssertEqual(rec.skeletalMuscleRatePercent, 41.2, accuracy: 0.01)
        XCTAssertEqual(rec.boneMassKg, 3.3, accuracy: 0.01)
        XCTAssertEqual(rec.proteinRatePercent, 17.4, accuracy: 0.01)
        XCTAssertEqual(rec.proteinMassKg, 13.6, accuracy: 0.01)
        XCTAssertEqual(rec.basalMetabolicRateKcal, 1785.0, accuracy: 0.01)
    }

    @MainActor
    func testGeminiDefaultModelFormattingAndBIACoachContext() {
        XCTAssertEqual(AIProvider.gemini.defaultModel, "gemini-3.5-flash-lite")
        XCTAssertEqual(WhoopTheme.formatInt(10000), "10,000")
        XCTAssertEqual(WhoopTheme.formatInt(1850), "1,850")

        let store = LocalHealthStore()
        store.bodyCompositions = [LocalHealthStore.generateDemoBodyComposition(profile: store.profile)]
        store.deviceInfo.macAddress = "AA:BB:CC:DD:EE:FF"
        let ctx = AICoachService.buildPhysiologyContext(store: store)
        XCTAssertTrue(ctx.contains("LATEST BODY COMPOSITION"))
        XCTAssertTrue(ctx.contains("Body Fat"))
        XCTAssertFalse(ctx.contains("AA:BB:CC:DD:EE:FF"))
    }
}
