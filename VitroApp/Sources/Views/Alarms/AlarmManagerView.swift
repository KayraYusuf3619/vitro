import SwiftUI
import UIKit

struct AlarmManagerView: View {
    @ObservedObject var store: LocalHealthStore
    @ObservedObject var ble: VitroBLEManager
    @ObservedObject var alarmSync: IOSAlarmSyncManager
    @Environment(\.dismiss) private var dismiss

    @State private var editingAlarm: VitroAlarm?
    @State private var showEditor = false
    @State private var showShortcutGuide = false

    private var isBandConnected: Bool { ble.connectionState == .connected }

    var body: some View {
        ZStack(alignment: .top) {
            WhoopTheme.bgPrimary.ignoresSafeArea()

            LinearGradient(
                colors: [WhoopTheme.sleepBlue.opacity(0.14), WhoopTheme.bgPrimary.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 240)
            .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        dualSyncBanner

                        recommendedWakeCard

                        alarmsListSection

                        iosClockShortcutsCard

                        Spacer(minLength: 28)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            if let editing = editingAlarm {
                AlarmEditorSheet(
                    initialAlarm: editing,
                    isNew: !store.alarms.contains(where: { $0.id == editing.id }),
                    onSave: { updated in
                        store.upsertAlarm(updated)
                        if updated.syncToBand {
                            ble.syncAlarmToBand(updated)
                        }
                        Task {
                            await alarmSync.syncAlarmToIOS(updated)
                        }
                        showEditor = false
                    },
                    onDelete: { toDelete in
                        store.deleteAlarm(id: toDelete.id)
                        ble.deleteAlarmFromBand(toDelete)
                        Task {
                            await alarmSync.removeAlarmFromIOS(id: toDelete.id)
                        }
                        showEditor = false
                    }
                )
            }
        }
        .onAppear {
            Task {
                await alarmSync.refreshAuthorizationStatus()
            }
        }
    }

    private var headerBar: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "alarm.fill")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(WhoopTheme.sleepBlue)
                Text("WAKE ALARMS")
                    .whoopHeader(color: WhoopTheme.textPrimary, size: 12.5)
            }
            Spacer()
            Button {
                WhoopTheme.hapticLight()
                editingAlarm = VitroAlarm(
                    bandAlarmId: store.nextAvailableBandAlarmId(),
                    hour: 7,
                    minute: 30,
                    isEnabled: true,
                    repeatWeekdays: [1, 2, 3, 4, 5],
                    label: "Morning Wake"
                )
                showEditor = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .black))
                    .foregroundColor(WhoopTheme.bgPrimary)
                    .frame(width: 30, height: 30)
                    .background(WhoopTheme.recoveryGreen)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Button {
                dismiss()
            } label: {
                Text("DONE")
                    .font(.system(size: 10.5, weight: .heavy))
                    .tracking(1.3)
                    .foregroundColor(WhoopTheme.textPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(WhoopTheme.bgElevated)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Dual Sync Status Banner

    private var dualSyncBanner: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                syncStatusPill(
                    title: "VITRO BAND",
                    status: isBandConnected ? "CONNECTED" : "OFFLINE",
                    color: isBandConnected ? WhoopTheme.recoveryGreen : WhoopTheme.textMuted
                )

                Button {
                    WhoopTheme.hapticLight()
                    Task {
                        await alarmSync.requestAuthorization()
                    }
                } label: {
                    syncStatusPill(
                        title: alarmSync.isAlarmKitAvailable ? "iOS ALARMKIT" : "iOS ALARMS",
                        status: alarmSync.authorizationStatusText,
                        color: alarmSync.isAuthorized ? WhoopTheme.sleepBlue : WhoopTheme.recoveryYellow
                    )
                }
                .buttonStyle(.plain)
            }

            if isBandConnected {
                Button {
                    WhoopTheme.hapticLight()
                    ble.readBandAlarms()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .bold))
                        Text("SYNC ALARMS FROM BAND")
                            .font(.system(size: 10, weight: .heavy))
                            .tracking(1.2)
                    }
                    .foregroundColor(WhoopTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(WhoopTheme.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if let msg = alarmSync.lastSyncMessage {
                Text(msg)
                    .font(.system(size: 10.5))
                    .foregroundColor(WhoopTheme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .whoopCard()
    }

    private func syncStatusPill(title: String, status: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(1.0)
                .foregroundColor(WhoopTheme.textMuted)
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(status)
                    .font(.system(size: 10, weight: .heavy).width(.condensed))
                    .foregroundColor(color)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(WhoopTheme.bgElevated)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(color.opacity(0.28), lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Sleep Planner Recommended Wake Quick-Set

    private var recommendedWakeCard: some View {
        let needMins = WhoopMetricsEngine.sleepNeedMinutes(
            baseMinutes: store.profile.baseSleepNeedMinutes,
            priorDayStrain: store.currentSummary.dayStrain
        )
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SLEEP PLANNER SYNC")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.2)
                    .foregroundColor(WhoopTheme.sleepBlue)
                Text("Tonight's need: \(needMins / 60)h \(String(format: "%02d", needMins % 60))m")
                    .font(.system(size: 12.5, weight: .semibold).width(.condensed))
                    .foregroundColor(WhoopTheme.textPrimary)
            }
            Spacer()
            Button {
                WhoopTheme.hapticLight()
                let wake = VitroAlarm(
                    bandAlarmId: store.nextAvailableBandAlarmId(),
                    hour: 7,
                    minute: 30,
                    isEnabled: true,
                    repeatWeekdays: [1, 2, 3, 4, 5],
                    label: "Optimal Wake"
                )
                store.upsertAlarm(wake)
                ble.syncAlarmToBand(wake)
                Task { await alarmSync.syncAlarmToIOS(wake) }
            } label: {
                Text("SET 07:30")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1.1)
                    .foregroundColor(WhoopTheme.bgPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(WhoopTheme.sleepBlue)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .whoopCard(cornerRadius: 14, padding: 12, accent: WhoopTheme.sleepBlue)
    }

    // MARK: - Alarms List

    private var alarmsListSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ALARMS (\(store.alarms.count))")
                .whoopHeader()

            if store.alarms.isEmpty {
                Text("No wake alarms yet. Tap + to create a haptic wrist alarm synced with iOS Lock Screen & Dynamic Island.")
                    .font(.system(size: 12))
                    .foregroundColor(WhoopTheme.textMuted)
                    .padding(.vertical, 8)
            } else {
                ForEach(store.alarms) { alarm in
                    alarmRow(alarm)
                }
            }
        }
    }

    private func alarmRow(_ alarm: VitroAlarm) -> some View {
        HStack(spacing: 12) {
            Button {
                WhoopTheme.hapticLight()
                editingAlarm = alarm
                showEditor = true
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(alarm.timeString)
                        .font(.system(size: 32, weight: .heavy).width(.condensed))
                        .monospacedDigit()
                        .foregroundColor(alarm.isEnabled ? WhoopTheme.textPrimary : WhoopTheme.textMuted)

                    HStack(spacing: 6) {
                        Text(alarm.label)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(WhoopTheme.textSecondary)
                        Text("•")
                            .foregroundColor(WhoopTheme.textMuted)
                        Text(alarm.repeatSummary)
                            .font(.system(size: 11).width(.condensed))
                            .foregroundColor(WhoopTheme.textMuted)
                    }

                    HStack(spacing: 5) {
                        if alarm.syncToBand {
                            tinyBadge("BAND", color: WhoopTheme.recoveryGreen)
                        }
                        if alarm.syncToIOS {
                            tinyBadge(alarmSync.isAlarmKitAvailable ? "iOS ALARMKIT" : "iOS", color: WhoopTheme.sleepBlue)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Toggle("", isOn: Binding(
                get: { alarm.isEnabled },
                set: { newVal in
                    WhoopTheme.hapticLight()
                    var updated = alarm
                    updated.isEnabled = newVal
                    store.upsertAlarm(updated)
                    if updated.syncToBand {
                        ble.syncAlarmToBand(updated)
                    }
                    Task {
                        await alarmSync.syncAlarmToIOS(updated)
                    }
                }
            ))
            .labelsHidden()
            .tint(WhoopTheme.recoveryGreen)
        }
        .whoopCard(cornerRadius: 14, padding: 13)
    }

    private func tinyBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 8.5, weight: .heavy))
            .tracking(0.9)
            .foregroundColor(color)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }

    // MARK: - Native iOS Clock ("Saat") Shortcuts Sync Drawer

    private var iosClockShortcutsCard: some View {
        let template = "vitro://sync-alarms?items=07:30|1|31|Sabah,09:00|0|96|Haftasonu"
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                WhoopTheme.hapticLight()
                withAnimation { showShortcutGuide.toggle() }
            } label: {
                HStack {
                    Image(systemName: "link.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(WhoopTheme.recoveryGreen)
                    Text("iOS SAAT UYGULAMASI SENKRONİZASYONU")
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 10, preserveCase: true)
                    Spacer()
                    Image(systemName: showShortcutGuide ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(WhoopTheme.textSecondary)
                }
            }
            .buttonStyle(.plain)

            Text("Vitro'da kurduğunuz alarmlar iOS 26+ AlarmKit ile Kilit Ekranı ve Dinamik Ada'da sessiz/odak modunu aşarak çalar. Apple Saat uygulamasındaki mevcut alarmları bilekliğe aktarmak için Kestirmeler köprüsünü kullanabilirsiniz.")
                .font(.system(size: 11.5))
                .foregroundColor(WhoopTheme.textSecondary)

            if showShortcutGuide {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Kestirmeler'i açın ve yeni kestirme oluşturun: \"Vitro Saat Sync\".\n2. \"Saat → Alarmları Bul\" ve \"Vitro → Sync Alarm to Vitro Band\" aksiyonlarını ekleyin.\n3. Veya doğrudan şu URL şemasıyla toplu aktarım yapın:")
                        .font(.system(size: 11))
                        .foregroundColor(WhoopTheme.textSecondary)

                    Text(template)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(WhoopTheme.recoveryGreen)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0x070A0F))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    HStack(spacing: 8) {
                        Button {
                            UIPasteboard.general.string = template
                            WhoopTheme.hapticLight()
                        } label: {
                            Text("URL KOPYALA")
                                .font(.system(size: 10, weight: .heavy))
                                .tracking(1.1)
                                .foregroundColor(WhoopTheme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(WhoopTheme.bgElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            WhoopTheme.hapticLight()
                            alarmSync.openShortcutsApp()
                        } label: {
                            Text("KESTİRMELERİ AÇ")
                                .font(.system(size: 10, weight: .heavy))
                                .tracking(1.1)
                                .foregroundColor(WhoopTheme.bgPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(WhoopTheme.recoveryGreen)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .whoopCard()
    }
}

// MARK: - Add / Edit Alarm Sheet

struct AlarmEditorSheet: View {
    let initialAlarm: VitroAlarm
    let isNew: Bool
    let onSave: (VitroAlarm) -> Void
    let onDelete: (VitroAlarm) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTime: Date = Date()
    @State private var label: String = ""
    @State private var weekdays: Set<Int> = []
    @State private var syncToBand: Bool = true
    @State private var syncToIOS: Bool = true

    private let dayLabels: [(Int, String)] = [
        (1, "M"), (2, "T"), (3, "W"), (4, "T"), (5, "F"), (6, "S"), (7, "S")
    ]

    var body: some View {
        ZStack {
            WhoopTheme.bgPrimary.ignoresSafeArea()
            VStack(spacing: 14) {
                HStack {
                    Button("CANCEL") { dismiss() }
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(1.2)
                        .foregroundColor(WhoopTheme.textSecondary)
                    Spacer()
                    Text(isNew ? "NEW ALARM" : "EDIT ALARM")
                        .whoopHeader(color: WhoopTheme.textPrimary, size: 12)
                    Spacer()
                    Button {
                        let cal = Calendar.current
                        var updated = initialAlarm
                        updated.hour = cal.component(.hour, from: selectedTime)
                        updated.minute = cal.component(.minute, from: selectedTime)
                        updated.label = label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Vitro Alarm" : label
                        updated.repeatWeekdays = weekdays
                        updated.syncToBand = syncToBand
                        updated.syncToIOS = syncToIOS
                        updated.isEnabled = true
                        onSave(updated)
                    } label: {
                        Text("SAVE")
                            .font(.system(size: 10.5, weight: .heavy))
                            .tracking(1.2)
                            .foregroundColor(WhoopTheme.bgPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(WhoopTheme.recoveryGreen)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                DatePicker("", selection: $selectedTime, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .colorScheme(.dark)
                    .frame(maxHeight: 165)

                VStack(alignment: .leading, spacing: 10) {
                    Text("LABEL")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.1)
                        .foregroundColor(WhoopTheme.textMuted)
                    TextField("Morning Wake", text: $label)
                        .font(.system(size: 14))
                        .foregroundColor(WhoopTheme.textPrimary)
                        .padding(11)
                        .background(WhoopTheme.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Text("REPEAT")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.1)
                        .foregroundColor(WhoopTheme.textMuted)
                        .padding(.top, 4)

                    HStack(spacing: 6) {
                        ForEach(dayLabels, id: \.0) { dayNum, short in
                            let on = weekdays.contains(dayNum)
                            Button {
                                WhoopTheme.hapticLight()
                                if on { weekdays.remove(dayNum) } else { weekdays.insert(dayNum) }
                            } label: {
                                Text(short)
                                    .font(.system(size: 12.5, weight: .heavy))
                                    .foregroundColor(on ? WhoopTheme.bgPrimary : WhoopTheme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background(on ? WhoopTheme.recoveryGreen : WhoopTheme.bgElevated)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider().overlay(WhoopTheme.divider).padding(.vertical, 2)

                    Toggle("Sync to VITRO Band (Vibration)", isOn: $syncToBand)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(WhoopTheme.textPrimary)
                        .tint(WhoopTheme.recoveryGreen)

                    Toggle("Sync to iOS System Alarm", isOn: $syncToIOS)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(WhoopTheme.textPrimary)
                        .tint(WhoopTheme.sleepBlue)
                }
                .whoopCard()

                if !isNew {
                    Button(role: .destructive) {
                        onDelete(initialAlarm)
                    } label: {
                        Text("DELETE ALARM")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1.2)
                            .foregroundColor(WhoopTheme.recoveryRed)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(16)
        }
        .onAppear {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            comps.hour = initialAlarm.hour
            comps.minute = initialAlarm.minute
            selectedTime = Calendar.current.date(from: comps) ?? Date()
            label = initialAlarm.label
            weekdays = initialAlarm.repeatWeekdays
            syncToBand = initialAlarm.syncToBand
            syncToIOS = initialAlarm.syncToIOS
        }
    }
}
