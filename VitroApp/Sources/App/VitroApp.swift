import SwiftUI

@main
struct VitroApp: App {
    @StateObject private var store = LocalHealthStore()
    @StateObject private var ble = VitroBLEManager()
    @StateObject private var coach = AICoachService()
    @StateObject private var alarmSync = IOSAlarmSyncManager()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTabView(store: store, ble: ble, coach: coach, alarmSync: alarmSync)
                .preferredColorScheme(.dark)
                .onAppear {
                    ble.attach(store: store)
                    drainPendingClockAlarms()
                }
                .onOpenURL { url in
                    let imported = IOSAlarmSyncManager.parseClockSyncURL(url)
                    if !imported.isEmpty {
                        let merged = store.importClockAlarms(imported)
                        for alarm in merged {
                            ble.syncAlarmToBand(alarm)
                            Task { await alarmSync.syncAlarmToIOS(alarm) }
                        }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .vitroPendingClockAlarmsUpdated)) { _ in
                    drainPendingClockAlarms()
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        drainPendingClockAlarms()
                    }
                }
        }
    }

    private func drainPendingClockAlarms() {
        let pending = PendingClockAlarmQueue.dequeueAll()
        guard !pending.isEmpty else { return }
        let merged = store.importClockAlarms(pending)
        for alarm in merged {
            ble.syncAlarmToBand(alarm)
            Task { await alarmSync.syncAlarmToIOS(alarm) }
        }
    }
}
