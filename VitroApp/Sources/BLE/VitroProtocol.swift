import Foundation

/// Pure-Swift clean-room implementation of the VITRO (Veepoo) BLE protocol.
/// Reference: docs/BLE_PROTOCOL.md
/// Zero third-party SDKs, zero network calls.
enum VitroProtocol {
    // MARK: - GATT UUIDs
    static let primaryServiceUUID = "F0080001-0451-4000-B000-000000000000"
    static let notifyCharacteristicUUID = "F0080002-0451-4000-B000-000000000000"
    static let writeCharacteristicUUID = "F0080003-0451-4000-B000-000000000000"
    static let ecgServiceUUID = "F0020001-0451-4000-B000-000000000000"
    static let ecgNotifyCharacteristicUUID = "F0020002-0451-4000-B000-000000000000"
    static let ecgWriteCharacteristicUUID = "F0020003-0451-4000-B000-000000000000"
    static let dialServiceUUID = "F0030001-0451-4000-B000-000000000000"
    static let advertisedServiceUUID = "FEE7"

    static let packetSize = 20

    // MARK: - Encoders

    static func pad(_ bytes: [UInt8]) -> Data {
        var frame = [UInt8](repeating: 0, count: packetSize)
        let count = min(bytes.count, packetSize)
        for i in 0..<count {
            frame[i] = bytes[i]
        }
        return Data(frame)
    }

    static func makeAuthCommand(date: Date = Date(), timeZone: TimeZone = .current, isInitialPair: Bool = false) -> Data {
        let cal = Calendar.current
        let c = cal.dateComponents(in: timeZone, from: date)
        let year = UInt16(max(2000, min(2099, c.year ?? 2026)))
        let tzQuarters = Int8(clamping: timeZone.secondsFromGMT(for: date) / 900)
        return pad([
            0xA1, 0x00, 0x00, 0x00,
            UInt8((year >> 8) & 0xFF), UInt8(year & 0xFF),
            UInt8(c.month ?? 1),
            UInt8(c.day ?? 1),
            UInt8(c.hour ?? 0),
            UInt8(c.minute ?? 0),
            UInt8(c.second ?? 0),
            0x00,
            isInitialPair ? 0x00 : 0x01,
            UInt8(bitPattern: tzQuarters)
        ])
    }

    static func makeTimeSyncCommand(date: Date = Date(), timeZone: TimeZone = .current, use24Hour: Bool = true) -> Data {
        let cal = Calendar.current
        let c = cal.dateComponents(in: timeZone, from: date)
        let year = UInt16(max(2000, min(2099, c.year ?? 2026)))
        return pad([
            0xA5,
            UInt8((year >> 8) & 0xFF), UInt8(year & 0xFF),
            UInt8(c.month ?? 1),
            UInt8(c.day ?? 1),
            UInt8(c.hour ?? 0),
            UInt8(c.minute ?? 0),
            UInt8(c.second ?? 0),
            use24Hour ? 0x01 : 0x02,
            0x00
        ])
    }

    static func makeReadTimeCommand() -> Data {
        pad([0xA6, 0x00])
    }

    static func makeBatteryCommand() -> Data {
        pad([0xA0, 0x00])
    }

    static func makeProfileCommand(_ profile: UserProfile) -> Data {
        let height = UInt8(clamping: profile.heightCm)
        let weight = UInt8(clamping: profile.weightKg)
        let age = UInt8(clamping: profile.age)
        let sex: UInt8 = profile.isMale ? 0x01 : 0x00
        let steps = UInt16(clamping: profile.stepGoal)
        let sleepMin = UInt16(clamping: profile.baseSleepNeedMinutes)
        return pad([
            0xA3, height, weight, age, sex,
            UInt8((steps >> 8) & 0xFF), UInt8(steps & 0xFF),
            UInt8((sleepMin >> 8) & 0xFF), UInt8(sleepMin & 0xFF)
        ])
    }

    static func makeStepsCommand(dayOffset: UInt8 = 0) -> Data {
        pad([0xA8, dayOffset])
    }

    static func makeSummaryCommand(dayOffset: UInt8 = 0) -> Data {
        pad([0xD8, dayOffset])
    }

    static func makeHeartRateMeasureCommand(start: Bool) -> Data {
        pad([0xD0, start ? 0x01 : 0x00])
    }

    static func makeSpO2MeasureCommand(start: Bool) -> Data {
        pad([0x80, start ? 0x01 : 0x02, 0x00])
    }

    static func makeTemperatureMeasureCommand(start: Bool) -> Data {
        pad([0x87, 0x01, start ? 0x01 : 0x02])
    }

    static func makeECGMeasureCommand(start: Bool) -> Data {
        pad([0x93, 0x01, start ? 0x01 : 0x02, 0x01, 0x00])
    }

    static func makeBodyCompositionCommand(start: Bool) -> Data {
        pad([0x93, 0x04, start ? 0x01 : 0x02])
    }

    static func makeReadAlarmsCommand() -> Data {
        pad([0xB9, 0x03])
    }

