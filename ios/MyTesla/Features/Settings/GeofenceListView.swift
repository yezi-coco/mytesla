import SwiftUI

struct GeofenceListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = SettingsViewModel()

    @State private var editingFence: GeofenceItem? = nil
    @State private var showCreateEditor = false

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageBackground.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 14) {
                    if vm.isLoading && vm.geofences.isEmpty {
                        ProgressView("加载围栏列表...")
                            .padding(.vertical, 60)
                    } else if vm.geofences.isEmpty {
                        EmptyStateCard(
                            icon: "mappin.circle",
                            title: "还没有设置围栏",
                            subtitle: "点击右上角 + 添加家或公司等常驻地点，自动结算停车费。",
                            actionTitle: "新建围栏"
                        ) {
                            showCreateEditor = true
                        }
                    } else {
                        VStack(spacing: 12) {
                            ForEach(vm.geofences) { fence in
                                Button {
                                    editingFence = fence
                                } label: {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            Circle()
                                                .fill(AppTheme.red.opacity(0.12))
                                                .frame(width: 40, height: 40)
                                            Image(systemName: fence.name.contains("家") ? "house.fill" : (fence.name.contains("公司") ? "building.2.fill" : "mappin.and.ellipse"))
                                                .font(.system(size: 17, weight: .semibold))
                                                .foregroundStyle(AppTheme.red)
                                        }
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(fence.name)
                                                    .font(.system(size: 15.5, weight: .bold))
                                                    .foregroundStyle(AppTheme.textPrimary)
                                                Text("半径 \(fence.radiusM)m")
                                                    .font(.system(size: 11, weight: .medium))
                                                    .foregroundStyle(AppTheme.textSecondary)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(AppTheme.metricBoxBackground)
                                                    .clipShape(Capsule())
                                            }
                                            Text(fence.ruleSummary)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(AppTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(AppTheme.textTertiary)
                                    }
                                    .appCard(padding: 14)
                                }
                                .buttonStyle(TactileCardButtonStyle())
                            }
                        }
                    }

                    Text("说明：围栏仅用于驻车时自动计算停车费，不用于充电计费。")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.bottom, AppTheme.scrollBottomInset)
            }
            .contentMargins(.top, 54, for: .scrollContent)
            .contentMargins(.top, 54, for: .scrollIndicators)

            FloatingStickyHeader(fadeColor: AppTheme.pageBackground) {
                HStack {
                    LiquidGlassCircleButton(systemName: "chevron.left") { dismiss() }
                    Spacer()
                    Text("围栏计费")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    LiquidGlassCircleButton(systemName: "plus", tint: AppTheme.blue) {
                        showCreateEditor = true
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showCreateEditor) {
            NavigationStack {
                GeofenceEditView(existing: nil) {
                    Task { await vm.loadGeofences(api: appState.apiClient) }
                }
            }
        }
        .sheet(item: $editingFence) { fence in
            NavigationStack {
                GeofenceEditView(existing: fence) {
                    Task { await vm.loadGeofences(api: appState.apiClient) }
                }
            }
        }
        .task { await vm.loadGeofences(api: appState.apiClient) }
    }
}
