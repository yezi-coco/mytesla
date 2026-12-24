import SwiftUI

struct DrivePosterConfig: Equatable {
    var primaryMetric: String = "distance" // distance | efficiency | duration
    var showMap: Bool = true
    var speedColoredRoute: Bool = true
    var showCarImage: Bool = true
    var showStartAddress: Bool = true
    var showEndAddress: Bool = true
}

struct DriveShareSheet: View {
    let detail: DriveDetail

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appFontConfig) private var fontConfig
    @State private var config = DrivePosterConfig()
    @State private var showSettings = false
    @State private var mapSnapshot: UIImage?
    @State private var shareImage: UIImage?
    @State private var showActivity = false
    @State private var toastMessage: String?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                AppTheme.pageBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        DriveSharePosterView(detail: detail, config: config, mapSnapshot: mapSnapshot, isExporting: false)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: Color.black.opacity(0.08), radius: 18, x: 0, y: 8)
                            .padding(.horizontal, 18)
                            .padding(.top, 12)

                        // Action buttons
                        HStack(spacing: 12) {
                            Button {
                                Task { await savePosterToPhotos() }
                            } label: {
                                Label("保存到相册", systemImage: "square.and.arrow.down")
                                    .appFont(size: 14.5, weight: .semibold)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(AppTheme.blue)
                                    .clipShape(Capsule())
                            }

                            Button {
                                Task {
                                    await ensureMapSnapshotIfNeeded()
                                    if let img = PhotoSaver.renderImage(from: exportCanvas, scale: 3.0) {
                                        shareImage = img
                                        showActivity = true
                                    }
                                }
                            } label: {
                                Label("分享", systemImage: "square.and.arrow.up")
                                    .appFont(size: 14.5, weight: .semibold)
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Color.white)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(AppTheme.divider, lineWidth: 1))
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 28)
                    }
                }

                if let toastMessage {
                    Text(toastMessage)
                        .appFont(size: 13.5, weight: .semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.82))
                        .clipShape(Capsule())
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("分享行程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                // Top-right ONLY gear settings icon (7A-1: layer toggle removed)
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            DriveShareSettingsSheet(config: $config)
        }
        .sheet(isPresented: $showActivity) {
            if let shareImage {
                ActivityShareSheet(items: [shareImage])
            }
        }
        .task(id: config.speedColoredRoute) {
            await loadMapSnapshot()
        }
    }

    private var exportCanvas: some View {
        DriveSharePosterView(detail: detail, config: config, mapSnapshot: mapSnapshot, isExporting: true)
            .frame(width: 360)
            .background(Color.white)
            .environment(\.appFontConfig, fontConfig)
    }

    private func loadMapSnapshot() async {
        guard !detail.routePoints.isEmpty else { return }
        let style: RouteSnapshotStyle = config.speedColoredRoute ? .speedColored : .blue
        if let img = await RouteSnapshotView.renderSnapshot(
            points: detail.routePoints,
            size: CGSize(width: 324, height: 170),
            style: style,
            showEndpoints: true
        ), !Task.isCancelled {
            mapSnapshot = img
        }
    }

    private func ensureMapSnapshotIfNeeded() async {
        if config.showMap && !detail.routePoints.isEmpty && mapSnapshot == nil {
            await loadMapSnapshot()
        }
    }

    private func savePosterToPhotos() async {
        await ensureMapSnapshotIfNeeded()
        guard let img = PhotoSaver.renderImage(from: exportCanvas, scale: 3.0) else { return }
        let res = await PhotoSaver.saveToLibrary(img)
        withAnimation {
            switch res {
            case .success:
                toastMessage = "已保存高清海报到相册"
            case .failure(let err):
                toastMessage = err.localizedDescription
            }
        }
        try? await Task.sleep(nanoseconds: 2_200_000_000)
        withAnimation { toastMessage = nil }
    }
}

