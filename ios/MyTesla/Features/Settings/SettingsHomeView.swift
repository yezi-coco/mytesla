import SwiftUI

enum SettingsRoute: Hashable {
    case connection
    case footprint
    case geofences
    case chargingStations
    case categories
    case fonts
}

struct SettingsHomeView: View {
    @Environment(AppState.self) private var appState
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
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

                        // Group 2: 数据与记录 (ONLY 我的足迹 / 围栏计费 / 行程分类; NO ADAS/成就/年度回顾/电池健康/地点洞察/哨兵!)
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
