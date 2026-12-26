import SwiftUI
import UIKit

private struct ExportBackupPayload: Identifiable {
    let id = UUID()
    let url: URL
}

struct DeviceSheetView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    let onOpenECG: () -> Void
    let onOpenAlarms: () -> Void
    let onOpenBodyComposition: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var showDebugConsole = false
    @State private var exportPayload: ExportBackupPayload?

    private var isConnected: Bool {
        ble.connectionState == .connected
    }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            LinearGradient(
                colors: [
                    (isConnected ? WhoopTheme.recoveryGreen : WhoopTheme.strainBlue).opacity(0.11),
                    WhoopTheme.bgPrimary.opacity(0.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 240)
            .ignoresSafeArea()

            VStack(spacing: 0) {
                sheetHeader

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        bandHeroCard

                        if isConnected {
                            quickActionsCard
                            monitoringCard
                        } else {
                            scannerCard
                        }

                        sensorFeaturesCard

                        dataCard

                        debugConsoleCard

                        Spacer(minLength: 24)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
            }
        }
        .sheet(item: $exportPayload) { payload in
            ShareSheet(items: [payload.url])
        }
    }

    private var sheetHeader: some View {
        HStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(isConnected ? WhoopTheme.recoveryGreen : WhoopTheme.textMuted)
                    .frame(width: 6.5, height: 6.5)
                Text("VITRO SENSOR")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 12)
            }
            Spacer()
            Button {
                WhoopTheme.hapticLight()
                dismiss()
            } label: {
                Text("DONE")
                    .font(.system(size: 10.5, weight: .heavy))
                    .tracking(1.3)
                    .foregroundColor(WhoopTheme.bgPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6.5)
                    .background(WhoopTheme.textPrimary)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    // MARK: - SuperKnit Strap & Anodized Sensor Pod Render

    private var bandHeroCard: some View {
        VStack(spacing: 16) {
            ZStack {
                // Ambient sensor glow
                RadialGradient(
                    colors: [(isConnected ? WhoopTheme.recoveryGreen : WhoopTheme.strainBlue).opacity(0.18), Color.clear],
                    center: .center,
                    startRadius: 6,
                    endRadius: 95
                )
                .frame(height: 86)

                // Ribbed SuperKnit band silhouette
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0x0B0E12), Color(hex: 0x1D242E), Color(hex: 0x0B0E12)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 246, height: 46)

                    // Precision vertical knit ribs
                    Canvas { context, size in
                        let step: CGFloat = 4.5
                        var x: CGFloat = 10
                        while x < size.width - 10 {
                            var p = Path()
                            p.move(to: CGPoint(x: x, y: 4))
                            p.addLine(to: CGPoint(x: x, y: size.height - 4))
                            context.stroke(p, with: .color(Color.white.opacity(0.05)), lineWidth: 1.2)
                            x += step
                        }
                    }
                    .frame(width: 246, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Color.white.opacity(0.09), lineWidth: 0.9)
                )

                // Brushed anodized clasp / optical pod
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x1B2028), Color(hex: 0x090B0E)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 114, height: 58)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.24), Color.white.opacity(0.05)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.2
                            )
                    )
                    .shadow(color: Color.black.opacity(0.6), radius: 10, x: 0, y: 5)
                    .overlay(
                        HStack(spacing: 8) {
                            Text("VITRO")
                                .font(.system(size: 11, weight: .black))
                                .tracking(2.6)
                                .foregroundColor(WhoopTheme.textPrimary.opacity(0.92))
                            Circle()
                                .fill(isConnected ? WhoopTheme.recoveryGreen : WhoopTheme.textMuted)
                                .frame(width: 5.5, height: 5.5)
                                .shadow(color: isConnected ? WhoopTheme.recoveryGreen : .clear, radius: 5)
                        }
                    )
            }
            .padding(.top, 4)

            // Hardware Status & 5-Cell Battery Telemetry
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text(ble.connectionState.rawValue.uppercased())
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1.4)
                        .foregroundColor(isConnected ? WhoopTheme.recoveryGreen : WhoopTheme.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background((isConnected ? WhoopTheme.recoveryGreen : Color.white).opacity(0.10))
                        .clipShape(Capsule())

                    if let last = store.deviceInfo.lastSyncDate {
                        Text("SYNCED \(last.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10, weight: .bold).width(.condensed))
                            .tracking(0.8)
                            .foregroundColor(WhoopTheme.textMuted)
                    }
                }

                if let pct = store.deviceInfo.batteryPercent {
                    HStack(spacing: 10) {
                        HStack(spacing: 3) {
                            ForEach(0..<5, id: \.self) { seg in
                                let threshold = seg * 20 + 10
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(pct >= threshold
                                          ? (pct <= 20 ? WhoopTheme.recoveryRed : WhoopTheme.recoveryGreen)
                                          : WhoopTheme.bgElevated)
                                    .frame(width: 11, height: 7)
                            }
                        }
                        Text("\(pct)% BATTERY")
                            .whoopMetric(size: 17, weight: .heavy)
                        if store.deviceInfo.powerMode == .charging {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(WhoopTheme.recoveryGreen)
                        }
                    }
                }

                if !store.deviceInfo.macAddress.isEmpty {
                    Text(String(format: "%@  •  FW %@  •  ECG 0x%02X", store.deviceInfo.macAddress, store.deviceInfo.firmwareVersion, store.deviceInfo.ecgType))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(WhoopTheme.textMuted)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .whoopCard(accent: isConnected ? WhoopTheme.recoveryGreen : nil)
    }

    // MARK: - BLE Scanner

    private var scannerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("DIRECT BLUETOOTH PAIRING")
                    .whoopHeader()
                Spacer()
                if ble.connectionState == .scanning {
                    ProgressView().tint(WhoopTheme.recoveryGreen).scaleEffect(0.8)
                }
            }

            HStack(spacing: 10) {
                Button {
                    WhoopTheme.hapticLight()
                    if ble.connectionState == .scanning {
                        ble.stopScan()
                    } else {
                        ble.startScan()
                    }
                } label: {
                    Text(ble.connectionState == .scanning ? "STOP SCAN" : "SCAN FOR VITRO")
                        .font(.system(size: 11, weight: .heavy))
                        .tracking(1.3)
                        .foregroundColor(WhoopTheme.bgPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(WhoopTheme.recoveryGreen)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    WhoopTheme.hapticLight()
                    ble.reconnectLastKnown()
                } label: {
                    Text("RECONNECT")
                        .font(.system(size: 11, weight: .heavy))
                        .tracking(1.3)
                        .foregroundColor(WhoopTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(WhoopTheme.bgElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if !ble.discoveredBands.isEmpty {
                ForEach(ble.discoveredBands) { band in
                    Button {
                        WhoopTheme.hapticLight()
                        ble.connect(to: band)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(band.name)
                                    .font(.system(size: 14, weight: .heavy))
                                    .foregroundColor(WhoopTheme.textPrimary)
                                Text(band.macAddress ?? band.id.uuidString.prefix(13).description)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(WhoopTheme.textMuted)
                            }
                            Spacer()
                            Text("\(band.rssi) dBm")
                                .font(.system(size: 11, weight: .bold).width(.condensed))
                                .monospacedDigit()
                                .foregroundColor(WhoopTheme.textSecondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(WhoopTheme.recoveryGreen)
                        }
                        .padding(12)
                        .background(WhoopTheme.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Ensure G Band or nRF Connect is disconnected so VITRO advertises over Bluetooth LE.")
                    .font(.system(size: 11.5))
                    .foregroundColor(WhoopTheme.textMuted)
            }
        }
        .whoopCard()
    }

    // MARK: - Quick Hardware Controls

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("HARDWARE CONTROLS")
                .whoopHeader()

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                actionButton(title: ble.isSyncing ? "SYNCING..." : "SYNC NOW", icon: "arrow.triangle.2.circlepath", color: WhoopTheme.recoveryGreen) {
                    ble.syncAll()
                }
                actionButton(title: "FIND BAND", icon: "waveform", color: WhoopTheme.strainBlue) {
                    ble.vibrateBand()
                }
                actionButton(title: "SYNC CLOCK", icon: "clock.fill", color: WhoopTheme.textPrimary) {
                    ble.syncTime()
                }
                actionButton(title: "DISCONNECT", icon: "eject.fill", color: WhoopTheme.recoveryRed) {
                    ble.disconnect()
                }
            }
        }
        .whoopCard()
    }

    private func actionButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            WhoopTheme.hapticLight()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(color)
                Text(title)
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 9.5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(WhoopTheme.bgElevated)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 24H Firmware Sensor Suite

    private var monitoringCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("24H FIRMWARE TELEMETRY")
                .whoopHeader()
                .padding(.bottom, 10)

            sensorToggleRow(
                icon: "heart.fill",
                color: WhoopTheme.recoveryRed,
                title: "Continuous Heart Rate",
                subtitle: "5-min PPG intervals & Day Strain load",
                isOn: Binding(
                    get: { store.deviceInfo.autoHRMonitoring },
                    set: { store.deviceInfo.autoHRMonitoring = $0; ble.setAutoHR($0) }
                )
            )

            Divider().overlay(WhoopTheme.divider)

            sensorToggleRow(
                icon: "waveform.path.ecg",
                color: WhoopTheme.recoveryGreen,
                title: "Auto HRV & Readiness",
                subtitle: "Overnight RMSSD autonomic recovery",
                isOn: Binding(
                    get: { store.deviceInfo.autoHRVMonitoring },
                    set: { store.deviceInfo.autoHRVMonitoring = $0; ble.setAutoHRV($0) }
                )
            )

            Divider().overlay(WhoopTheme.divider)

            sensorToggleRow(
                icon: "thermometer.medium",
                color: WhoopTheme.stressCyan,
                title: "Wrist Skin Temperature",
                subtitle: "Continuous thermal baseline tracking",
                isOn: Binding(
                    get: { store.deviceInfo.autoTempMonitoring },
                    set: { store.deviceInfo.autoTempMonitoring = $0; ble.setAutoTemp($0) }
                )
            )
        }
        .whoopCard()
    }

    private func sensorToggleRow(icon: String, color: Color, title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundColor(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(WhoopTheme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(WhoopTheme.textMuted)
            }

            Spacer()

            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(WhoopTheme.recoveryGreen)
        }
        .padding(.vertical, 9)
    }

    // MARK: - ECG & Smart Alarm Shortcuts

    private var sensorFeaturesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SENSOR & WAKE TOOLS")
                .whoopHeader()

            Button {
                WhoopTheme.hapticLight()
                onOpenECG()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(WhoopTheme.recoveryGreen)
                        .frame(width: 28, height: 28)
                        .background(WhoopTheme.recoveryGreen.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("ECG Heart Screener")
                            .whoopRowTitle(size: 13)
                        Text("30-sec lead-I waveform & rhythm screening")
                            .font(.system(size: 10.5))
                            .foregroundColor(WhoopTheme.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                .padding(10)
                .background(WhoopTheme.bgElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                WhoopTheme.hapticLight()
                onOpenBodyComposition()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "figure.arms.open")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(WhoopTheme.stressCyan)
                        .frame(width: 28, height: 28)
                        .background(WhoopTheme.stressCyan.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Body Composition (BIA)")
                            .whoopRowTitle(size: 13)
                        Text("14 metrics: body fat, muscle, water & BMR")
                            .font(.system(size: 10.5))
                            .foregroundColor(WhoopTheme.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                .padding(10)
                .background(WhoopTheme.bgElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                WhoopTheme.hapticLight()
                onOpenAlarms()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "alarm.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(WhoopTheme.sleepBlue)
                        .frame(width: 28, height: 28)
                        .background(WhoopTheme.sleepBlue.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Haptic Alarms & iOS Clock Sync")
                            .whoopRowTitle(size: 13)
                        Text("Wrist vibration + iOS AlarmKit & Shortcuts bridge")
                            .font(.system(size: 10.5))
                            .foregroundColor(WhoopTheme.textMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                .padding(10)
                .background(WhoopTheme.bgElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .whoopCard()
    }

    // MARK: - Zero-Cloud Local Vault

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ON-DEVICE VAULT")
                    .whoopHeader()
                Spacer()
                Text("LOCAL FIRST")
                    .whoopHeader(color: WhoopTheme.recoveryGreen, size: 9)
            }

            Text("Zero analytics, zero vendor telemetry, zero third-party SDKs. All raw BLE health data stays on this iPhone unless you explicitly ask the opt-in VITRO COACH (device MAC & serials are always stripped).")
                .font(.system(size: 11.5))
                .foregroundColor(WhoopTheme.textSecondary)

            Button {
                WhoopTheme.hapticLight()
                if let url = store.exportJSONURL() {
                    exportPayload = ExportBackupPayload(url: url)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12.5, weight: .bold))
                    Text("EXPORT LOCAL BACKUP (JSON)")
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 10)
                }
                .foregroundColor(WhoopTheme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(WhoopTheme.bgElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .whoopCard()
    }

    private var debugConsoleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                WhoopTheme.hapticLight()
                withAnimation { showDebugConsole.toggle() }
            } label: {
                HStack {
                    Text("RAW BLE PACKET INSPECTOR (\(ble.bleLogs.count))")
                        .whoopHeader()
                    Spacer()
                    Image(systemName: showDebugConsole ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
            }
            .buttonStyle(.plain)

            if showDebugConsole {
                HStack {
                    Spacer()
                    Button("Clear Frames") { ble.clearLogs() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(WhoopTheme.recoveryRed)
                }
                if ble.bleLogs.isEmpty {
                    Text("No BLE frames captured in this session.")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(WhoopTheme.textMuted)
                } else {
                    ForEach(ble.bleLogs.prefix(40)) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(entry.direction.rawValue)
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundColor(entry.direction == .tx ? WhoopTheme.recoveryYellow : (entry.direction == .rx ? WhoopTheme.recoveryGreen : WhoopTheme.strainBlue))
                                Text(entry.note)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(WhoopTheme.textPrimary)
                                Spacer()
                            }
                            if !entry.hex.isEmpty {
                                Text(entry.hex)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundColor(WhoopTheme.textMuted)
                            }
                        }
                        .padding(.vertical, 3)
                        Divider().overlay(WhoopTheme.divider)
                    }
                }
            }
        }
        .whoopCard()
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
