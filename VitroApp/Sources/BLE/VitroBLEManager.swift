import Foundation
import CoreBluetooth
import Combine

enum BandConnectionState: String {
    case disconnected = "Disconnected"
    case scanning = "Scanning..."
    case connecting = "Connecting..."
    case authenticating = "Verifying..."
    case connected = "Connected"
    case bluetoothOff = "Bluetooth Off"
}

struct DiscoveredBand: Identifiable, Equatable {
    var id: UUID
    var name: String
    var macAddress: String?
    var rssi: Int
}

@MainActor
final class VitroBLEManager: NSObject, ObservableObject {
    @Published var connectionState: BandConnectionState = .disconnected
    @Published var discoveredBands: [DiscoveredBand] = []
    @Published var isSyncing: Bool = false
    @Published var syncProgressText: String = ""
    @Published var liveHeartRate: Int? = nil
    @Published var liveHRHistory: [HeartRateSample] = []
    @Published var isMeasuringHR: Bool = false
    @Published var liveSpO2: Int? = nil
    @Published var isMeasuringSpO2: Bool = false
    @Published var liveTempC: Double? = nil
    @Published var bandNotWornAlert: Bool = false
    @Published var bleLogs: [BLELogEntry] = []

    weak var store: LocalHealthStore?

    private var central: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?
    private var peripheralMap: [UUID: CBPeripheral] = [:]
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?

    private let lastPeripheralKey = "vitro.lastPeripheralUUID"
    private var switchPkg1: [UInt8]?
    private var switchPkg2: [UInt8]?

    // Multi-packet reassembly buffers
    private var sleepBuffer: [UInt8] = []
    private var sleepTargetDay: Int = 0
    private var originSubBuffer: [UInt8] = []
    private var originRecords: [OriginIntervalRecord] = []
    private var originTargetDay: Int = 0
    private var originNextPkg: UInt16 = 0
    private var originExpectedSubPackets: Int = 1
    private var isFetchingOrigin: Bool = false
    private var notifyEnabled: Bool = false
    private var authSent: Bool = false
    private var didAttemptAutoReconnect: Bool = false
    private var userInitiatedDisconnect: Bool = false

    var hasPairedBand: Bool {
        UserDefaults.standard.string(forKey: lastPeripheralKey) != nil
    }

    private var syncQueueTask: Task<Void, Never>?

    override init() {
        super.init()
        self.central = CBCentralManager(delegate: self, queue: .main)
    }

    func attach(store: LocalHealthStore) {
        self.store = store
    }

    // MARK: - Public Controls

    func startScan() {
        guard central.state == .poweredOn else {
            connectionState = .bluetoothOff
            log(.info, hex: "", note: "Bluetooth is not powered on.")
            return
        }
        discoveredBands.removeAll()
        peripheralMap.removeAll()
        connectionState = .scanning
        log(.info, hex: "", note: "Scanning for VITRO / FEE7...")

        // Include already-connected peripherals exposing F0080001 or FEE7
        let retrieved = central.retrieveConnectedPeripherals(withServices: [
            CBUUID(string: VitroProtocol.primaryServiceUUID),
            CBUUID(string: VitroProtocol.advertisedServiceUUID)
        ])
        for p in retrieved {
            recordDiscovered(peripheral: p, rssi: -55, mac: nil)
        }

        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        central.stopScan()
        if connectionState == .scanning {
            connectionState = connectedPeripheral != nil ? .connected : .disconnected
        }
    }

    func connect(to band: DiscoveredBand) {
        stopScan()
        guard let peripheral = peripheralMap[band.id] else { return }
        userInitiatedDisconnect = false
        connectionState = .connecting
        connectedPeripheral = peripheral
        peripheral.delegate = self
        UserDefaults.standard.set(band.id.uuidString, forKey: lastPeripheralKey)
        if let mac = band.macAddress {
            store?.deviceInfo.macAddress = mac
        }
        log(.info, hex: "", note: "Connecting to \(band.name)...")
        central.connect(peripheral, options: nil)
    }

