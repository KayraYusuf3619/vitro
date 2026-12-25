import SwiftUI

struct BandStatusPill: View {
    @ObservedObject var ble: VitroBLEManager
    @ObservedObject var store: LocalHealthStore
    let action: () -> Void

    private var dotColor: Color {
        switch ble.connectionState {
        case .connected: return WhoopTheme.recoveryGreen
        case .connecting, .authenticating, .scanning: return WhoopTheme.recoveryYellow
        case .disconnected, .bluetoothOff: return WhoopTheme.textMuted
        }
    }

    private var labelText: String {
        if ble.connectionState == .connected {
            if let pct = store.deviceInfo.batteryPercent {
                return "\(pct)%"
            }
            return "LIVE"
        }
        if ble.connectionState == .connecting || ble.connectionState == .authenticating {
            return "SYNC..."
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
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                    .shadow(color: ble.connectionState == .connected ? dotColor.opacity(0.7) : .clear, radius: 3)

                Text(labelText)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(WhoopTheme.textPrimary)

                if ble.connectionState == .connected && store.deviceInfo.powerMode == .charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(WhoopTheme.recoveryGreen)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(WhoopTheme.bgCard)
            .overlay(
                Capsule()
                    .stroke(WhoopTheme.borderSubtle, lineWidth: 1)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
