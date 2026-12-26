import SwiftUI

enum VitroTab: Int, CaseIterable, Identifiable {
    case home
    case sleep
    case recovery
    case strain
    case coach

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "OVERVIEW"
        case .sleep: return "SLEEP"
        case .recovery: return "RECOVERY"
        case .strain: return "STRAIN"
        case .coach: return "COACH"
        }
    }

    var sfSymbol: String {
        switch self {
        case .home: return "dial.medium.fill"
        case .sleep: return "moon.stars.fill"
        case .recovery: return "waveform.path.ecg"
        case .strain: return "flame.fill"
        case .coach: return "sparkles"
        }
    }
}

struct MainTabView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    @ObservedObject var coach: AICoachService
    @ObservedObject var alarmSync: IOSAlarmSyncManager

    @State private var selectedTab: VitroTab = .home
    @State private var showDeviceSheet = false
    @State private var showProfileSheet = false
    @State private var showECG = false
    @State private var showAlarms = false
    @State private var showBodyComposition = false
    @State private var pendingCoachPrompt: String? = nil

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
                        onOpenProfile: { showProfileSheet = true },
                        onOpenECG: { showECG = true },
                        onOpenAlarms: { showAlarms = true },
                        onOpenBodyComposition: { showBodyComposition = true }
                    )
                case .sleep:
                    SleepView(
                        store: store,
                        ble: ble,
                        onOpenDevice: { showDeviceSheet = true },
                        onOpenAlarms: { showAlarms = true }
                    )
                case .recovery:
                    RecoveryView(store: store, ble: ble, onOpenDevice: { showDeviceSheet = true })
                case .strain:
                    StrainView(store: store, ble: ble, onOpenDevice: { showDeviceSheet = true })
                case .coach:
                    CoachView(
                        store: store,
                        ble: ble,
                        coach: coach,
                        pendingPrompt: $pendingCoachPrompt,
                        onOpenDevice: { showDeviceSheet = true },
                        onOpenECG: { showECG = true },
                        onOpenBodyComposition: { showBodyComposition = true }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            customTabBar
        }
        .background(WhoopTheme.bgPrimary.ignoresSafeArea())
        .sheet(isPresented: $showDeviceSheet) {
            DeviceSheetView(
                store: store,
                ble: ble,
                onOpenECG: {
                    showDeviceSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showECG = true
                    }
                },
                onOpenAlarms: {
                    showDeviceSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showAlarms = true
                    }
                },
                onOpenBodyComposition: {
                    showDeviceSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showBodyComposition = true
                    }
                }
            )
        }
        .sheet(isPresented: $showProfileSheet) {
            ProfileSheetView(store: store)
        }
        .sheet(isPresented: $showAlarms) {
            AlarmManagerView(store: store, ble: ble, alarmSync: alarmSync)
        }
        .fullScreenCover(isPresented: $showBodyComposition) {
            BodyCompositionView(
                store: store,
                ble: ble,
                onAskCoach: { prompt in
                    pendingCoachPrompt = prompt
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedTab = .coach
                    }
                }
            )
        }
        .fullScreenCover(isPresented: $showECG) {
            ECGView(
                store: store,
                ble: ble,
                onAskCoach: { prompt in
                    pendingCoachPrompt = prompt
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedTab = .coach
                    }
                }
            )
        }
    }

    private var customTabBar: some View {
        HStack(spacing: 0) {
            ForEach(VitroTab.allCases) { tab in
                let isSelected = (selectedTab == tab)
                Button {
                    WhoopTheme.hapticLight()
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedTab = tab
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

                            if tab == .coach && coach.hasAPIKey {
                                Circle()
                                    .fill(WhoopTheme.recoveryGreen)
                                    .frame(width: 5, height: 5)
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
        case .coach: return WhoopTheme.recoveryGreen
        }
    }
}
