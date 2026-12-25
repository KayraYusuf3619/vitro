import SwiftUI

enum VitroTab: Int, CaseIterable, Identifiable {
    case home
    case sleep
    case recovery
    case strain
    case device

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "OVERVIEW"
        case .sleep: return "SLEEP"
        case .recovery: return "RECOVERY"
        case .strain: return "STRAIN"
        case .device: return "BAND"
        }
    }

    var sfSymbol: String {
        switch self {
        case .home: return "dial.medium.fill"
        case .sleep: return "moon.stars.fill"
        case .recovery: return "waveform.path.ecg"
        case .strain: return "flame.fill"
        case .device: return "dot.radiowaves.left.and.right"
        }
    }
}

struct MainTabView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager

    @State private var selectedTab: VitroTab = .home
    @State private var showDeviceSheet = false
    @State private var showProfileSheet = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .home:
                    HomeView(
                        store: store,
                        ble: ble,
                        onSelectTab: { selectedTab = $0 },
                        onOpenDevice: { showDeviceSheet = true },
                        onOpenProfile: { showProfileSheet = true }
                    )
                case .sleep:
                    SleepView(store: store, ble: ble, onOpenDevice: { showDeviceSheet = true })
                case .recovery:
                    RecoveryView(store: store, ble: ble, onOpenDevice: { showDeviceSheet = true })
                case .strain:
                    StrainView(store: store, ble: ble, onOpenDevice: { showDeviceSheet = true })
                case .device:
                    HomeView(
                        store: store,
                        ble: ble,
                        onSelectTab: { selectedTab = $0 },
                        onOpenDevice: { showDeviceSheet = true },
                        onOpenProfile: { showProfileSheet = true }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            customTabBar
        }
        .background(WhoopTheme.bgPrimary.ignoresSafeArea())
        .sheet(isPresented: $showDeviceSheet) {
            DeviceSheetView(store: store, ble: ble)
        }
        .sheet(isPresented: $showProfileSheet) {
            ProfileSheetView(store: store)
        }
    }

    private var customTabBar: some View {
        HStack(spacing: 0) {
            ForEach(VitroTab.allCases) { tab in
                let isSelected = (tab != .device && selectedTab == tab)
                Button {
                    WhoopTheme.hapticLight()
                    if tab == .device {
                        showDeviceSheet = true
                    } else {
                        withAnimation(.easeOut(duration: 0.18)) {
                            selectedTab = tab
                        }
                    }
                } label: {
                    VStack(spacing: 5) {
                        // Top active precision bar
                        Capsule()
                            .fill(isSelected ? tabAccent(tab) : Color.clear)
                            .frame(width: 20, height: 2.5)
                            .shadow(color: isSelected ? tabAccent(tab).opacity(0.6) : .clear, radius: 4)

                        ZStack(alignment: .topTrailing) {
                            Image(systemName: tab.sfSymbol)
                                .font(.system(size: 16, weight: isSelected ? .bold : .medium))
                                .foregroundColor(isSelected ? tabAccent(tab) : WhoopTheme.textMuted)

                            if tab == .device && ble.connectionState == .connected {
                                Circle()
                                    .fill(WhoopTheme.recoveryGreen)
                                    .frame(width: 5.5, height: 5.5)
                                    .offset(x: 3, y: -1)
                            }
                        }
                        .frame(height: 18)

                        Text(tab.title)
                            .font(.system(size: 8.5, weight: .bold))
                            .tracking(1.1)
                            .foregroundColor(isSelected ? WhoopTheme.textPrimary : WhoopTheme.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .background(
            LinearGradient(
                colors: [Color(hex: 0x0E1117), Color(hex: 0x06080B)],
                startPoint: .top,
                endPoint: .bottom
            )
            .overlay(
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.04), Color.white.opacity(0.11), Color.white.opacity(0.04)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 0.75),
                alignment: .top
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func tabAccent(_ tab: VitroTab) -> Color {
        switch tab {
        case .home: return WhoopTheme.textPrimary
        case .sleep: return WhoopTheme.sleepBlue
        case .recovery: return WhoopTheme.color(for: store.currentSummary.recoveryZone)
        case .strain: return WhoopTheme.strainBlue
        case .device: return WhoopTheme.recoveryGreen
        }
    }
}