    /// Standard reflected CRC-16/MODBUS (init 0xFFFF, polynomial 0xA001).
    static func crc16Modbus(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                if (crc & 0x0001) != 0 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }

    static func makeSetAlarmCommand(_ alarm: VitroAlarm) -> Data {
        makeAlarmFrame(alarm, isDelete: false)
    }

    static func makeDeleteAlarmCommand(_ alarm: VitroAlarm) -> Data {
        makeAlarmFrame(alarm, isDelete: true)
    }

    private static func makeAlarmFrame(_ alarm: VitroAlarm, isDelete: Bool) -> Data {
        let labelBytes = Array(alarm.label.utf8.prefix(24))
        var inner: [UInt8] = [
            0xB1, 0x08,
            UInt8(clamping: alarm.bandAlarmId),
            alarm.isEnabled ? 0x01 : 0x00,
            alarm.repeatMask,
            UInt8(clamping: alarm.hour),
            UInt8(clamping: alarm.minute),
            isDelete ? 0x00 : 0x30,
            0x00, 0x00,
            0xB2, UInt8(labelBytes.count)
        ]
        inner.append(contentsOf: labelBytes)
        let a1Block: [UInt8] = [0xA1, UInt8(inner.count)] + inner
        let crc = crc16Modbus(a1Block)
        var full: [UInt8] = [
            0xB9, isDelete ? 0x01 : 0x02, 0x01, 0x01,
            0xA0, 0x02, UInt8(crc & 0xFF), UInt8((crc >> 8) & 0xFF)
        ]
        full.append(contentsOf: a1Block)
        if full.count < packetSize {
            full.append(contentsOf: [UInt8](repeating: 0x00, count: packetSize - full.count))
        }
        return Data(full)
    }

    static func makeFindBandCommand(start: Bool) -> Data {
        pad([0xB5, start ? 0x0A : 0x0B])
    }

    static func makeReadSwitchesCommand() -> Data {
        pad([0xB8, 0x02])
    }

    /// Echoes a previously received 20-byte `0xB8` package with byte `1` set to `0x01` and one switch updated.
    static func makeSwitchUpdateCommand(basePackage: [UInt8], index: Int, enabled: Bool) -> Data? {
        guard basePackage.count >= 20, index >= 2, index < 19 else { return nil }
        var modified = basePackage
        modified[1] = 0x01
        modified[index] = enabled ? 0x01 : 0x02
        return pad(modified)
    }

    static func makeSleepReadCommand(dayOffset: UInt8 = 0) -> Data {
        pad([0xE0, dayOffset])
    }

    static func makeOriginReadCommand(dayOffset: UInt8 = 0, packageIndex: UInt16 = 0) -> Data {
        let pkg = packageIndex &+ 1
        return pad([0xDF, UInt8(pkg & 0xFF), UInt8((pkg >> 8) & 0xFF), dayOffset, 0x00])
    }

    static func makeDisconnectCommand() -> Data {
        pad([0xAF, 0x00])
    }

    // MARK: - Advertising MAC Extraction

    static func extractMac(fromManufacturerData data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else { return nil }
        for i in 0...(bytes.count - 8) {
            if bytes[i] == 0xF8 && bytes[i + 1] == 0xF8 {
                let macBytes = Array(bytes[(i + 2)...(i + 7)].reversed())
                return macBytes.map { String(format: "%02X", $0) }.joined(separator: ":")
            }
        }
        return nil
    }

    static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    // MARK: - Decoded Events

    struct AuthResponse: Equatable {
        let ackCode: UInt8
        let isVerified: Bool
        let deviceNumber: Int
        let firmwareVersion: String
        let macAddress: String
        let wearFlagEnabled: Bool
    }

    struct BatteryResponse: Equatable {
        let powerMode: BandPowerMode
        let isPercent: Bool
        let value: Int
        let isLowVoltage: Bool
    }

    struct DailySummaryResponse: Equatable {
        let dayOffset: Int
        let steps: Int
        let distanceMeters: Int
        let calories: Int
    }

    struct LiveHRResponse: Equatable {
        let bpm: Int
        let heartState: Int
        let watchState: Int
        let isWorn: Bool
        let isBusy: Bool
    }

    struct LiveSpO2Response: Equatable {
        let percent: Int
        let state: Int
        let isWorn: Bool
        let isBusy: Bool
    }

    struct LiveTempResponse: Equatable {
        let progress: Int
        let bodyTempC: Double?
        let surfaceTempC: Double?
    }

    struct SwitchesPackage: Equatable {
        let packageNumber: Int
        let rawBytes: [UInt8]
        let autoHR: Bool
        let autoHRV: Bool
        let autoSpO2: Bool
        let autoTemp: Bool
    }

    struct RawSleepChunk: Equatable {
        let remaining: Int
        let isValid: Bool
        let dayOffset: Int
        let payload: [UInt8]
    }

    struct RawOriginChunk: Equatable {
        let isEndSentinel: Bool
        let packageNumber: Int
        let subIndex: Int
        let totalPackages: Int?
        let totalSubPackets: Int?
        let frameLength: Int?
        let payload: [UInt8]
    }