    func reconnectLastKnown(silent: Bool = false) {
        guard central.state == .poweredOn else { return }
        guard let saved = UserDefaults.standard.string(forKey: lastPeripheralKey),
              let uuid = UUID(uuidString: saved) else {
            if !silent { startScan() }
            return
        }
        let found = central.retrievePeripherals(withIdentifiers: [uuid])
        if let p = found.first {
            userInitiatedDisconnect = false
            connectionState = .connecting
            connectedPeripheral = p
            p.delegate = self
            log(.info, hex: "", note: "Reconnecting to saved VITRO...")
            central.connect(p, options: nil)
        } else if !silent {
            startScan()
        }
    }

    func disconnect() {
        userInitiatedDisconnect = true
        syncQueueTask?.cancel()
        if let p = connectedPeripheral {
            if writeChar != nil {
                send(VitroProtocol.makeDisconnectCommand(), note: "DISCONNECT 0xAF")
            }
            central.cancelPeripheralConnection(p)
        }
        cleanupConnection()
    }

    func syncAll() {
        guard connectedPeripheral != nil, writeChar != nil else {
            reconnectLastKnown(silent: true)
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        syncProgressText = "Syncing..."
        syncQueueTask?.cancel()
        syncQueueTask = Task { [weak self] in
            guard let self = self else { return }
            self.send(VitroProtocol.makeTimeSyncCommand(), note: "TIME_SYNC 0xA5")
            try? await Task.sleep(nanoseconds: 280_000_000)

            self.send(VitroProtocol.makeBatteryCommand(), note: "BATTERY 0xA0")
            try? await Task.sleep(nanoseconds: 280_000_000)

            if let profile = self.store?.profile {
                self.send(VitroProtocol.makeProfileCommand(profile), note: "PROFILE 0xA3")
                try? await Task.sleep(nanoseconds: 280_000_000)
            }

            self.send(VitroProtocol.makeReadSwitchesCommand(), note: "READ_SWITCHES 0xB8")
            try? await Task.sleep(nanoseconds: 450_000_000)

            self.syncProgressText = "Reading activity..."
            self.send(VitroProtocol.makeSummaryCommand(dayOffset: 0), note: "SUMMARY_TODAY 0xD8")
            try? await Task.sleep(nanoseconds: 280_000_000)
            self.send(VitroProtocol.makeSummaryCommand(dayOffset: 1), note: "SUMMARY_YESTERDAY 0xD8")
            try? await Task.sleep(nanoseconds: 280_000_000)

            self.syncProgressText = "Reading sleep..."
            self.sleepBuffer.removeAll()
            self.sleepTargetDay = 0
            self.send(VitroProtocol.makeSleepReadCommand(dayOffset: 0), note: "SLEEP_TODAY 0xE0")
            try? await Task.sleep(nanoseconds: 1_500_000_000)

            self.syncProgressText = "Reading 5-min history..."
            self.startOriginFetch(dayOffset: 0)
            // Wait up to 18s for the auto-streamed DF FF FF sentinel
            for _ in 0..<36 {
                if !self.isFetchingOrigin || Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }

            self.store?.deviceInfo.lastSyncDate = Date()
            self.isSyncing = false
            self.syncProgressText = ""
        }
    }

    func syncTime() {
        send(VitroProtocol.makeTimeSyncCommand(), note: "TIME_SYNC 0xA5")
    }

    func vibrateBand() {
        Task { [weak self] in
            self?.send(VitroProtocol.makeFindBandCommand(start: true), note: "FIND_START 0xB5")
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            self?.send(VitroProtocol.makeFindBandCommand(start: false), note: "FIND_STOP 0xB5")
        }
    }

    func startLiveHR() {
        guard writeChar != nil else { return }
        bandNotWornAlert = false
        isMeasuringHR = true
        if isMeasuringSpO2 { stopLiveSpO2() }
        send(VitroProtocol.makeHeartRateMeasureCommand(start: true), note: "HR_START 0xD0")
    }

    func stopLiveHR() {
        isMeasuringHR = false
        send(VitroProtocol.makeHeartRateMeasureCommand(start: false), note: "HR_STOP 0xD0")
    }

    func startLiveSpO2() {
        guard writeChar != nil else { return }
        bandNotWornAlert = false
        isMeasuringSpO2 = true
        if isMeasuringHR { stopLiveHR() }
        send(VitroProtocol.makeSpO2MeasureCommand(start: true), note: "SPO2_START 0x80")
    }

    func stopLiveSpO2() {
        isMeasuringSpO2 = false
        send(VitroProtocol.makeSpO2MeasureCommand(start: false), note: "SPO2_STOP 0x80")
    }

    func setAutoHR(_ enabled: Bool) {
        guard let pkg = switchPkg1, let cmd = VitroProtocol.makeSwitchUpdateCommand(basePackage: pkg, index: 4, enabled: enabled) else { return }
        send(cmd, note: "SET_AUTO_HR \(enabled)")
    }

    func setAutoHRV(_ enabled: Bool) {
        guard let pkg = switchPkg1, let cmd = VitroProtocol.makeSwitchUpdateCommand(basePackage: pkg, index: 12, enabled: enabled) else { return }
        send(cmd, note: "SET_AUTO_HRV \(enabled)")
    }

    func setAutoTemp(_ enabled: Bool) {
        guard let pkg = switchPkg2, let cmd = VitroProtocol.makeSwitchUpdateCommand(basePackage: pkg, index: 4, enabled: enabled) else { return }
        send(cmd, note: "SET_AUTO_TEMP \(enabled)")
    }

    func clearLogs() {
        bleLogs.removeAll()
    }

    // MARK: - Private BLE Helpers

    private func startOriginFetch(dayOffset: Int) {
        originSubBuffer.removeAll()
        originRecords.removeAll()
        originTargetDay = dayOffset
        originNextPkg = 0
        isFetchingOrigin = true
        send(VitroProtocol.makeOriginReadCommand(dayOffset: UInt8(dayOffset), packageIndex: 0), note: "ORIGIN_REQ day=\(dayOffset) pkg=0")
    }

    private func send(_ data: Data, note: String) {
        guard let p = connectedPeripheral, let char = writeChar else { return }
        let writeType: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(data, for: char, type: writeType)
        log(.tx, hex: VitroProtocol.hexString(data), note: note)
    }

    private func log(_ direction: BLELogDirection, hex: String, note: String) {
        let entry = BLELogEntry(direction: direction, hex: hex, note: note)
        bleLogs.insert(entry, at: 0)
        if bleLogs.count > 200 {
            bleLogs.removeLast(bleLogs.count - 200)
        }
    }

    private func recordDiscovered(peripheral: CBPeripheral, rssi: Int, mac: String?) {
        peripheralMap[peripheral.identifier] = peripheral
        let name = peripheral.name ?? "Unknown Band"
        if let idx = discoveredBands.firstIndex(where: { $0.id == peripheral.identifier }) {
            discoveredBands[idx].rssi = rssi
            if let mac = mac { discoveredBands[idx].macAddress = mac }
        } else {
            discoveredBands.append(DiscoveredBand(id: peripheral.identifier, name: name, macAddress: mac, rssi: rssi))
        }
    }

    private func cleanupConnection() {
        connectedPeripheral = nil
        writeChar = nil
        notifyChar = nil
        notifyEnabled = false
        authSent = false
        isSyncing = false
        isMeasuringHR = false
        isMeasuringSpO2 = false
        isFetchingOrigin = false
        originExpectedSubPackets = 1
        connectionState = central.state == .poweredOn ? .disconnected : .bluetoothOff
    }

    private func triggerAuthIfReady() {
        guard notifyEnabled, writeChar != nil, !authSent else { return }
        authSent = true
        connectionState = .authenticating
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            self.send(VitroProtocol.makeAuthCommand(isInitialPair: false), note: "AUTH 0xA1")
        }
    }

