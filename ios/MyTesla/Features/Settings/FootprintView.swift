import SwiftUI

struct FootprintView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = SettingsViewModel()

    @State private var selectedYear: Int? = nil // nil = 全部时间
    @State private var shareImage: UIImage?
    @State private var showActivity = false

    private let currentYear = Calendar.current.component(.year, from: Date())

    var body: some View {
        ZStack {
            FootprintMapView(cities: vm.footprint?.cities ?? [])
                .ignoresSafeArea()

            // Top floating navigation bar
            VStack {
                HStack {
                    LiquidGlassCircleButton(systemName: "chevron.left") { dismiss() }
                    Spacer()
                    LiquidGlassPill {
                        Menu {
                            Button("全部时间") { selectedYear = nil }
                            Button("\(currentYear) 年") { selectedYear = currentYear }
                            Button("\(currentYear - 1) 年") { selectedYear = currentYear - 1 }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text(selectedYear.map { "\($0)" } ?? "全部")
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(AppTheme.textPrimary)
                            .padding(.horizontal, 8)
                            .frame(height: 32)
                        }

                        Divider().frame(height: 16)

                        Button {
                            if let fp = vm.footprint,
                               let img = PhotoSaver.renderImage(from: footprintSummaryCard(fp).frame(width: 340).padding(), scale: 3.0) {
                                shareImage = img
                                showActivity = true
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .frame(width: 34, height: 32)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()

                // Bottom frosted glass summary card matching screenshot
                if let fp = vm.footprint {
                    footprintSummaryCard(fp)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showActivity) {
            if let shareImage { ActivityShareSheet(items: [shareImage]) }
        }
        .onAppear { appState.setLegacyTabBarHidden(true) }
        .onDisappear { appState.setLegacyTabBarHidden(false) }
        .task(id: selectedYear) {
            await vm.loadFootprint(year: selectedYear, api: appState.apiClient)
        }
    }

    private func footprintSummaryCard(_ fp: FootprintResponse) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("我的城市")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.blue)
                    Text(selectedYear.map { "\($0)年" } ?? "全部时间")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Text("足迹总览")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)

                HStack(spacing: 6) {
                    Text("\(fp.litCityCount) 点亮城市")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(AppTheme.blue)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(AppTheme.blue.opacity(0.12))
                        .clipShape(Capsule())
                    Text("\(fp.litCornerCount) 点亮角落")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.06))
                        .clipShape(Capsule())
                }
            }

            Spacer()

            Rectangle()
                .fill(AppTheme.blue.opacity(0.55))
                .frame(width: 2.5, height: 50)
                .clipShape(Capsule())

            VStack(alignment: .trailing, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(fp.activeDays)")
                        .numericFont(size: 18)
                    Text("天").font(.system(size: 11.5)).foregroundStyle(AppTheme.textSecondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(String(format: "%.0f", fp.totalDistanceKm))
                        .numericFont(size: 18)
                    Text("km").font(.system(size: 11.5)).foregroundStyle(AppTheme.textSecondary)
                }
            }
            .foregroundStyle(AppTheme.textPrimary)
        }
        .padding(16)
        .liquidGlassRoundedRect(cornerRadius: 22, interactive: false)
    }
}