    struct CapabilitiesPackage: Equatable {
        let packageNumber: Int
        let ecgType: Int?
        let alarmClockType: Int?
        let bodyCompositionType: Int?
    }

    struct BIAChunkResponse: Equatable {
        let isProgress: Bool
        let progress: Int
        let leadOff: Bool
        let chunkIndex: Int?
        let chunkTotal: Int?
        let payload: [UInt8]
    }

    struct ECGStatusResponse: Equatable {
        let dataType: Int
        let progress: Int
        let samplingRateHz: Int?
        let heartRate: Int?
        let hrvMs: Int?
        let respiratoryRate: Int?
        let qtcMs: Int?
        let leadOff: Bool
        let isBusy: Bool
        let isComplete: Bool
        let diagChunkIndex: Int?
        let diagChunkTotal: Int?
        let diagPayload: [UInt8]
    }

    enum PacketEvent: Equatable {
        case auth(AuthResponse)
        case capabilities(CapabilitiesPackage)
        case timeSync(success: Bool)
        case battery(BatteryResponse)
        case profileSync(success: Bool)
        case steps(dayOffset: Int, steps: Int)
        case summary(DailySummaryResponse)
        case liveHR(LiveHRResponse)
        case liveSpO2(LiveSpO2Response)
        case liveTemp(LiveTempResponse)
        case ecgStatus(ECGStatusResponse)
        case ecgWaveform(Data)
        case bodyComposition(BIAChunkResponse)
        case switches(SwitchesPackage)
        case alarms([VitroAlarm])
        case alarmDeleted(bandId: Int)
        case alarmToggled(bandId: Int, enabled: Bool)
        case alarmAck(isDelete: Bool)
        case sleepChunk(RawSleepChunk)
        case originChunk(RawOriginChunk)
        case unknown(opcode: UInt8)
    }

    // MARK: - Single Packet Decoder

