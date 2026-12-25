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
        case .home: return "HOME"
        case .sleep: return "SLEEP"
        case .recovery: return "RECOVERY"
        case .strain: return "STRAIN"
        case .device: return "BAND"
        }
    }

    var sfSymbol: String {
        switch self {
        case .home: return "square.grid.2x2.fill"
        case .sleep: return "moon.stars.fill"
        case .recovery: return "circle.circle.fill"
        case .strain: return "flame.fill"
        case .device: return "waveform.badge.magnifyingglass"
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
                    if tab == .device {
                        showDeviceSheet = true
                    } else {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.sfSymbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(isSelected ? tabAccent(tab) : WhoopTheme.textMuted)
                        Text(tab.title)
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundColor(isSelected ? WhoopTheme.textPrimary : WhoopTheme.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(
            Rectangle()
                .fill(WhoopTheme.bgCard.opacity(0.96))
                .overlay(
                    Rectangle()
                        .fill(WhoopTheme.borderSubtle)
                        .frame(height: 1),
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
