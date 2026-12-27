import SwiftUI

enum SettingsRoute: Hashable {
    case connection
    case footprint
    case geofences
    case chargingStations
    case categories
    case fonts
}

private struct SavedPlaceEditTarget: Identifiable {
    let key: String // "home" | "work"
    var id: String { key }
}

struct SettingsHomeView: View {
    @Environment(AppState.self) private var appState
    @State private var path = NavigationPath()
    @State private var savedPlaces: [SavedPlaceItem] = []
    @State private var editingPlace: SavedPlaceEditTarget? = nil

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .top) {
                AppTheme.pageBackground.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Large title "设置" (NO 2026 badge per PRD v1.1)
                        Text("设置")
                            .appFont(size: 32, weight: .bold)
                            .foregroundStyle(AppTheme.textPrimary)
                            .padding(.top, 10)
                            .padding(.horizontal, 4)

                        // Group 1: 连接与车辆 (NO 通知开关)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("连接与车辆")
                                .appFont(size: 13, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                                .padding(.horizontal, 12)

                            VStack(spacing: 0) {
                                Button {
                                    path.append(SettingsRoute.connection)
                                } label: {
                                    HStack(spacing: 12) {
                                        iconTile(systemName: "cloud.fill", color: AppTheme.cyan)
                                        Text("连接服务")
                                            .appFont(size: 16, weight: .medium)
                                            .foregroundStyle(AppTheme.textPrimary)
                                        Spacer()
                                        Text(connectionStatusText)
                                            .appFont(size: 11.5, weight: .semibold)
                                            .foregroundStyle(connectionStatusColor)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 3.5)
                                            .background(connectionStatusColor.opacity(0.13))
                                            .clipShape(Capsule())
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(AppTheme.textTertiary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(TactileRowButtonStyle())

                                Divider().padding(.leading, 58)

                                if appState.cars.count > 1 {
                                    Menu {
                                        ForEach(appState.cars) { car in
                                            Button {
                                                appState.selectedCarId = car.id
                                                appState.sessionVersion += 1
                                            } label: {
                                                let currentId = appState.selectedCarId ?? appState.cars.first?.id
                                                if currentId == car.id {
                                                    Label(car.name, systemImage: "checkmark")
                                                } else {
                                                    Text(car.name)
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            iconTile(systemName: "car.fill", color: AppTheme.blue)
                                            Text("当前车辆")
                                                .appFont(size: 16, weight: .medium)
                                                .foregroundStyle(AppTheme.textPrimary)
                                            Spacer()
                                            Text(appState.selectedCarName)
                                                .appFont(size: 14.5)
                                                .foregroundStyle(AppTheme.textSecondary)
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(AppTheme.textTertiary)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 14)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(TactileRowButtonStyle())
                                } else {
                                    HStack(spacing: 12) {
                                        iconTile(systemName: "car.fill", color: AppTheme.blue)
                                        Text("当前车辆")
                                            .appFont(size: 16, weight: .medium)
                                            .foregroundStyle(AppTheme.textPrimary)
                                        Spacer()
                                        Text(appState.selectedCarName)
                                            .appFont(size: 14.5)
                                            .foregroundStyle(AppTheme.textSecondary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 14)
                                }
                            }
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                            .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 2)
                        }

                        // Group 2: 常用地点 (direct 家 & 公司 rows, no secondary list page)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("常用地点")
                                .appFont(size: 13, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                                .padding(.horizontal, 12)

                            VStack(spacing: 0) {
                                savedPlaceRow(
                                    key: "home",
                                    icon: "house.fill",
                                    color: AppTheme.green,
                                    title: "家"
                                )
                                Divider().padding(.leading, 58)
                                savedPlaceRow(
                                    key: "work",
                                    icon: "building.2.fill",
                                    color: AppTheme.blue,
                                    title: "公司"
                                )
                            }
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                            .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 2)
                        }

                        // Group 3: 数据与记录 (ONLY 我的足迹 / 围栏计费 / 充电站 / 行程分类)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("数据与记录")
                                .appFont(size: 13, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                                .padding(.horizontal, 12)

                            VStack(spacing: 0) {
                                navRow(icon: "shoeprints.fill", color: AppTheme.blue, title: "我的足迹") {
                                    path.append(SettingsRoute.footprint)
                                }
                                Divider().padding(.leading, 58)
                                navRow(icon: "mappin.and.ellipse", color: AppTheme.red, title: "围栏计费") {
                                    path.append(SettingsRoute.geofences)
                                }
                                Divider().padding(.leading, 58)
                                navRow(icon: "bolt.fill", color: AppTheme.teal, title: "充电站") {
                                    path.append(SettingsRoute.chargingStations)
                                }
                                Divider().padding(.leading, 58)
                                navRow(icon: "tag.fill", color: AppTheme.purple, title: "行程分类") {
                                    path.append(SettingsRoute.categories)
                                }
                                Divider().padding(.leading, 58)
                                HStack(spacing: 12) {
                                    iconTile(systemName: "battery.100percent.bolt", color: AppTheme.amber)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("慢充校准提醒")
                                            .appFont(size: 16, weight: .medium)
                                            .foregroundStyle(AppTheme.textPrimary)
                                        Text("超 30 天未慢充至 95% 时提醒")
                                            .appFont(size: 11.5)
                                            .foregroundStyle(AppTheme.textSecondary)
                                    }
                                    Spacer()
                                    Toggle(
                                        "",
                                        isOn: Binding(
                                            get: { appState.slowChargeReminderEnabled },
                                            set: { appState.slowChargeReminderEnabled = $0 }
                                        )
                                    )
                                    .labelsHidden()
                                    .tint(AppTheme.green)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                            .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 2)
                        }

                        // Group 3: 外观与显示
                        VStack(alignment: .leading, spacing: 8) {
                            Text("外观与显示")
                                .appFont(size: 13, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                                .padding(.horizontal, 12)

                            VStack(spacing: 0) {
                                Button {
                                    path.append(SettingsRoute.fonts)
                                } label: {
                                    HStack(spacing: 12) {
                                        iconTile(systemName: "textformat", color: AppTheme.skyBlue)
                                        Text("字体设置")
                                            .appFont(size: 16, weight: .medium)
                                            .foregroundStyle(AppTheme.textPrimary)
                                        Spacer()
                                        Text(appState.fontSummaryText)
                                            .appFont(size: 13)
                                            .foregroundStyle(AppTheme.textSecondary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(AppTheme.textTertiary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(TactileRowButtonStyle())
                            }
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                            .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 2)
                        }
                    }
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.bottom, AppTheme.scrollBottomInset)
                }

                // Subtle status-bar feathering scrim so scrolled rows don't clash with time/battery text
                LinearGradient(
                    stops: [
                        .init(color: AppTheme.pageBackground.opacity(0.95), location: 0.0),
                        .init(color: AppTheme.pageBackground.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 18)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
            }
            .toolbar(.hidden, for: .navigationBar)
            .enableSwipeBack()
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .connection:
                    ConnectionSettingsView(isOnboarding: false)
                case .footprint:
                    FootprintView()
                case .geofences:
                    GeofenceListView()
                case .chargingStations:
                    ChargingStationListView()
                case .categories:
                    CategoriesView()
                case .fonts:
                    FontSettingsView()
                }
            }
        }
        .onChange(of: path.count) { _, count in
            if count == 0 { appState.setLegacyTabBarHidden(false) }
        }
        .sheet(item: $editingPlace) { target in
            NavigationStack {
                SavedPlaceEditView(
                    placeKey: target.key,
                    existing: savedPlace(for: target.key)
                ) {
                    Task { await loadSavedPlaces() }
                }
            }
        }
        .task(id: appState.sessionVersion) {
            await loadSavedPlaces()
        }
        .onChange(of: appState.recordsRevision) { _, _ in
            Task { await loadSavedPlaces() }
        }
    }

    private func savedPlace(for key: String) -> SavedPlaceItem? {
        savedPlaces.first(where: { $0.placeKey == key })
    }

    private func loadSavedPlaces() async {
        guard appState.isConfigured else { return }
        if let list = try? await appState.apiClient.fetchSavedPlaces() {
            savedPlaces = list
        }
    }

    private func savedPlaceRow(key: String, icon: String, color: Color, title: String) -> some View {
        let existing = savedPlace(for: key)
        let detailText: String = {
            guard let existing else { return "未设置" }
            let trimmed = existing.address.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "已设置" : trimmed
        }()
        return Button {
            editingPlace = SavedPlaceEditTarget(key: key)
        } label: {
            HStack(spacing: 12) {
                iconTile(systemName: icon, color: color)
                Text(title)
                    .appFont(size: 16, weight: .medium)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer(minLength: 8)
                Text(detailText)
                    .appFont(size: 13.5)
                    .foregroundStyle(existing == nil ? AppTheme.textTertiary : AppTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileRowButtonStyle())
    }

    private func iconTile(systemName: String, color: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(color.opacity(0.14))
                .frame(width: 30, height: 30)
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
        }
    }

    private func navRow(icon: String, color: Color, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                iconTile(systemName: icon, color: color)
                Text(title)
                    .appFont(size: 16, weight: .medium)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileRowButtonStyle())
    }

    private var connectionStatusText: String {
        if appState.isDemoMode { return "演示模式" }
        if appState.health?.databaseConnected == true { return "云服务可用" }
        return "待检查"
    }

    private var connectionStatusColor: Color {
        if appState.isDemoMode { return AppTheme.orange }
        if appState.health?.databaseConnected == true { return AppTheme.green }
        return AppTheme.textSecondary
    }
}
