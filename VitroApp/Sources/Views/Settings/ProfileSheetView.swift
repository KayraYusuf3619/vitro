import SwiftUI

struct ProfileSheetView: View {
    @ObservedObject var store: LocalHealthStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft: UserProfile = UserProfile()
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                WhoopTheme.bgPrimary.ignoresSafeArea()
                Form {
                    Section {
                        TextField("Name", text: $draft.name)
                        Stepper("Age: \(draft.age)", value: $draft.age, in: 12...100)
                        Stepper("Height: \(draft.heightCm) cm", value: $draft.heightCm, in: 120...230)
                        Stepper("Weight: \(draft.weightKg) kg", value: $draft.weightKg, in: 30...200)
                        Toggle("Male", isOn: $draft.isMale)
                    } header: {
                        Text("BODY METRICS")
                    }
                    .listRowBackground(WhoopTheme.bgCard)

                    Section {
                        Stepper("Max HR: \(draft.maxHR) bpm", value: $draft.maxHR, in: 130...225)
                        Button("Auto-Set Max HR from Age (\(max(130, min(225, 220 - draft.age))) bpm)") {
                            draft.maxHR = max(130, min(225, 220 - draft.age))
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(WhoopTheme.recoveryGreen)
                        Stepper("Sleep Need: \(draft.baseSleepNeedMinutes / 60)h \(String(format: "%02d", draft.baseSleepNeedMinutes % 60))m", value: $draft.baseSleepNeedMinutes, in: 300...660, step: 15)
                        Stepper("Step Goal: \(draft.stepGoal)", value: $draft.stepGoal, in: 2000...30000, step: 500)
                    } header: {
                        Text("GOALS & ZONES")
                    }
                    .listRowBackground(WhoopTheme.bgCard)

                    Section {
                        Toggle("Preview / Demo Data", isOn: Binding(
                            get: { store.isDemoMode },
                            set: { store.setDemoMode($0) }
                        ))
                        .tint(WhoopTheme.recoveryGreen)

                        Button(role: .destructive) {
                            showClearConfirm = true
                        } label: {
                            Text("Clear All Local Data")
                        }
                    } header: {
                        Text("STORAGE")
                    }
                    .listRowBackground(WhoopTheme.bgCard)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("PROFILE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(WhoopTheme.textSecondary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        store.updateProfile(draft)
                        dismiss()
                    }
                    .foregroundColor(WhoopTheme.recoveryGreen)
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                draft = store.profile
            }
            .confirmationDialog("Delete all locally stored VITRO history?", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("Delete Everything", role: .destructive) {
                    store.clearAllData()
                }
            }
        }
    }
}