    static func decode(_ data: Data) -> PacketEvent {
        let b = [UInt8](data)
        guard let opcode = b.first else { return .unknown(opcode: 0) }

        switch opcode {
        case 0xA1 where b.count >= 20:
            let ack = b[3]
            let devId = (Int(b[4]) << 8) | Int(b[5])
            let fw = String(format: "%02X.%02X.%02X.%02X-%d", b[6], b[7], b[8], b[9], devId)
            let mac = (12...17).reversed().map { String(format: "%02X", b[$0]) }.joined(separator: ":")
            let verified = (ack == 1 || ack == 3 || ack == 5 || ack == 6)
            return .auth(AuthResponse(
                ackCode: ack,
                isVerified: verified,
                deviceNumber: devId,
                firmwareVersion: fw,
                macAddress: mac,
                wearFlagEnabled: b[19] == 1
            ))

        case 0xA7 where b.count >= 20:
            let pkg = Int(b[19])
            if pkg == 1 {
                return .capabilities(CapabilitiesPackage(packageNumber: 1, ecgType: nil, alarmClockType: Int(b[17]), bodyCompositionType: nil))
            } else if pkg == 2 {
                return .capabilities(CapabilitiesPackage(packageNumber: 2, ecgType: Int(b[15]), alarmClockType: nil, bodyCompositionType: nil))
            } else if pkg == 4 {
                return .capabilities(CapabilitiesPackage(packageNumber: 4, ecgType: nil, alarmClockType: nil, bodyCompositionType: Int(b[2])))
            }
            return .capabilities(CapabilitiesPackage(packageNumber: pkg, ecgType: nil, alarmClockType: nil, bodyCompositionType: nil))

        case 0x93 where b.count >= 6 && b[1] == 0x04:
            let dataType = b[3]
            if dataType == 0x00 {
                return .bodyComposition(BIAChunkResponse(
                    isProgress: true,
                    progress: Int(b[4]),
                    leadOff: b[5] != 0,
                    chunkIndex: nil,
                    chunkTotal: nil,
                    payload: []
                ))
            } else if dataType == 0x01 {
                return .bodyComposition(BIAChunkResponse(
                    isProgress: false,
                    progress: 100,
                    leadOff: false,
                    chunkIndex: Int(b[4]),
                    chunkTotal: Int(b[5]),
                    payload: Array(b[6..<min(20, b.count)])
                ))
            }
            return .unknown(opcode: 0x93)

        case 0x93 where b.count >= 20 && b[1] == 0x01:
            let dataType = Int(b[3])
            let progress = Int(b[19])
            switch dataType {
            case 0x00:
                let rate = Int(readUInt16LE(b, at: 4))
                return .ecgStatus(ECGStatusResponse(
                    dataType: 0,
                    progress: progress,
                    samplingRateHz: rate > 0 ? rate : nil,
                    heartRate: nil, hrvMs: nil, respiratoryRate: nil, qtcMs: nil,
                    leadOff: false, isBusy: false, isComplete: false,
                    diagChunkIndex: nil, diagChunkTotal: nil, diagPayload: []
                ))
            case 0x01:
                let wristStatus = Int(b[4])
                let hrVal = b[6] > 0 ? Int(b[6]) : (b[5] > 0 ? Int(b[5]) : nil)
                let hrvVal = (b[7] == 0xFF || b[7] == 0) ? nil : Int(b[7])
                let rrVal = b[11] > 0 ? Int(b[11]) : (b[10] > 0 ? Int(b[10]) : nil)
                let leadOff = (b[12] != 0)
                let qtcRaw = Int(readUInt16LE(b, at: 14))
                return .ecgStatus(ECGStatusResponse(
                    dataType: 1,
                    progress: progress,
                    samplingRateHz: nil,
                    heartRate: hrVal,
                    hrvMs: hrvVal,
                    respiratoryRate: rrVal,
                    qtcMs: qtcRaw > 0 ? qtcRaw : nil,
                    leadOff: leadOff,
                    isBusy: wristStatus != 0,
                    isComplete: false,
                    diagChunkIndex: nil, diagChunkTotal: nil, diagPayload: []
                ))
            case 0x02:
                let leadOff = (b[4] != 0)
                let hrVal = b[13] > 0 ? Int(b[13]) : nil
                let rrVal = b[14] > 0 ? Int(b[14]) : nil
                let hrvVal = (b[15] == 0xFF || b[15] == 0) ? nil : Int(b[15])
                let qtcRaw = Int(readUInt16LE(b, at: 16))
                return .ecgStatus(ECGStatusResponse(
                    dataType: 2,
                    progress: progress,
                    samplingRateHz: nil,
                    heartRate: hrVal,
                    hrvMs: hrvVal,
                    respiratoryRate: rrVal,
                    qtcMs: qtcRaw > 0 ? qtcRaw : nil,
                    leadOff: leadOff,
                    isBusy: false,
                    isComplete: false,
                    diagChunkIndex: nil, diagChunkTotal: nil, diagPayload: []
                ))
            case 0x05:
                return .ecgStatus(ECGStatusResponse(
                    dataType: 5,
                    progress: progress,
                    samplingRateHz: nil,
                    heartRate: nil, hrvMs: nil, respiratoryRate: nil, qtcMs: nil,
                    leadOff: false, isBusy: false, isComplete: false,
                    diagChunkIndex: Int(b[4]),
                    diagChunkTotal: Int(b[5]),
                    diagPayload: Array(b[6..<20])
                ))
            case 0x04:
                return .ecgStatus(ECGStatusResponse(
                    dataType: 4,
                    progress: 100,
                    samplingRateHz: nil,
                    heartRate: nil, hrvMs: nil, respiratoryRate: nil, qtcMs: nil,
                    leadOff: false, isBusy: false, isComplete: true,
                    diagChunkIndex: nil, diagChunkTotal: nil, diagPayload: []
                ))
            default:
                return .unknown(opcode: 0x93)
            }

        case 0x88 where b.count > 5 && b[1] != 0x01:
            return .ecgWaveform(data)

        case 0xB9 where b.count >= 4:
            switch b[1] {
            case 0x01:
                return .alarmAck(isDelete: true)
            case 0x02:
                return .alarmAck(isDelete: false)
            case 0x03, 0x04, 0x05:
                let parsed = parseAlarmsPayload(Array(b[4..<b.count]))
                return .alarms(parsed)
            case 0x06 where b.count >= 5:
                return .alarmDeleted(bandId: Int(b[4]))
            case 0x07 where b.count >= 6:
                return .alarmToggled(bandId: Int(b[4]), enabled: b[5] != 0)
            default:
                return .unknown(opcode: 0xB9)
            }

        case 0xA5 where b.count >= 2:
            return .timeSync(success: b[1] == 1)

        case 0xA0 where b.count >= 8:
            let mode: BandPowerMode
            switch b[1] {
            case 0: mode = .normal
            case 1: mode = .charging
            case 2: mode = .lowPressure
            case 3: mode = .fullyCharged
            default: mode = .unknown
            }
            return .battery(BatteryResponse(
                powerMode: mode,
                isPercent: b[5] != 0,
                value: Int(b[6]),
                isLowVoltage: b[7] != 1
            ))

        case 0xA3 where b.count >= 2:
            return .profileSync(success: b[1] != 0)

        case 0xA8 where b.count >= 6:
            let raw = (UInt32(b[1]) << 24) | (UInt32(b[2]) << 16) | (UInt32(b[3]) << 8) | UInt32(b[4])
            let steps = (raw == 0xFFFF_FFFF) ? 0 : Int(raw)
            return .steps(dayOffset: Int(b[5]), steps: steps)

        case 0xD8 where b.count >= 14:
            let steps = Int(readUInt32LE(b, at: 2))
            let distance = Int(readUInt32LE(b, at: 6))
            let calories = Int(readUInt32LE(b, at: 10))
            return .summary(DailySummaryResponse(
                dayOffset: Int(b[1]),
                steps: steps,
                distanceMeters: distance,
                calories: calories
            ))

        case 0xD0 where b.count >= 6:
            let bpm = Int(b[1])
            let watchState = Int(b[5])
            return .liveHR(LiveHRResponse(
                bpm: bpm,
                heartState: Int(b[2]),
                watchState: watchState,
                isWorn: bpm != 1,
                isBusy: watchState != 0 && watchState != 2
            ))

        case 0x80 where b.count >= 4:
            let state = Int(b[2])
            let pct = Int(b[3])
            return .liveSpO2(LiveSpO2Response(
                percent: pct,
                state: state,
                isWorn: pct != 1,
                isBusy: state != 0 && state != 4
            ))

        case 0x87 where b.count >= 5:
            let state = Int(b[3])
            let progress = Int(b[4])
            if (state == 0 || state == 7), progress == 100, b.count >= 9 {
                let body = Double(readUInt16LE(b, at: 5)) / 10.0
                let surface = Double(readUInt16LE(b, at: 7)) / 10.0
                return .liveTemp(LiveTempResponse(progress: progress, bodyTempC: body, surfaceTempC: surface))
            }
            return .liveTemp(LiveTempResponse(progress: progress, bodyTempC: nil, surfaceTempC: nil))

        case 0xB8 where b.count >= 20:
            let pkg = Int(b[19])
            if pkg == 0 {
                return .switches(SwitchesPackage(
                    packageNumber: 0,
                    rawBytes: b,
                    autoHR: b[4] == 1,
                    autoHRV: b[12] == 1,
                    autoSpO2: b[10] == 1,
                    autoTemp: false
                ))
            } else {
                return .switches(SwitchesPackage(
                    packageNumber: 1,
                    rawBytes: b,
                    autoHR: false,
                    autoHRV: false,
                    autoSpO2: false,
                    autoTemp: b[4] == 1
                ))
            }

        case 0xE0 where b.count >= 4:
            let payload = b.count > 4 ? Array(b[4..<b.count]) : []
            return .sleepChunk(RawSleepChunk(
                remaining: Int(b[1]),
                isValid: b[2] != 0,
                dayOffset: Int(b[3]),
                payload: payload
            ))

        case 0xDF where b.count >= 4:
            if b[1] == 0xFF && b[2] == 0xFF {
                return .originChunk(RawOriginChunk(
                    isEndSentinel: true,
                    packageNumber: 0xFFFF,
                    subIndex: 0,
                    totalPackages: nil,
                    totalSubPackets: nil,
                    frameLength: nil,
                    payload: []
                ))
            }
            let pkgNum = Int(readUInt16LE(b, at: 1))
            let subIdx = Int(b[3])
            var totalPkg: Int?
            var totalSub: Int?
            var frameLen: Int?
            if subIdx == 0 && b.count >= 14 {
                totalPkg = Int(readUInt16LE(b, at: 4))
                totalSub = Int(b[6])
                frameLen = Int(b[13])
            }
            let payload = b.count > 4 ? Array(b[4..<b.count]) : []
            return .originChunk(RawOriginChunk(
                isEndSentinel: false,
                packageNumber: pkgNum,
                subIndex: subIdx,
                totalPackages: totalPkg,
                totalSubPackets: totalSub,
                frameLength: frameLen,
                payload: payload
            ))

        default:
            return .unknown(opcode: opcode)
        }
    }