    private func handleIncoming(_ data: Data) {
        let event = VitroProtocol.decode(data)
        let hex = VitroProtocol.hexString(data)

        switch event {
        case .auth(let res):
            log(.rx, hex: hex, note: "AUTH ok=\(res.isVerified) fw=\(res.firmwareVersion)")
            store?.deviceInfo.firmwareVersion = res.firmwareVersion
            store?.deviceInfo.deviceNumber = res.deviceNumber
            store?.deviceInfo.macAddress = res.macAddress
            store?.deviceInfo.wearDetectionEnabled = res.wearFlagEnabled
            if res.isVerified {
                store?.disableDemoModeForRealBand()
                connectionState = .connected
                syncAll()
            } else {
                log(.info, hex: "", note: "Handshake rejected (ack=\(res.ackCode))")
            }

        case .timeSync(let ok):
            log(.rx, hex: hex, note: "TIME_SYNC ok=\(ok)")

        case .battery(let bat):
            log(.rx, hex: hex, note: "BATTERY \(bat.value)\(bat.isPercent ? "%" : "/4") \(bat.powerMode.rawValue)")
            store?.deviceInfo.powerMode = bat.powerMode
            store?.deviceInfo.isLowVoltage = bat.isLowVoltage
            if bat.isPercent {
                store?.deviceInfo.batteryPercent = min(100, max(0, bat.value))
            } else {
                store?.deviceInfo.batteryLevel = bat.value
                store?.deviceInfo.batteryPercent = min(100, bat.value * 25)
            }

        case .profileSync(let ok):
            log(.rx, hex: hex, note: "PROFILE_SYNC ok=\(ok)")

        case .steps(let day, let steps):
            log(.rx, hex: hex, note: "STEPS day=\(day) steps=\(steps)")
            store?.updateTodayTotals(dayOffset: day, steps: steps, calories: 0, distanceMeters: 0)

        case .summary(let s):
            log(.rx, hex: hex, note: "SUMMARY day=\(s.dayOffset) steps=\(s.steps) kcal=\(s.calories) dist=\(s.distanceMeters)m")
            store?.updateTodayTotals(dayOffset: s.dayOffset, steps: s.steps, calories: s.calories, distanceMeters: s.distanceMeters)

        case .liveHR(let hr):
            log(.rx, hex: hex, note: "LIVE_HR bpm=\(hr.bpm) worn=\(hr.isWorn)")
            bandNotWornAlert = !hr.isWorn
            if hr.isWorn && hr.bpm >= 30 && hr.bpm <= 230 {
                liveHeartRate = hr.bpm
                liveHRHistory.append(HeartRateSample(timestamp: Date(), bpm: hr.bpm))
                if liveHRHistory.count > 90 {
                    liveHRHistory.removeFirst(liveHRHistory.count - 90)
                }
            }

        case .liveSpO2(let o2):
            log(.rx, hex: hex, note: "LIVE_SPO2 \(o2.percent)% worn=\(o2.isWorn)")
            bandNotWornAlert = !o2.isWorn
            if o2.isWorn && o2.percent >= 70 && o2.percent <= 100 {
                liveSpO2 = o2.percent
            }

        case .liveTemp(let t):
            log(.rx, hex: hex, note: "LIVE_TEMP progress=\(t.progress)% body=\(t.bodyTempC ?? 0)")
            if let body = t.bodyTempC {
                liveTempC = body
            }

        case .switches(let sw):
            log(.rx, hex: hex, note: "SWITCH_PKG\(sw.packageNumber + 1)")
            if sw.packageNumber == 0 {
                switchPkg1 = sw.rawBytes
                store?.deviceInfo.autoHRMonitoring = sw.autoHR
                store?.deviceInfo.autoHRVMonitoring = sw.autoHRV
                store?.deviceInfo.autoSpO2Monitoring = sw.autoSpO2
            } else {
                switchPkg2 = sw.rawBytes
                store?.deviceInfo.autoTempMonitoring = sw.autoTemp
            }

        case .sleepChunk(let chunk):
            log(.rx, hex: hex, note: "SLEEP rem=\(chunk.remaining) valid=\(chunk.isValid) day=\(chunk.dayOffset)")
            if !chunk.isValid {
                sleepBuffer.removeAll()
                return
            }
            sleepBuffer.append(contentsOf: chunk.payload)
            if chunk.remaining == 0 {
                let refDate = Calendar.current.date(byAdding: .day, value: -sleepTargetDay, to: Date()) ?? Date()
                let need = store?.profile.baseSleepNeedMinutes ?? 480
                if let session = VitroProtocol.parseSleepPayload(sleepBuffer, referenceDate: refDate, sleepNeedMinutes: need) {
                    store?.updateSleep(dayOffset: sleepTargetDay, session: session)
                    log(.info, hex: "", note: "Sleep parsed: \(session.totalSleepMinutes)m (eff \(session.efficiencyPercent)%)")
                }
                sleepBuffer.removeAll()
            }

        case .originChunk(let chunk):
            if chunk.isEndSentinel {
                log(.rx, hex: hex, note: "ORIGIN_END count=\(originRecords.count)")
                isFetchingOrigin = false
                let refRecords = originRecords
                originRecords.removeAll()
                originSubBuffer.removeAll()
                originExpectedSubPackets = 1
                store?.updateOriginRecords(dayOffset: originTargetDay, records: refRecords)
                return
            }
            // Verified on live VITRO fw 00.42.07.00-5875:
            // subIndex 0 is header metadata only (totalPackages at b[4..5], totalSubPackets at b[6]).
            // subIndex 1..N carry the TLV bytes and auto-stream all packages until DF FF FF.
            if chunk.subIndex == 0 {
                originSubBuffer.removeAll()
                originExpectedSubPackets = max(1, chunk.totalSubPackets ?? 1)
            } else {
                originSubBuffer.append(contentsOf: chunk.payload)
                if chunk.subIndex >= originExpectedSubPackets {
                    let refDate = Calendar.current.date(byAdding: .day, value: -originTargetDay, to: Date()) ?? Date()
                    if let rec = VitroProtocol.parseOriginRecord(originSubBuffer, referenceDate: refDate) {
                        originRecords.append(rec)
                    }
                    originSubBuffer.removeAll()
                    originExpectedSubPackets = 1
                }
            }

        case .unknown(let op):
            switch op {
            case 0xA7: log(.rx, hex: hex, note: "CAPABILITIES 0xA7")
            case 0xAD: log(.rx, hex: hex, note: "NOTIF_SWITCHES 0xAD")
            case 0xBD: log(.rx, hex: hex, note: "DEVICE_META 0xBD")
            default: log(.rx, hex: hex, note: String(format: "OP 0x%02X", op))
            }
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension VitroBLEManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            switch central.state {
            case .poweredOn:
                if self.connectionState == .bluetoothOff {
                    self.connectionState = .disconnected
                }
                if !self.didAttemptAutoReconnect && self.connectedPeripheral == nil && self.hasPairedBand {
                    self.didAttemptAutoReconnect = true
                    self.reconnectLastKnown(silent: true)
                }
            case .poweredOff:
                self.connectionState = .bluetoothOff
            default:
                break
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let mac = mfg.flatMap { VitroProtocol.extractMac(fromManufacturerData: $0) }
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let isCandidate = name.uppercased().contains("VITRO")
            || services.contains(CBUUID(string: VitroProtocol.advertisedServiceUUID))
            || services.contains(CBUUID(string: VitroProtocol.primaryServiceUUID))
            || mac != nil

        guard isCandidate else { return }
        Task { @MainActor in
            self.recordDiscovered(peripheral: peripheral, rssi: RSSI.intValue, mac: mac)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.store?.deviceInfo.name = peripheral.name ?? "VITRO"
            self.log(.info, hex: "", note: "Connected. Discovering F0080001...")
            peripheral.discoverServices([CBUUID(string: VitroProtocol.primaryServiceUUID)])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.log(.info, hex: "", note: "Failed to connect: \(error?.localizedDescription ?? "unknown")")
            self.cleanupConnection()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.log(.info, hex: "", note: "Disconnected from band.")
            self.cleanupConnection()
            if !self.userInitiatedDisconnect && central.state == .poweredOn {
                self.connectedPeripheral = peripheral
                peripheral.delegate = self
                self.log(.info, hex: "", note: "Queuing background reconnect...")
                central.connect(peripheral, options: nil)
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension VitroBLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services where service.uuid == CBUUID(string: VitroProtocol.primaryServiceUUID) {
            peripheral.discoverCharacteristics([
                CBUUID(string: VitroProtocol.notifyCharacteristicUUID),
                CBUUID(string: VitroProtocol.writeCharacteristicUUID)
            ], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        Task { @MainActor in
            for char in chars {
                if char.uuid == CBUUID(string: VitroProtocol.notifyCharacteristicUUID) {
                    self.notifyChar = char
                    peripheral.setNotifyValue(true, for: char)
                } else if char.uuid == CBUUID(string: VitroProtocol.writeCharacteristicUUID) {
                    self.writeChar = char
                }
            }
            self.triggerAuthIfReady()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.isNotifying else { return }
        Task { @MainActor in
            self.notifyEnabled = true
            self.triggerAuthIfReady()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let value = characteristic.value else { return }
        Task { @MainActor in
            self.handleIncoming(value)
        }
    }
}
