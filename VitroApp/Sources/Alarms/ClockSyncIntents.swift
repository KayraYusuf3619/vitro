import Foundation
import AppIntents

/// Queues alarms sent from Apple Shortcuts / Siri / iOS Clock ("Saat") automations
/// so Vitro imports them and pushes them over BLE to the wrist band on next foreground activation.
enum PendingClockAlarmQueue {
    private static let key = "vitro.pendingClockAlarms"

    static func enqueue(_ alarm: VitroAlarm) {
        var current = readAll()
        current.append(alarm)
        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func dequeueAll() -> [VitroAlarm] {
        let items = readAll()
        UserDefaults.standard.removeObject(forKey: key)
        return items
    }

    private static func readAll() -> [VitroAlarm] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([VitroAlarm].self, from: data) else {
            return []
        }
        return decoded
    }
}

struct SyncClockAlarmIntent: AppIntent {
    static var title: LocalizedStringResource = "Sync Alarm to Vitro Band"
    static var description = IntentDescription("Imports an alarm from iOS Clock into Vitro and syncs haptic vibration to your VITRO band.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Hour (0-23)")
    var hour: Int

    @Parameter(title: "Minute (0-59)")
    var minute: Int

    @Parameter(title: "Label", default: "iOS Saat Alarmı")
    var label: String

    @Parameter(title: "Enabled", default: true)
    var enabled: Bool

    @Parameter(title: "Repeat Days (1=Mon..7=Sun, comma separated)", default: "")
    var repeatDays: String

    func perform() async throws -> some IntentResult {
        let days = Set(repeatDays.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.filter { (1...7).contains($0) })
        let alarm = VitroAlarm(
            bandAlarmId: 0,
            hour: max(0, min(23, hour)),
            minute: max(0, min(59, minute)),
            isEnabled: enabled,
            repeatWeekdays: days,
            label: label.isEmpty ? "iOS Saat Alarmı" : label,
            syncToBand: true,
            syncToIOS: true
        )
        PendingClockAlarmQueue.enqueue(alarm)
        NotificationCenter.default.post(name: .vitroPendingClockAlarmsUpdated, object: nil)
        return .result()
    }
}

struct VitroShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SyncClockAlarmIntent(),
            phrases: [
                "Sync alarm to \(.applicationName)",
                "Add alarm in \(.applicationName)"
            ],
            shortTitle: "Sync Alarm to Vitro",
            systemImageName: "alarm.fill"
        )
    }
}

extension Notification.Name {
    static let vitroPendingClockAlarmsUpdated = Notification.Name("vitro.pendingClockAlarmsUpdated")
}