    // MARK: - Multi-Packet Sleep Parser (0xE0)

    static func parseSleepPayload(_ bytes: [UInt8], referenceDate: Date = Date(), sleepNeedMinutes: Int = 480) -> SleepSession? {
        guard !bytes.isEmpty else { return nil }
        var index = 0
        var a1Blocks: [[UInt8]] = []
        while index < bytes.count {
            if bytes[index] == 0xA1, index + 2 < bytes.count {
                let len = Int(readUInt16LE(bytes, at: index + 1))
                let end = index + len
                if len >= 3 && end <= bytes.count {
                    a1Blocks.append(Array(bytes[index..<end]))
                    index = end
                    continue
                }
            }
            index += 1
        }

        // Return the longest valid sleep session
        let sessions = a1Blocks.compactMap { parseSleepBlock($0, referenceDate: referenceDate, sleepNeedMinutes: sleepNeedMinutes) }
        return sessions.max(by: { $0.totalSleepMinutes < $1.totalSleepMinutes })
    }

    private static func parseSleepBlock(_ block: [UInt8], referenceDate: Date, sleepNeedMinutes: Int) -> SleepSession? {
        var idx = 0
        var bedtime: Date?
        var wakeTime: Date?
        var quality = 0
        var efficiency = 0
        var deepMin = 0
        var lightMin = 0
        var remMin = 0
        var totalMin = 0
        var sleepType = 1
        var curve: [Int] = []

        while idx < block.count - 1 {
            let tag = block[idx]
            let headerSize: Int
            let len: Int
            if tag == 0xA1 {
                idx += 3
                continue
            } else if tag == 0xA5 {
                guard idx + 2 < block.count else { break }
                let rawLen = Int(readUInt16LE(block, at: idx + 1))
                headerSize = 3
                len = (sleepType == 2) ? Int(ceil(Double(rawLen) / 4.0)) : rawLen
            } else {
                headerSize = 2
                len = Int(block[idx + 1])
            }
            let payloadStart = idx + headerSize
            guard payloadStart + len <= block.count else { break }
            let payload = Array(block[payloadStart..<(payloadStart + len)])

            if tag == 0xA3 && payload.count >= 34 {
                bedtime = makeDate(month: Int(payload[0]), day: Int(payload[1]), hour: Int(payload[2]), minute: Int(payload[3]), referenceDate: referenceDate)
                wakeTime = makeDate(month: Int(payload[4]), day: Int(payload[5]), hour: Int(payload[6]), minute: Int(payload[7]), referenceDate: referenceDate)
                efficiency = Int(payload[11])
                quality = Int(payload[15])
                let tail = Array(payload[17..<(payload.count - 1)])
                if tail.count >= 10 {
                    deepMin = Int(readUInt16LE(tail, at: 2))
                    lightMin = Int(readUInt16LE(tail, at: 4))
                    remMin = Int(readUInt16LE(tail, at: 6))
                    totalMin = Int(readUInt16LE(tail, at: 8))
                }
                sleepType = Int(payload[payload.count - 1])
            } else if tag == 0xA5 {
                if sleepType == 2 {
                    let expected = totalMin > 0 ? totalMin : payload.count * 4
                    for byte in payload {
                        let vals = [
                            Int((byte >> 6) & 0x03),
                            Int((byte >> 4) & 0x03),
                            Int((byte >> 2) & 0x03),
                            Int(byte & 0x03)
                        ]
                        for v in vals where curve.count < expected {
                            curve.append(v == 3 ? 4 : v)
                        }
                    }
                } else {
                    var cIdx = 0
                    while cIdx + 1 < payload.count {
                        let word = (Int(payload[cIdx]) << 8) | Int(payload[cIdx + 1])
                        curve.append((word >> 13) & 0x07)
                        cIdx += 2
                    }
                }
            }

            idx = payloadStart + len
        }

        let total = max(totalMin, deepMin + lightMin + remMin)
        guard total > 0 else { return nil }
        let start = bedtime ?? referenceDate.addingTimeInterval(-Double(total) * 60)
        let end = wakeTime ?? start.addingTimeInterval(Double(total) * 60)
        let inBed = max(total, Int(end.timeIntervalSince(start) / 60.0))
        let awake = max(0, inBed - total)
        let eff = efficiency > 0 ? min(100, efficiency) : min(100, Int((Double(total) / Double(max(1, inBed)) * 100.0).rounded()))

        let segments = buildSleepSegments(from: curve, start: start, end: end, deepMin: deepMin, lightMin: lightMin, remMin: remMin, awakeMin: awake)

        return SleepSession(
            bedtime: start,
            wakeTime: end,
            awakeMinutes: awake,
            lightMinutes: lightMin,
            deepMinutes: deepMin,
            remMinutes: remMin,
            qualityScore: quality > 0 ? quality : min(100, eff),
            efficiencyPercent: eff,
            sleepNeedMinutes: sleepNeedMinutes,
            segments: segments
        )
    }

