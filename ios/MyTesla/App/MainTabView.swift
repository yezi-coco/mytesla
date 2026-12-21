import SwiftUI

struct MainTabView: View {
    @Environment(AppState.self) private var appState
    /// Lazily mount each tab once and keep it alive in memory so tab switches are instant (0ms)
    /// and preserve scroll position, navigation stacks, and loaded data.
    @State private var mountedTabs: Set<AppTab> = [.records]

    var body: some View {
        @Bindable var bindableAppState = appState
        if #available(iOS 26.0, *) {
            TabView(selection: $bindableAppState.selectedTab) {
                Tab(AppTab.records.title, systemImage: AppTab.records.icon, value: AppTab.records) {
                    RecordsHomeView()
                }
                Tab(AppTab.stats.title, systemImage: AppTab.stats.icon, value: AppTab.stats) {
                    StatsContainerView()
                }
                Tab(AppTab.settings.title, systemImage: AppTab.settings.icon, value: AppTab.settings) {
                    SettingsHomeView()
                }
            }
            .tint(AppTheme.blue)
            .task(id: appState.sessionVersion) {
                await appState.refreshSystemMetadata(force: true)
            }
        } else {
            legacyTabView
        }
    }

    private var legacyTabView: some View {
        @Bindable var bindableAppState = appState
        return ZStack(alignment: .bottom) {
            ZStack {
                if mountedTabs.contains(.records) {
                    tabLayer(for: .records) {
                        RecordsHomeView()
                    }
                }
                if mountedTabs.contains(.stats) {
                    tabLayer(for: .stats) {
                        StatsContainerView()
                    }
                }
                if mountedTabs.contains(.settings) {
                    tabLayer(for: .settings) {
                        SettingsHomeView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !appState.hideTabBar {
                FloatingTabBar(selectedTab: $bindableAppState.selectedTab)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.24), value: appState.hideTabBar)
        .onChange(of: appState.selectedTab) { _, newTab in
            if !mountedTabs.contains(newTab) {
                mountedTabs.insert(newTab)
            }
        }
        .task(id: appState.sessionVersion) {
            await appState.refreshSystemMetadata(force: true)
        }
    }

    @ViewBuilder
    private func tabLayer<Content: View>(for tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        let isActive = appState.selectedTab == tab
        content()
            .opacity(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .zIndex(isActive ? 1 : 0)
    }
}
