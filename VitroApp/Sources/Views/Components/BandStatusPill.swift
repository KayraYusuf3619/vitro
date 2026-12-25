import SwiftUI

struct BandStatusPill: View {
    @ObservedObject var ble: VitroBLEManager
    @ObservedObject var store: LocalHealthStore
    let action: () -> Void

    private var statusColor: Color {
        switch ble.connectionState {
        case .connected:
            if let pct = store.deviceInfo.batteryPercent, pct <= 20 {
                return WhoopTheme.recoveryRed
            }
            return WhoopTheme.recoveryGreen
        case .connecting, .authenticating, .scanning:
            return WhoopTheme.recoveryYellow
        case .disconnected, .bluetoothOff:
            return WhoopTheme.textMuted
        }
    }

    private var batteryFraction: CGFloat {
        guard let pct = store.deviceInfo.batteryPercent else { return 0.7 }
        return CGFloat(min(100, max(8, pct))) / 100.0
    }

    private var labelText: String {
        if ble.connectionState == .connected {
            if let pct = store.deviceInfo.batteryPercent {
                return "\(pct)%"
            }
            return "LIVE"
        }
        if ble.connectionState == .connecting || ble.connectionState == .authenticating {
            return "SYNC"
        }
        if store.isDemoMode {
            return "DEMO"
        }
        if ble.hasPairedBand || !store.deviceInfo.macAddress.isEmpty {
            return "OFFLINE"
        }
        return "PAIR"
    }

    var body: some View {
        Button {
            WhoopTheme.hapticLight()
            action()
        } label: {
            HStack(spacing: 6) {
                if ble.connectionState == .connected {
                    // Mini WHOOP sensor battery micro-cell
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .stroke(Color.white.opacity(0.38), lineWidth: 1)
                            .frame(width: 15, height: 8.5)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(statusColor)
                            .frame(width: max(2, 11 * batteryFraction), height: 4.5)
                            .padding(.leading, 2)
                    }
                } else {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                }

                Text(labelText)
                    .font(.system(size: 11.5, weight: .heavy).width(.condensed))
                    .monospacedDigit()
                    .tracking(0.5)
                    .foregroundColor(WhoopTheme.textPrimary)

                if ble.connectionState == .connected && store.deviceInfo.powerMode == .charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(WhoopTheme.recoveryGreen)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(WhoopTheme.bgCard)
            .overlay(
                Capsule()
                    .stroke(
                        ble.connectionState == .connected
                            ? WhoopTheme.recoveryGreen.opacity(0.28)
                            : Color.white.opacity(0.09),
                        lineWidth: 0.85
                    )
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