    private static func buildSleepSegments(
        from curve: [Int],
        start: Date,
        end: Date,
        deepMin: Int,
        lightMin: Int,
        remMin: Int,
        awakeMin: Int
    ) -> [SleepStageSegment] {
        guard !curve.isEmpty else {
            return []
        }
        let totalDuration = max(60.0, end.timeIntervalSince(start))
        let stepSeconds = totalDuration / Double(curve.count)

        func mapStage(_ code: Int) -> SleepStageType {
            switch code {
            case 2: return .deep
            case 4: return .rem
            case 3: return .awake
            default: return .light
            }
        }

        var result: [SleepStageSegment] = []
        var curStage = mapStage(curve[0])
        var segStartIdx = 0

        for i in 1..<curve.count {
            let s = mapStage(curve[i])
            if s != curStage {
                let sDate = start.addingTimeInterval(Double(segStartIdx) * stepSeconds)
                let eDate = start.addingTimeInterval(Double(i) * stepSeconds)
                result.append(SleepStageSegment(stage: curStage, startDate: sDate, endDate: eDate))
                curStage = s
                segStartIdx = i
            }
        }
        let finalStart = start.addingTimeInterval(Double(segStartIdx) * stepSeconds)
        result.append(SleepStageSegment(stage: curStage, startDate: finalStart, endDate: end))
        return result
    }

    // MARK: - Multi-Packet 5-Min Origin TLV Parser (0xDF)

