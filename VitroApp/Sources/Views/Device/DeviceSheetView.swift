import SwiftUI
import UIKit

struct DeviceSheetView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    @Environment(\.dismiss) private var dismiss

    @State private var showDebugConsole = false
    @State private var exportURL: URL?
    @State private var showShareSheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                WhoopTheme.bgPrimary.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        bandHeroCard

                        if ble.connectionState == .connected {
                            quickActionsCard
                            monitoringCard
                        } else {
                            scannerCard
                        }

                        dataCard

                        debugConsoleCard
                    }
                    .padding(16)
                }
            }
            .navigationTitle("VITRO BAND")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(WhoopTheme.recoveryGreen)
                        .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = exportURL {
                    ShareSheet(items: [url])
                }
            }
        }
    }

    // MARK: - Minimalist Screenless Band Render

    private var bandHeroCard: some View {
        VStack(spacing: 14) {
            ZStack {
                // Knit strap silhouette
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x202730), Color(hex: 0x11161C), Color(hex: 0x202730)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 220, height: 52)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(WhoopTheme.borderSubtle, lineWidth: 1)
                    )

                // Matte black clasp / sensor pod
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(hex: 0x0B0E12))
                    .frame(width: 96, height: 60)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(WhoopTheme.borderSubtle.opacity(1.2), lineWidth: 1.5)
                    )
                    .overlay(
                        HStack(spacing: 8) {
                            Text("VITRO")
                                .font(.system(size: 10, weight: .black))
                                .tracking(2.0)
                                .foregroundColor(.white.opacity(0.85))
                            Circle()
                                .fill(ble.connectionState == .connected ? WhoopTheme.recoveryGreen : WhoopTheme.textMuted)
                                .frame(width: 5, height: 5)
                                .shadow(color: ble.connectionState == .connected ? WhoopTheme.recoveryGreen : .clear, radius: 4)
                        }
                    )
            }
            .padding(.top, 6)

            VStack(spacing: 4) {
                Text(ble.connectionState.rawValue.uppercased())
                    .whoopHeader(color: ble.connectionState == .connected ? WhoopTheme.recoveryGreen : WhoopTheme.textSecondary, size: 11)
                if let pct = store.deviceInfo.batteryPercent {
                    HStack(spacing: 6) {
                        Image(systemName: batterySymbol(for: pct))
                            .foregroundColor(pct > 20 ? WhoopTheme.recoveryGreen : WhoopTheme.recoveryRed)
                        Text("\(pct)% BATTERY")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textPrimary)
                    }
                }
                if !store.deviceInfo.macAddress.isEmpty {
                    Text("\(store.deviceInfo.macAddress) • FW \(store.deviceInfo.firmwareVersion)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(WhoopTheme.textMuted)
                }
                if let last = store.deviceInfo.lastSyncDate {
                    Text("Last sync: \(last.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .whoopCard()
    }

    private func batterySymbol(for pct: Int) -> String {
        if store.deviceInfo.powerMode == .charging {
            return "battery.100.bolt"
        }
        switch pct {
        case 85...100: return "battery.100"
        case 60..<85: return "battery.75"
        case 35..<60: return "battery.50"
        case 15..<35: return "battery.25"
        default: return "battery.0"
        }
    }

    private var scannerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PAIR DIRECTLY VIA BLUETOOTH")
                    .whoopHeader()
                Spacer()
                if ble.connectionState == .scanning {
                    ProgressView().tint(WhoopTheme.recoveryGreen)
                }
            }

            HStack(spacing: 10) {
                Button {
                    if ble.connectionState == .scanning {
                        ble.stopScan()
                    } else {
                        ble.startScan()
                    }
                } label: {
                    Text(ble.connectionState == .scanning ? "STOP SCAN" : "SCAN FOR VITRO")
                        .whoopHeader(color: WhoopTheme.bgPrimary, size: 11)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(WhoopTheme.recoveryGreen)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button {
                    ble.reconnectLastKnown()
                } label: {
                    Text("RECONNECT")
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 11)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(WhoopTheme.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if !ble.discoveredBands.isEmpty {
                ForEach(ble.discoveredBands) { band in
                    Button {
                        ble.connect(to: band)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(band.name)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(WhoopTheme.textPrimary)
                                Text(band.macAddress ?? band.id.uuidString.prefix(13).description)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(WhoopTheme.textMuted)
                            }
                            Spacer()
                            Text("\(band.rssi) dBm")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(WhoopTheme.textSecondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(WhoopTheme.recoveryGreen)
                        }
                        .padding(12)
                        .background(WhoopTheme.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Disconnect G Band / nRF Connect first so VITRO advertises over Bluetooth LE.")
                    .font(.system(size: 12))
                    .foregroundColor(WhoopTheme.textSecondary)
            }
        }
        .whoopCard()
    }

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("DEVICE CONTROLS")
                .whoopHeader()

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                actionButton(title: ble.isSyncing ? "SYNCING..." : "SYNC NOW", icon: "arrow.triangle.2.circlepath", color: WhoopTheme.recoveryGreen) {
                    ble.syncAll()
                }
                actionButton(title: "FIND BAND", icon: "waveform", color: WhoopTheme.strainBlue) {
                    ble.vibrateBand()
                }
                actionButton(title: "SYNC TIME", icon: "clock.fill", color: WhoopTheme.textPrimary) {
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
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(color)
                Text(title)
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 10)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(WhoopTheme.bgElevated)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var monitoringCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("24H AUTO-MONITORING")
                .whoopHeader()

            Toggle(isOn: Binding(
                get: { store.deviceInfo.autoHRMonitoring },
                set: { store.deviceInfo.autoHRMonitoring = $0; ble.setAutoHR($0) }
            )) {
                Text("Continuous Heart Rate")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(WhoopTheme.textPrimary)
            }
            .tint(WhoopTheme.recoveryGreen)

            Toggle(isOn: Binding(
                get: { store.deviceInfo.autoHRVMonitoring },
                set: { store.deviceInfo.autoHRVMonitoring = $0; ble.setAutoHRV($0) }
            )) {
                Text("Auto HRV / Recovery")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(WhoopTheme.textPrimary)
            }
            .tint(WhoopTheme.recoveryGreen)

            Toggle(isOn: Binding(
                get: { store.deviceInfo.autoTempMonitoring },
                set: { store.deviceInfo.autoTempMonitoring = $0; ble.setAutoTemp($0) }
            )) {
                Text("Skin Temperature")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(WhoopTheme.textPrimary)
            }
            .tint(WhoopTheme.recoveryGreen)
        }
        .whoopCard()
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PRIVACY & DATA")
                .whoopHeader()

            Text("100% offline. Zero cloud servers, zero analytics, zero third-party SDKs. All metrics stay inside this iPhone.")
                .font(.system(size: 12))
                .foregroundColor(WhoopTheme.textSecondary)

            Button {
                if let url = store.exportJSONURL() {
                    exportURL = url
                    showShareSheet = true
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .bold))
                    Text("EXPORT LOCAL BACKUP (JSON)")
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 10.5)
                }
                .foregroundColor(WhoopTheme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(WhoopTheme.bgElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .whoopCard()
    }

    private var debugConsoleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation { showDebugConsole.toggle() }
            } label: {
                HStack {
                    Text("BLE PACKET INSPECTOR (\(ble.bleLogs.count))")
                        .whoopHeader()
                    Spacer()
                    Image(systemName: showDebugConsole ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
            }
            .buttonStyle(.plain)

            if showDebugConsole {
                HStack {
                    Spacer()
                    Button("Clear Logs") { ble.clearLogs() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(WhoopTheme.recoveryRed)
                }
                if ble.bleLogs.isEmpty {
                    Text("No BLE frames captured yet.")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(WhoopTheme.textMuted)
                } else {
                    ForEach(ble.bleLogs.prefix(40)) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(entry.direction.rawValue)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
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
                        Divider().background(WhoopTheme.borderSubtle.opacity(0.5))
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
