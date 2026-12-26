import Foundation
import SwiftUI
import UserNotifications
import UIKit
#if canImport(AlarmKit)
import AlarmKit
#endif

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct VitroAlarmMetadata: AlarmMetadata {}
#endif

/// Schedules native iOS alarms via AlarmKit (iOS 26+, Lock Screen & Dynamic Island,
/// bypasses Silent/Focus modes) with UNUserNotificationCenter fallback on iOS 16–25.
/// Also parses `vitro://sync-alarms` deep links from Apple Shortcuts to import
/// alarms from the native iOS Clock ("Saat") app.
@MainActor
final class IOSAlarmSyncManager: ObservableObject {
    @Published var authorizationStatusText: String = "NOT ENABLED"
    @Published var isAuthorized: Bool = false
    @Published var isAlarmKitAvailable: Bool = false
    @Published var lastSyncMessage: String? = nil

    init() {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            isAlarmKitAvailable = true
        }
        #endif
        Task {
            await refreshAuthorizationStatus()
        }
    }

    func refreshAuthorizationStatus() async {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            switch AlarmManager.shared.authorizationState {
            case .authorized:
                isAuthorized = true
                authorizationStatusText = "ALARMKIT ACTIVE"
            case .denied:
                isAuthorized = false
                authorizationStatusText = "PERMISSION DENIED"
            default:
                isAuthorized = false
                authorizationStatusText = "TAP TO ENABLE"
            }
            return
        }
        #endif

        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            isAuthorized = true
            authorizationStatusText = "NOTIFICATIONS ACTIVE"
        case .denied:
            isAuthorized = false
            authorizationStatusText = "PERMISSION DENIED"
        default:
            isAuthorized = false
            authorizationStatusText = "TAP TO ENABLE"
        }
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            do {
                let state = try await AlarmManager.shared.requestAuthorization()
                isAuthorized = (state == .authorized)
                authorizationStatusText = isAuthorized ? "ALARMKIT ACTIVE" : "PERMISSION DENIED"
                return isAuthorized
            } catch {
                authorizationStatusText = "ALARMKIT ERROR"
                lastSyncMessage = error.localizedDescription
                return false
            }
        }
        #endif

        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            isAuthorized = granted
            authorizationStatusText = granted ? "NOTIFICATIONS ACTIVE" : "PERMISSION DENIED"
            return granted
        } catch {
            lastSyncMessage = error.localizedDescription
            return false
        }
    }

    func syncAlarmToIOS(_ alarm: VitroAlarm) async {
        await removeAlarmFromIOS(id: alarm.id)
        guard alarm.isEnabled && alarm.syncToIOS else { return }

        if !isAuthorized {
            let ok = await requestAuthorization()
            if !ok { return }
        }

        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            do {
                let time = Alarm.Schedule.Relative.Time(hour: alarm.hour, minute: alarm.minute)
                let weekdays: [Locale.Weekday] = alarm.repeatWeekdays.sorted().compactMap { Self.localeWeekday(for: $0) }
                let repeats: Alarm.Schedule.Relative.Recurrence = weekdays.isEmpty ? .never : .weekly(weekdays)
                let schedule = Alarm.Schedule.relative(.init(time: time, repeats: repeats))

                let stopButton = AlarmButton(
                    text: "Kapat",
                    textColor: .white,
                    systemImageName: "stop.circle.fill"
                )
                let alert = AlarmPresentation.Alert(
                    title: LocalizedStringResource(stringLiteral: alarm.label.isEmpty ? "Vitro Alarm" : alarm.label),
                    stopButton: stopButton
                )
                let presentation = AlarmPresentation(alert: alert)
                let attributes = AlarmAttributes<VitroAlarmMetadata>(
                    presentation: presentation,
                    metadata: VitroAlarmMetadata(),
                    tintColor: Color(red: 0.09, green: 0.85, blue: 0.56)
                )
                let config = AlarmManager.AlarmConfiguration<VitroAlarmMetadata>(
                    countdownDuration: nil,
                    schedule: schedule,
                    attributes: attributes,
                    sound: .default
                )
                _ = try await AlarmManager.shared.schedule(id: alarm.id, configuration: config)
                lastSyncMessage = "iOS AlarmKit synced: \(alarm.timeString)"
                return
            } catch {
                lastSyncMessage = "AlarmKit fallback: \(error.localizedDescription)"
            }
        }
        #endif

        await scheduleNotificationFallback(alarm)
    }

    func removeAlarmFromIOS(id: UUID) async {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            try? AlarmManager.shared.cancel(id: id)
        }
        #endif

        var ids = [id.uuidString]
        for day in 1...7 {
            ids.append("\(id.uuidString)-d\(day)")
        }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    private func scheduleNotificationFallback(_ alarm: VitroAlarm) async {
        let content = UNMutableNotificationContent()
        content.title = alarm.label.isEmpty ? "Vitro Alarm" : alarm.label
        content.body = "Uyanma saati — \(alarm.timeString)"
        content.sound = .default
        content.categoryIdentifier = "VITRO_ALARM"

        let center = UNUserNotificationCenter.current()
        if alarm.repeatWeekdays.isEmpty {
            var comps = DateComponents()
            comps.hour = alarm.hour
            comps.minute = alarm.minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: alarm.id.uuidString, content: content, trigger: trigger)
            try? await center.add(req)
        } else {
            for day in alarm.repeatWeekdays {
                var comps = DateComponents()
                // Our model: 1=Mon...7=Sun; Calendar weekday: 1=Sun, 2=Mon...7=Sat
                comps.weekday = (day == 7) ? 1 : (day + 1)
                comps.hour = alarm.hour
                comps.minute = alarm.minute
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                let req = UNNotificationRequest(identifier: "\(alarm.id.uuidString)-d\(day)", content: content, trigger: trigger)
                try? await center.add(req)
            }
        }
        lastSyncMessage = "iOS notification synced: \(alarm.timeString)"
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private static func localeWeekday(for modelDay: Int) -> Locale.Weekday? {
        switch modelDay {
        case 1: return .monday
        case 2: return .tuesday
        case 3: return .wednesday
        case 4: return .thursday
        case 5: return .friday
        case 6: return .saturday
        case 7: return .sunday
        default: return nil
        }
    }
    #endif

    // MARK: - iOS Clock ("Saat") Shortcuts URL Bridge

    /// Parses `vitro://sync-alarms?items=07:30|1|31|Morning,09:00|0|96|Weekend`
    /// or `vitro://sync-alarms?json=[{"hour":7,"minute":30,"enabled":true,"label":"Wake","mask":31}]`.
    nonisolated static func parseClockSyncURL(_ url: URL) -> [VitroAlarm] {
        guard url.scheme?.lowercased() == "vitro",
              url.host?.lowercased() == "sync-alarms",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return []
        }

        if let itemsRaw = comps.queryItems?.first(where: { $0.name == "items" })?.value, !itemsRaw.isEmpty {
            var parsed: [VitroAlarm] = []
            let entries = itemsRaw.split(separator: ",")
            for entry in entries {
                let parts = entry.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 1 else { continue }
                let hm = parts[0].split(separator: ":").compactMap { Int($0) }
                guard hm.count == 2 else { continue }
                let enabled = parts.count >= 2 ? (parts[1] == "1" || parts[1].lowercased() == "true") : true
                let maskVal = parts.count >= 3 ? UInt8(clamping: Int(parts[2]) ?? 0) : 0
                let label = (parts.count >= 4 && !parts[3].isEmpty) ? parts[3] : "iOS Saat Alarmı"
                parsed.append(VitroAlarm(
                    bandAlarmId: 0,
                    hour: max(0, min(23, hm[0])),
                    minute: max(0, min(59, hm[1])),
                    isEnabled: enabled,
                    repeatWeekdays: VitroAlarm.weekdays(fromMask: maskVal),
                    label: label,
                    syncToBand: true,
                    syncToIOS: true
                ))
            }
            return parsed
        }

        if let jsonRaw = comps.queryItems?.first(where: { $0.name == "json" })?.value,
           let data = jsonRaw.data(using: .utf8),
           let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            return list.compactMap { obj in
                guard let hour = obj["hour"] as? Int, let minute = obj["minute"] as? Int else { return nil }
                let enabled = (obj["enabled"] as? Bool) ?? true
                let mask = UInt8(clamping: (obj["mask"] as? Int) ?? 0)
                let label = (obj["label"] as? String) ?? "iOS Saat Alarmı"
                return VitroAlarm(
                    bandAlarmId: 0,
                    hour: max(0, min(23, hour)),
                    minute: max(0, min(59, minute)),
                    isEnabled: enabled,
                    repeatWeekdays: VitroAlarm.weekdays(fromMask: mask),
                    label: label,
                    syncToBand: true,
                    syncToIOS: true
                )
            }
        }

        return []
    }

    func openShortcutsApp() {
        if let url = URL(string: "shortcuts://") {
            UIApplication.shared.open(url)
        }
    }

    func runClockSyncShortcut() {
        if let url = URL(string: "shortcuts://run-shortcut?name=Vitro%20Saat%20Sync") {
            UIApplication.shared.open(url)
        }
    }
}
