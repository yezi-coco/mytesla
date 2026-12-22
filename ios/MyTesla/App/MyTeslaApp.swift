import SwiftUI

@main
struct MyTeslaApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            Group {
                if appState.isConfigured {
                    MainTabView()
                } else {
                    NavigationStack {
                        ConnectionSettingsView(isOnboarding: true)
                    }
                }
            }
            .environment(appState)
            .environment(\.appFontConfig, appState.fontConfig)
            .preferredColorScheme(.light) // Locked Light Mode per Final PRD v1.1
        }
    }
}