struct DriveSharePosterView: View {
    let detail: DriveDetail
    let config: DrivePosterConfig
    let mapSnapshot: UIImage?
    let isExporting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(detail.carName)
                        .appFont(size: 15, weight: .bold)
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("\(Formatters.formatSectionDate(detail.startDate)) · \(Formatters.formatTimeRange(startISO: detail.startDate, endISO: detail.endDate))")
                        .appFont(size: 11.5)
                        .foregroundStyle(AppTheme.textSecondary)
                        .monospacedDigit()
                }
                Spacer()
                Text("MyTesla")
                    .appFont(size: 11, weight: .bold, design: .rounded)
                    .foregroundStyle(AppTheme.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppTheme.blue.opacity(0.1))
                    .clipShape(Capsule())
            }

            // Route map snapshot (renders reliably in both live preview and ImageRenderer PNG export)
            if config.showMap && !detail.routePoints.isEmpty {
                Group {
                    if let mapSnapshot {
                        Image(uiImage: mapSnapshot)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Color(hex: 0xEEF4FA)
                            ProgressView()
                        }
                    }
                }
                .frame(height: 170)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            // Start / End addresses
            if config.showStartAddress || config.showEndAddress {
                VStack(alignment: .leading, spacing: 5) {
                    if config.showStartAddress {
                        HStack(spacing: 6) {
                            Circle().fill(AppTheme.green).frame(width: 7, height: 7)
                            Text(detail.startAddress)
                                .appFont(size: 12.5, weight: .medium)
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                        }
                    }
                    if config.showEndAddress {
                        HStack(spacing: 6) {
                            Circle().fill(AppTheme.red).frame(width: 7, height: 7)
                            Text(detail.endAddress)
                                .appFont(size: 12.5, weight: .medium)
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            // Primary KPI + optional Model Y silhouette
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(primaryLabel)
                            .appFont(size: 12, weight: .medium)
                            .foregroundStyle(AppTheme.textSecondary)
                        if !isExporting {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(AppTheme.textTertiary)
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(primaryValue)
                            .numericFont(size: 38)
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(primaryUnit)
                            .appFont(size: 14, weight: .semibold)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                Spacer()
                if config.showCarImage {
                    ModelYSilhouetteView(height: 52)
                }
            }

            // 3 Core metrics
            HStack(spacing: 0) {
                posterMetric("里程", String(format: "%.1f km", detail.distanceKm))
                posterMetric("时长", Formatters.formatDuration(minutes: detail.durationMin))
                posterMetric("能耗", detail.displayAvgEfficiencyKwh100km.map { String(format: "%.1f kWh/100km", $0) } ?? "--")
            }
            .padding(.vertical, 12)
            .background(Color(hex: 0xF8FAFC))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            // 4 Secondary metrics
            HStack(spacing: 8) {
                miniStat("极速", "\(detail.maxSpeedKmh) km/h")
                miniStat("达成率", detail.rangeAchievementPct.map { "\($0)%" } ?? "--")
                miniStat("回收", String(format: "%.1f kWh", detail.regenKwh))
                miniStat("费用", Formatters.formatCurrency(detail.driveCost))
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [Color.white, Color(hex: 0xF1F5F9)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var primaryLabel: String {
        switch config.primaryMetric {
        case "efficiency": return "平均能耗"
        case "duration": return "行驶时长"
        default: return "行驶里程"
        }
    }

    private var primaryValue: String {
        switch config.primaryMetric {
        case "efficiency": return detail.displayAvgEfficiencyKwh100km.map { String(format: "%.1f", $0) } ?? "--"
        case "duration": return Formatters.formatDuration(minutes: detail.durationMin)
        default: return String(format: "%.1f", detail.distanceKm)
        }
    }

    private var primaryUnit: String {
        switch config.primaryMetric {
        case "efficiency": return "kWh/100km"
        case "duration": return ""
        default: return "km"
        }
    }

    private func posterMetric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .appFont(size: 14.5, weight: .bold, design: .rounded)
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
            Text(label)
                .appFont(size: 11)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func miniStat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .appFont(size: 11.5, weight: .semibold, design: .rounded)
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .appFont(size: 10)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct DriveShareSettingsSheet: View {
    @Binding var config: DrivePosterConfig
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("主指标") {
                    Picker("高亮指标", selection: $config.primaryMetric) {
                        Text("行驶里程").tag("distance")
                        Text("平均能耗").tag("efficiency")
                        Text("行驶时长").tag("duration")
                    }
                    .pickerStyle(.segmented)
                }

                Section("海报元素开关") {
                    Toggle("显示轨迹地图", isOn: $config.showMap)
                    Toggle("速度着色轨迹", isOn: $config.speedColoredRoute)
                    Toggle("显示车型图", isOn: $config.showCarImage)
                    Toggle("显示起点地址", isOn: $config.showStartAddress)
                    Toggle("显示终点地址", isOn: $config.showEndAddress)
                }
            }
            .navigationTitle("分享设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}