    static func parseOriginRecord(_ bytes: [UInt8], referenceDate: Date = Date()) -> OriginIntervalRecord? {
        var idx = 0
        var timestamp: Date?
        var steps = 0
        var movement = 0
        var distance = 0
        var calories = 0
        var worn = true
        var pulseRates: [Int] = []
        var heartRates: [Int] = []
        var spo2Values: [Int] = []
        var hrvValue: Int?
        var bodyTemp: Double?
        var surfaceTemp: Double?
        var stressValues: [Int] = []

        while idx + 1 < bytes.count {
            let tag = bytes[idx]
            let len = Int(bytes[idx + 1])
            let start = idx + 2
            guard start + len <= bytes.count else { break }
            let val = Array(bytes[start..<(start + len)])

            switch tag {
            case 0xB1 where val.count >= 4:
                timestamp = makeDate(month: Int(val[0]), day: Int(val[1]), hour: Int(val[2]), minute: Int(val[3]), referenceDate: referenceDate)
            case 0xB2 where val.count >= 10:
                steps = Int(readUInt16BE(val, at: 0))
                movement = Int(readUInt16BE(val, at: 2))
                distance = Int(readUInt16BE(val, at: 4))
                calories = Int(readUInt16BE(val, at: 6))
                // Verified on live VITRO fw 00.42.07.00-5875: 0x00 = worn, 0x01/0x02 = off-wrist
                worn = (val[9] == 0)
            case 0xB4:
                pulseRates = val.map { Int($0) }
            case 0xB5:
                heartRates = val.map { Int($0) }
            case 0xB7 where val.count >= 2:
                let rrVals = val.dropFirst().map { Int($0) }.filter { $0 >= 30 && $0 <= 210 }
                if rrVals.count >= 2 {
                    var sumDiff = 0
                    var count = 0
                    for i in 1..<rrVals.count {
                        sumDiff += abs(rrVals[i] - rrVals[i - 1])
                        count += 1
                    }
                    if count > 0 {
                        hrvValue = min(210, Int((Double(sumDiff * 10) / Double(count)).rounded()))
                    }
                }
            case 0xB9 where !val.isEmpty:
                spo2Values = Array(val.prefix(5)).map { Int($0) }.filter { $0 >= 70 && $0 <= 100 }
            case 0xC1:
                stressValues = val.map { Int($0) }.filter { $0 > 0 && $0 <= 100 }
            case 0xC3 where val.count >= 4:
                let rawSurface = readUInt16LE(val, at: 0)
                let rawBody = readUInt16LE(val, at: 2)
                surfaceTemp = rawSurface > 0 ? Double(rawSurface) / 10.0 : nil
                bodyTemp = rawBody > 0 ? Double(rawBody) / 10.0 : nil
            default:
                break
            }

            idx = start + len
        }

        guard let ts = timestamp else { return nil }
        let finalHR = pulseRates.contains(where: { $0 > 0 }) ? pulseRates : heartRates
        let avgSpo2 = spo2Values.isEmpty ? nil : (spo2Values.reduce(0, +) / spo2Values.count)
        let avgStress = stressValues.isEmpty ? nil : (stressValues.reduce(0, +) / stressValues.count)

        return OriginIntervalRecord(
            timestamp: ts,
            heartRates: finalHR,
            steps: steps,
            movement: movement,
            distanceMeters: distance,
            calories: calories,
            spo2: avgSpo2,
            hrvMs: hrvValue,
            bodyTempC: bodyTemp,
            surfaceTempC: surfaceTemp,
            stress: avgStress,
            worn: worn
        )
    }

    // MARK: - ECG Diagnostic & Waveform Decoders (0x93 / 0x88)

    static func parseECGFinalDiagnosticBuffer(_ buf: [UInt8]) -> (leadOff: Bool, heartRate: Int?, respiratoryRate: Int?, hrvMs: Int?, qtcMs: Int?) {
        guard buf.count >= 14 else {
            return (false, nil, nil, nil, nil)
        }
        let leadOff = (buf[0] != 0)
        let hr = buf[9] > 0 ? Int(buf[9]) : nil
        let rr = buf[10] > 0 ? Int(buf[10]) : nil
        let hrv = (buf[11] == 0xFF || buf[11] == 0) ? nil : Int(buf[11])
        let qtcRaw = Int(readUInt16LE(buf, at: 12))
        return (leadOff, hr, rr, hrv, qtcRaw > 0 ? qtcRaw : nil)
    }

    /// Unpacks 24-bit big-endian signed ECG ADC samples from an `0x88` packet into millivolts (mV).
    static func parseECGADCPacket(_ data: Data, ecgType: Int = 11) -> [Double] {
        let b = [UInt8](data)
        guard b.count > 5, b[0] == 0x88, b[1] != 0x01 else { return [] }
        let s = Array(b[1..<(b.count - 4)])
        guard s.count >= 3 else { return [] }

        let sentinel: Int
        switch ecgType {
        case 4, 8, 11: sentinel = 0xFFFFFF
        case 3, 5, 6, 9, 10: sentinel = 0x808080
        default: sentinel = 0x020202
        }

        var result: [Double] = []
        result.reserveCapacity(s.count / 3)
        var z = 0
        while z + 2 < s.count {
            let raw24 = (Int(s[z]) << 16) | (Int(s[z + 1]) << 8) | Int(s[z + 2])
            z += 3
            if raw24 == sentinel { continue }
            let signed = (raw24 & 0x800000) != 0 ? (raw24 - 0x1000000) : raw24
            let mV: Double
            switch ecgType {
            case 4, 8, 11:
                mV = Double(signed) * 1000.0 * 1.8 / (20.0 * 131072.0)
            default:
                mV = Double(signed) * 1000.0 / 65536.0
            }
            result.append(mV)
        }
        return result
    }

