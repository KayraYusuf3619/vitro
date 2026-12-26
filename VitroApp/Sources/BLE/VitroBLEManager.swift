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

    // ECG live state
    @Published var isMeasuringECG: Bool = false
    @Published var ecgProgress: Int = 0
    @Published var ecgLeadOff: Bool = true
    @Published var ecgLiveHeartRate: Int? = nil
    @Published var ecgLiveHRV: Int? = nil
    @Published var ecgLiveRespRate: Int? = nil
    @Published var ecgLiveQTc: Int? = nil
    @Published var ecgSamplingRateHz: Int = 250
    @Published var liveECGSamples: [Double] = []
    @Published var ecgStatusMessage: String = "Ready to record"
    @Published var lastCompletedECG: ECGRecording? = nil

    // Body Composition (BIA) live state
    @Published var isMeasuringBIA: Bool = false
    @Published var biaProgress: Int = 0
    @Published var biaLeadOff: Bool = true
    @Published var biaStatusMessage: String = "Ready to scan"
    @Published var lastCompletedBIA: BodyCompositionRecord? = nil

    weak var store: LocalHealthStore?

    private var central: CBCentralManager!
    private var connectedPeripheral: CBPeripheral?
    private var peripheralMap: [UUID: CBPeripheral] = [:]
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var ecgNotifyChar: CBCharacteristic?
    private var ecgWriteChar: CBCharacteristic?

    private let lastPeripheralKey = "vitro.lastPeripheralUUID"
    private var switchPkg1: [UInt8]?
    private var switchPkg2: [UInt8]?

    // ECG filtering & capture buffers
    private var capturedECGSamples: [Double] = []
    private var ecgDiagBuffer: [UInt8] = []
    private var ecgStartDate: Date?
    private var ecgHPPrevInput: Double = 0
    private var ecgHPPrevOutput: Double = 0
    private var ecgMAWindow: [Double] = []
    private var demoECGTask: Task<Void, Never>?

    // Body Composition (BIA) capture buffer
    private var biaResultBuffer: [UInt8] = []
    private var demoBIATask: Task<Void, Never>?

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

            self.syncProgressText = "Reading alarms..."
            self.readBandAlarms()
            try? await Task.sleep(nanoseconds: 350_000_000)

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

    // MARK: - ECG Controls

    func startECG() {
        demoECGTask?.cancel()
        demoECGTask = nil
        capturedECGSamples.removeAll()
        liveECGSamples.removeAll()
        ecgDiagBuffer.removeAll()
        ecgHPPrevInput = 0
        ecgHPPrevOutput = 0
        ecgMAWindow.removeAll()
        ecgProgress = 0
        ecgLiveHeartRate = nil
        ecgLiveHRV = nil
        ecgLiveRespRate = nil
        ecgLiveQTc = nil
        lastCompletedECG = nil
        ecgStartDate = Date()

        if connectedPeripheral != nil, writeChar != nil {
            if isMeasuringHR { stopLiveHR() }
            if isMeasuringSpO2 { stopLiveSpO2() }
            isMeasuringECG = true
            ecgLeadOff = true
            ecgStatusMessage = "Touch side electrode to begin..."
            send(VitroProtocol.makeECGMeasureCommand(start: true), note: "ECG_START 0x93")
        } else if store?.isDemoMode == true {
            startDemoECGSimulation()
        } else {
            ecgStatusMessage = "Connect your VITRO band to record ECG."
        }
    }

    func stopECG() {
        demoECGTask?.cancel()
        demoECGTask = nil
        let wasMeasuring = isMeasuringECG
        isMeasuringECG = false
        if connectedPeripheral != nil, writeChar != nil, wasMeasuring {
            send(VitroProtocol.makeECGMeasureCommand(start: false), note: "ECG_STOP 0x93")
        }
        ecgStatusMessage = "Recording stopped"
    }

    private func startDemoECGSimulation() {
        isMeasuringECG = true
        ecgLeadOff = false
        ecgSamplingRateHz = 125
        ecgStatusMessage = "Preview mode — recording simulated P-QRS-T..."
        demoECGTask = Task { [weak self] in
            guard let self = self else { return }
            let totalDuration = 30.0
            let sampleRate = 125.0
            let fps = 30.0
            let samplesPerTick = Int(sampleRate / fps)
            let beatPeriod = 60.0 / 66.0
            var elapsed = 0.0
            var sampleIndex = 0
            while elapsed < totalDuration && !Task.isCancelled {
                var batch: [Double] = []
                batch.reserveCapacity(samplesPerTick)
                for _ in 0..<samplesPerTick {
                    let t = Double(sampleIndex) / sampleRate
                    let val = LocalHealthStore.syntheticECGSample(at: t, beatPeriod: beatPeriod)
                        + Double.random(in: -0.018...0.018)
                    batch.append(val)
                    sampleIndex += 1
                }
                self.appendFilteredECGSamples(batch)
                elapsed += 1.0 / fps
                self.ecgProgress = min(100, Int((elapsed / totalDuration * 100.0).rounded()))
                if elapsed > 2.0 {
                    self.ecgLiveHeartRate = 65 + (Int(elapsed) % 3)
                    self.ecgLiveHRV = 72
                    self.ecgLiveRespRate = 14
                    self.ecgLiveQTc = 396
                }
                try? await Task.sleep(nanoseconds: UInt64(1_000_000_000 / fps))
            }
            guard !Task.isCancelled else { return }
            self.finalizeECGRecording(leadOff: false, hr: 66, rr: 14, hrv: 72, qtc: 396)
        }
    }

    private func appendFilteredECGSamples(_ raw: [Double]) {
        guard !raw.isEmpty else { return }
        for x in raw {
            // DC-blocker high-pass IIR filter (~0.5 Hz cutoff)
            let hp = x - ecgHPPrevInput + 0.992 * ecgHPPrevOutput
            ecgHPPrevInput = x
            ecgHPPrevOutput = hp
            // 3-point moving average low-pass smoothing
            ecgMAWindow.append(hp)
            if ecgMAWindow.count > 3 { ecgMAWindow.removeFirst() }
            let smoothed = ecgMAWindow.reduce(0, +) / Double(ecgMAWindow.count)
            let clamped = max(-2.5, min(2.5, smoothed))
            liveECGSamples.append(clamped)
            capturedECGSamples.append(clamped)
        }
        if liveECGSamples.count > 750 {
            liveECGSamples.removeFirst(liveECGSamples.count - 750)
        }
    }

    private func finalizeECGRecording(leadOff: Bool, hr: Int?, rr: Int?, hrv: Int?, qtc: Int?) {
        guard isMeasuringECG else { return }
        isMeasuringECG = false
        ecgProgress = 100
        let finalHR = hr ?? ecgLiveHeartRate ?? 0
        let finalRR = rr ?? ecgLiveRespRate
        let finalHRV = hrv ?? ecgLiveHRV
        let finalQTc = qtc ?? ecgLiveQTc
        let elapsed = Int((Date().timeIntervalSince(ecgStartDate ?? Date())).rounded())
        let duration = max(5, min(60, elapsed))

        let classification: ECGRhythmClassification
        if leadOff || finalHR == 0 || capturedECGSamples.count < 120 {
            classification = .inconclusive
        } else if finalHR < 50 {
            classification = .bradycardia
        } else if finalHR > 100 {
            classification = .tachycardia
        } else {
            classification = .sinusRhythm
        }

        // Downsample to ~125 Hz if captured at higher rate to keep local JSON compact
        let savedWave: [Double]
        let savedRate: Int
        if ecgSamplingRateHz >= 220 && capturedECGSamples.count > 4500 {
            var ds: [Double] = []
            ds.reserveCapacity(capturedECGSamples.count / 2)
            for i in stride(from: 0, to: capturedECGSamples.count, by: 2) {
                ds.append((capturedECGSamples[i] * 1000.0).rounded() / 1000.0)
            }
            savedWave = ds
            savedRate = max(60, ecgSamplingRateHz / 2)
        } else {
            savedWave = capturedECGSamples.map { ($0 * 1000.0).rounded() / 1000.0 }
            savedRate = ecgSamplingRateHz
        }

        let rec = ECGRecording(
            timestamp: Date(),
            durationSeconds: duration,
            samplingRateHz: savedRate,
            averageBPM: finalHR,
            hrvMs: finalHRV,
            respiratoryRate: finalRR,
            qtcMs: finalQTc,
            classification: classification,
            waveformMillivolts: savedWave
        )
        lastCompletedECG = rec
        ecgStatusMessage = "Saved — \(classification.shortBadge)"
        store?.addECGRecording(rec)
    }

    // MARK: - Body Composition (BIA) Controls

    func startBodyComposition() {
        demoBIATask?.cancel()
        demoBIATask = nil
        biaResultBuffer.removeAll()
        biaProgress = 0
        lastCompletedBIA = nil

        if connectedPeripheral != nil, writeChar != nil {
            if isMeasuringHR { stopLiveHR() }
            if isMeasuringSpO2 { stopLiveSpO2() }
            if isMeasuringECG { stopECG() }
            isMeasuringBIA = true
            biaLeadOff = true
            biaStatusMessage = "Touch side electrode to begin..."
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if let profile = self.store?.profile {
                    self.send(VitroProtocol.makeProfileCommand(profile), note: "PROFILE_SYNC 0xA3")
                    try? await Task.sleep(nanoseconds: 180_000_000)
                }
                guard self.isMeasuringBIA else { return }
                self.send(VitroProtocol.makeBodyCompositionCommand(start: true), note: "BIA_START 0x93 0x04")
            }
        } else if store?.isDemoMode == true {
            startDemoBIASimulation()
        } else {
            biaStatusMessage = "Connect your VITRO band to scan."
        }
    }

    func stopBodyComposition() {
        demoBIATask?.cancel()
        demoBIATask = nil
        let wasMeasuring = isMeasuringBIA
        isMeasuringBIA = false
        if connectedPeripheral != nil, writeChar != nil, wasMeasuring {
            send(VitroProtocol.makeBodyCompositionCommand(start: false), note: "BIA_STOP 0x93 0x04")
        }
        biaStatusMessage = "Scan stopped"
    }

    private func startDemoBIASimulation() {
        isMeasuringBIA = true
        biaLeadOff = false
        biaStatusMessage = "Preview mode — analyzing body impedance..."
        demoBIATask = Task { [weak self] in
            guard let self = self else { return }
            let steps = 40
            for step in 1...steps {
                if Task.isCancelled { return }
                self.biaProgress = Int((Double(step) / Double(steps) * 100.0).rounded())
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard !Task.isCancelled else { return }
            let profile = self.store?.profile ?? UserProfile()
            let base = LocalHealthStore.generateDemoBodyComposition(profile: profile)
            let jitter = Double.random(in: -0.3...0.3)
            let w = Double(max(40, profile.weightKg))
            let fatPct = max(6.0, ((base.bodyFatPercent + jitter) * 10.0).rounded() / 10.0)
            let fatMass = ((w * fatPct / 100.0) * 10.0).rounded() / 10.0
            let leanMass = ((w - fatMass) * 10.0).rounded() / 10.0
            let rec = BodyCompositionRecord(
                timestamp: Date(),
                bmi: base.bmi,
                bodyFatPercent: fatPct,
                fatMassKg: fatMass,
                leanBodyMassKg: leanMass,
                muscleRatePercent: base.muscleRatePercent,
                muscleMassKg: base.muscleMassKg,
                subcutaneousFatPercent: ((fatPct * 0.72) * 10.0).rounded() / 10.0,
                bodyWaterPercent: base.bodyWaterPercent,
                waterMassKg: base.waterMassKg,
                skeletalMuscleRatePercent: base.skeletalMuscleRatePercent,
                boneMassKg: base.boneMassKg,
                proteinRatePercent: base.proteinRatePercent,
                proteinMassKg: base.proteinMassKg,
                basalMetabolicRateKcal: base.basalMetabolicRateKcal
            )
            self.biaProgress = 100
            self.isMeasuringBIA = false
            self.lastCompletedBIA = rec
            self.biaStatusMessage = String(format: "Complete — %.1f%% Body Fat", rec.bodyFatPercent)
            self.store?.addBodyComposition(rec)
        }
    }

    // MARK: - BLE Alarm Sync (0xB9)

    func readBandAlarms() {
        guard connectedPeripheral != nil, writeChar != nil else { return }
        send(VitroProtocol.makeReadAlarmsCommand(), note: "ALARM_READ 0xB9")
    }

    func syncAlarmToBand(_ alarm: VitroAlarm) {
        guard connectedPeripheral != nil, writeChar != nil, alarm.syncToBand else { return }
        send(VitroProtocol.makeSetAlarmCommand(alarm), note: "ALARM_SET id=\(alarm.bandAlarmId) \(alarm.timeString)")
    }

    func deleteAlarmFromBand(_ alarm: VitroAlarm) {
        guard connectedPeripheral != nil, writeChar != nil else { return }
        send(VitroProtocol.makeDeleteAlarmCommand(alarm), note: "ALARM_DEL id=\(alarm.bandAlarmId)")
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
        demoECGTask?.cancel()
        demoECGTask = nil
        demoBIATask?.cancel()
        demoBIATask = nil
        connectedPeripheral = nil
        writeChar = nil
        notifyChar = nil
        ecgNotifyChar = nil
        ecgWriteChar = nil
        notifyEnabled = false
        authSent = false
        isSyncing = false
        isMeasuringHR = false
        isMeasuringSpO2 = false
        isMeasuringECG = false
        isMeasuringBIA = false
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

        // High-frequency raw ECG waveform path — do NOT append to debug packet log
        if case .ecgWaveform(let raw) = event {
            let ecgType = store?.deviceInfo.ecgType ?? 11
            let samples = VitroProtocol.parseECGADCPacket(raw, ecgType: ecgType)
            if isMeasuringECG && !samples.isEmpty {
                ecgLeadOff = false
                appendFilteredECGSamples(samples)
            }
            return
        }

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

        case .capabilities(let cap):
            if let ecgType = cap.ecgType {
                store?.deviceInfo.ecgType = ecgType
                log(.rx, hex: hex, note: String(format: "CAPABILITIES pkg=2 ecgType=0x%02X", ecgType))
            } else if let biaType = cap.bodyCompositionType {
                store?.deviceInfo.bodyCompositionType = biaType
                log(.rx, hex: hex, note: String(format: "CAPABILITIES pkg=4 biaType=0x%02X", biaType))
            } else {
                log(.rx, hex: hex, note: "CAPABILITIES 0xA7 pkg=\(cap.packageNumber)")
            }

        case .bodyComposition(let bia):
            if bia.isProgress {
                biaProgress = min(100, bia.progress)
                biaLeadOff = bia.leadOff
                biaStatusMessage = bia.leadOff ? "Place finger firmly on electrode" : "Scanning body composition..."
                if bia.progress == 0 || bia.progress == 50 || bia.progress == 100 {
                    log(.rx, hex: hex, note: "BIA_PROGRESS \(bia.progress)% leadOff=\(bia.leadOff)")
                }
            } else {
                biaResultBuffer.append(contentsOf: bia.payload)
                if let idx = bia.chunkIndex, let total = bia.chunkTotal, idx >= total {
                    if let rec = VitroProtocol.parseBodyCompositionBuffer(biaResultBuffer) {
                        lastCompletedBIA = rec
                        biaProgress = 100
                        isMeasuringBIA = false
                        biaStatusMessage = String(format: "Complete — %.1f%% Body Fat", rec.bodyFatPercent)
                        store?.addBodyComposition(rec)
                        log(.rx, hex: hex, note: String(format: "BIA_COMPLETE fat=%.1f%% muscle=%.1fkg", rec.bodyFatPercent, rec.muscleMassKg))
                    } else {
                        isMeasuringBIA = false
                        biaStatusMessage = "Incomplete scan data — try again."
                        log(.rx, hex: hex, note: "BIA_PARSE_FAILED len=\(biaResultBuffer.count)")
                    }
                    biaResultBuffer.removeAll()
                }
            }

        case .ecgStatus(let st):
            if let rate = st.samplingRateHz {
                ecgSamplingRateHz = rate
            }
            if st.progress > 0 {
                ecgProgress = min(100, st.progress)
            }
            switch st.dataType {
            case 0:
                log(.rx, hex: hex, note: "ECG_CFG rate=\(ecgSamplingRateHz)Hz")
            case 1, 2:
                ecgLeadOff = st.leadOff
                if let hr = st.heartRate { ecgLiveHeartRate = hr }
                if let hrv = st.hrvMs { ecgLiveHRV = hrv }
                if let rr = st.respiratoryRate { ecgLiveRespRate = rr }
                if let qtc = st.qtcMs { ecgLiveQTc = qtc }
                ecgStatusMessage = st.isBusy
                    ? "Band sensor busy — stop other measurements"
                    : (st.leadOff ? "Place finger firmly on electrode" : "Recording ECG signal...")
            case 5:
                ecgDiagBuffer.append(contentsOf: st.diagPayload)
                if let idx = st.diagChunkIndex, let total = st.diagChunkTotal, idx >= total {
                    log(.rx, hex: hex, note: "ECG_DIAG complete chunks=\(total)")
                }
            case 4:
                log(.rx, hex: hex, note: "ECG_COMPLETE 0x93")
                let parsed = VitroProtocol.parseECGFinalDiagnosticBuffer(ecgDiagBuffer)
                finalizeECGRecording(
                    leadOff: parsed.leadOff,
                    hr: parsed.heartRate,
                    rr: parsed.respiratoryRate,
                    hrv: parsed.hrvMs,
                    qtc: parsed.qtcMs
                )
                ecgDiagBuffer.removeAll()
            default:
                break
            }

        case .ecgWaveform:
            break

        case .alarms(let bandAlarms):
            log(.rx, hex: hex, note: "ALARMS count=\(bandAlarms.count)")
            store?.mergeBandAlarms(bandAlarms)

        case .alarmDeleted(let bandId):
            log(.rx, hex: hex, note: "ALARM_DELETED id=\(bandId)")
            if let existing = store?.alarms.first(where: { $0.bandAlarmId == bandId }) {
                store?.deleteAlarm(id: existing.id)
            }

        case .alarmToggled(let bandId, let enabled):
            log(.rx, hex: hex, note: "ALARM_TOGGLED id=\(bandId) on=\(enabled)")
            if var existing = store?.alarms.first(where: { $0.bandAlarmId == bandId }) {
                existing.isEnabled = enabled
                existing.syncedToBandAt = Date()
                store?.upsertAlarm(existing)
            }

        case .alarmAck(let isDelete):
            log(.rx, hex: hex, note: "ALARM_ACK delete=\(isDelete)")
            if !isDelete {
                readBandAlarms()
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
            self.log(.info, hex: "", note: "Connected. Discovering F0080001 & F0020001...")
            peripheral.discoverServices([
                CBUUID(string: VitroProtocol.primaryServiceUUID),
                CBUUID(string: VitroProtocol.ecgServiceUUID)
            ])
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
        for service in services {
            if service.uuid == CBUUID(string: VitroProtocol.primaryServiceUUID) {
                peripheral.discoverCharacteristics([
                    CBUUID(string: VitroProtocol.notifyCharacteristicUUID),
                    CBUUID(string: VitroProtocol.writeCharacteristicUUID)
                ], for: service)
            } else if service.uuid == CBUUID(string: VitroProtocol.ecgServiceUUID) {
                peripheral.discoverCharacteristics([
                    CBUUID(string: VitroProtocol.ecgNotifyCharacteristicUUID),
                    CBUUID(string: VitroProtocol.ecgWriteCharacteristicUUID)
                ], for: service)
            }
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
                } else if char.uuid == CBUUID(string: VitroProtocol.ecgNotifyCharacteristicUUID) {
                    self.ecgNotifyChar = char
                    peripheral.setNotifyValue(true, for: char)
                    self.log(.info, hex: "", note: "ECG notify F0020002 enabled")
                } else if char.uuid == CBUUID(string: VitroProtocol.ecgWriteCharacteristicUUID) {
                    self.ecgWriteChar = char
                }
            }
            self.triggerAuthIfReady()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.isNotifying else { return }
        guard characteristic.uuid == CBUUID(string: VitroProtocol.notifyCharacteristicUUID) else { return }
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
