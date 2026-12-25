import SwiftUI

@main
struct VitroApp: App {
    @StateObject private var store = LocalHealthStore()
    @StateObject private var ble = VitroBLEManager()

    var body: some Scene {
        WindowGroup {
            MainTabView(store: store, ble: ble)
                .preferredColorScheme(.dark)
                .onAppear {
                    ble.attach(store: store)
                }
        }
    }
}