    // MARK: - Body Composition Result Decoder (0x93 0x04)

    static func parseBodyCompositionBuffer(_ buf: [UInt8]) -> BodyCompositionRecord? {
        guard buf.count >= 30 else { return nil }
        func val(_ offset: Int) -> Double {
            (Double(readUInt16LE(buf, at: offset)) / 10.0 * 10.0).rounded() / 10.0
        }
        var ts = Date()
        if buf.count >= 38 && buf[30] == 0xA1 && buf[31] == 0x07 {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            comps.year = 2000 + Int(buf[32])
            comps.month = max(1, min(12, Int(buf[33])))
            comps.day = max(1, min(31, Int(buf[34])))
            comps.hour = max(0, min(23, Int(buf[35])))
            comps.minute = max(0, min(59, Int(buf[36])))
            comps.second = max(0, min(59, Int(buf[37])))
            if let parsedDate = Calendar.current.date(from: comps) {
                ts = parsedDate
            }
        }
        return BodyCompositionRecord(
            timestamp: ts,
            bmi: val(2),
            bodyFatPercent: val(4),
            fatMassKg: val(6),
            leanBodyMassKg: val(8),
            muscleRatePercent: val(10),
            muscleMassKg: val(12),
            subcutaneousFatPercent: val(14),
            bodyWaterPercent: val(16),
            waterMassKg: val(18),
            skeletalMuscleRatePercent: val(20),
            boneMassKg: val(22),
            proteinRatePercent: val(24),
            proteinMassKg: val(26),
            basalMetabolicRateKcal: val(28)
        )
    }

    // MARK: - Multi-Record Alarm TLV Parser (0xB9)

    static func parseAlarmsPayload(_ bytes: [UInt8]) -> [VitroAlarm] {
        var result: [VitroAlarm] = []
        var idx = 0
        while idx + 1 < bytes.count {
            if bytes[idx] == 0xA1 {
                let len = Int(bytes[idx + 1])
                let blockEnd = idx + 2 + len
                guard blockEnd <= bytes.count else { break }
                let block = Array(bytes[idx..<blockEnd])
                if let alarm = parseSingleAlarmBlock(block) {
                    result.append(alarm)
                }
                idx = blockEnd
            } else {
                idx += 1
            }
        }
        return result
    }

    private static func parseSingleAlarmBlock(_ block: [UInt8]) -> VitroAlarm? {
        // Format: [A1, len, B1, 08, id, switch, repeatMask, hour, min, type/sec, r1, r2, B2, nameLen, ...utf8]
        guard block.count >= 12, block[2] == 0xB1 else { return nil }
        let alarmId = Int(block[4])
        let enabled = block[5] != 0
        let repeatMask = block[6]
        let hour = min(23, Int(block[7]))
        let minute = min(59, Int(block[8]))
        var label = "Vitro Alarm"
        if block.count >= 14, block[12] == 0xB2 {
            let nameLen = Int(block[13])
            if nameLen > 0, 14 + nameLen <= block.count {
                let nameBytes = Array(block[14..<(14 + nameLen)])
                if let decoded = String(bytes: nameBytes, encoding: .utf8), !decoded.isEmpty {
                    label = decoded
                }
            }
        }
        return VitroAlarm(
            bandAlarmId: alarmId,
            hour: hour,
            minute: minute,
            isEnabled: enabled,
            repeatWeekdays: VitroAlarm.weekdays(fromMask: repeatMask),
            label: label,
            syncToBand: true,
            syncToIOS: true,
            syncedToBandAt: Date()
        )
    }

    // MARK: - Helpers

    private static func readUInt16LE(_ b: [UInt8], at i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    private static func readUInt16BE(_ b: [UInt8], at i: Int) -> UInt16 {
        (UInt16(b[i]) << 8) | UInt16(b[i + 1])
    }

    private static func readUInt32LE(_ b: [UInt8], at i: Int) -> UInt32 {
        UInt32(b[i])
            | (UInt32(b[i + 1]) << 8)
            | (UInt32(b[i + 2]) << 16)
            | (UInt32(b[i + 3]) << 24)
    }

    private static func makeDate(month: Int, day: Int, hour: Int, minute: Int, referenceDate: Date) -> Date {
        let cal = Calendar.current
        var year = cal.component(.year, from: referenceDate)
        let refMonth = cal.component(.month, from: referenceDate)
        if refMonth == 1 && month == 12 {
            year -= 1
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = max(1, min(12, month))
        comps.day = max(1, min(31, day))
        comps.hour = max(0, min(23, hour))
        comps.minute = max(0, min(59, minute))
        return cal.date(from: comps) ?? referenceDate
    }
}
