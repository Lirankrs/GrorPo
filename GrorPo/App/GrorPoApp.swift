import SwiftUI

@main
struct GrorPoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var preferences = AppEnvironment.shared.preferences

    var body: some Scene {
        Settings {
            SettingsView()
                .environmentObject(preferences)
                .environmentObject(AppEnvironment.shared.shelfManager)
        }
    }
}
