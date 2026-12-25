import SwiftUI
import Charts

struct DriveDetailView: View {
    let driveId: Int

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: DriveDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var mutationError: String?
    @State private var isPrivateMode = false
    @State private var showShareSheet = false
    @State private var showCategorySheet = false
    @State private var selectedChartOffset: Int?

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageBackground.ignoresSafeArea()

            if isLoading && detail == nil {
                ProgressView("加载行程详情...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorMessage, detail == nil {
                VStack {
                    Spacer()
                    EmptyStateCard(icon: "exclamationmark.triangle", title: "加载失败", subtitle: err, actionTitle: "返回") {
                        dismiss()
                    }
                    .padding()
                    Spacer()
                }
            } else if let d = detail {
                ScrollView {
                    VStack(spacing: -26) {
                        // Full-bleed top map (~320pt)
                        ZStack(alignment: .bottom) {
                            RouteMapView(
                                points: d.routePoints,
                                mode: .speedColored,
                                highlightPoint: highlightedRoutePoint(for: d),
                                showEndpoints: true,
                                edgeInsets: UIEdgeInsets(top: 90, left: 36, bottom: 52, right: 36),
                                isInteractive: true
                            )
                            .frame(height: 320)
                        }

                        // Overlapping rounded content sheet (negative VStack spacing eliminates trailing gap)
                        VStack(spacing: 14) {
                            Capsule()
                                .fill(Color.black.opacity(0.14))
                                .frame(width: 38, height: 4.5)
                                .padding(.top, 2)

                            overviewCard(d)
                            bentoCards(d)
                            tempElevationStrip(d)
                            chartsSection(d)
                        }
                        .padding(.horizontal, AppTheme.pagePadding)
                        .padding(.top, 10)
                        .padding(.bottom, 36)
                        .background(AppTheme.pageBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .zIndex(1)
                    }
                }
                .ignoresSafeArea(edges: .top)
            }

            // Floating top navigation overlay: left < back, right ONLY share button (7B-2)
            HStack {
                LiquidGlassCircleButton(systemName: "chevron.left") {
                    dismiss()
                }
                Spacer()
                if detail != nil {
                    LiquidGlassCircleButton(systemName: "square.and.arrow.up") {
                        showShareSheet = true
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showShareSheet) {
            if let d = detail {
                DriveShareSheet(detail: d)
            }
        }
        .sheet(isPresented: $showCategorySheet) {
            if let d = detail {
                BatchCategorySheet(title: "设置行程分类", subtitle: "\(d.startAddress) → \(d.endAddress)") { cat in
                    do {
                        try await appState.apiClient.batchTagDrives(driveIds: [d.driveId], category: cat)
                        detail?.category = cat
                        appState.notifyRecordsChanged()
                    } catch {
                        mutationError = error.localizedDescription
                    }
                }
            }
        }
        .alert("操作失败", isPresented: Binding(
            get: { mutationError != nil },
            set: { if !$0 { mutationError = nil } }
        )) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(mutationError ?? "")
        }
        .onAppear { appState.setLegacyTabBarHidden(true) }
        .onDisappear { appState.setLegacyTabBarHidden(false) }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let res = try await appState.apiClient.fetchDriveDetail(driveId: driveId)
            detail = res
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func highlightedRoutePoint(for d: DriveDetail) -> RoutePoint? {
        guard let t = selectedChartOffset, !d.routePoints.isEmpty, !d.series.speed.isEmpty else { return nil }
        guard let lastT = d.series.speed.last?.t, lastT > 0 else { return nil }
        let ratio = min(max(0, Double(t) / Double(lastT)), 1.0)
        let idx = min(d.routePoints.count - 1, max(0, Int((ratio * Double(d.routePoints.count - 1)).rounded())))
        return d.routePoints[idx]
    }

    // MARK: - Overview Card (Option B: Editorial Hero Anchor + Full-Width SoC Bar)
    private func overviewCard(_ d: DriveDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header row: date/time + category capsule + privacy toggle
            HStack(spacing: 8) {
                Text("\(Formatters.formatSectionDate(d.startDate)) · \(Formatters.formatTimeRange(startISO: d.startDate, endISO: d.endDate))")
                    .appFont(size: 12.5, weight: .medium)
                    .foregroundStyle(AppTheme.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 4)

                Button {
                    showCategorySheet = true
                } label: {
                    if let cat = d.category {
                        CategoryTagCapsule(category: cat)
                    } else {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("分类")
                                .appFont(size: 11, weight: .semibold)
                        }
                        .foregroundStyle(AppTheme.blue)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(AppTheme.blue.opacity(0.10))
                        .clipShape(Capsule())
                    }
                }
                .buttonStyle(TactilePillButtonStyle())

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { isPrivateMode.toggle() }
                } label: {
                    Image(systemName: isPrivateMode ? "eye.fill" : "eye.slash")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isPrivateMode ? AppTheme.blue : AppTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(Color.black.opacity(0.04))
                        .clipShape(Circle())
                }
                .buttonStyle(TactilePillButtonStyle())
            }

            // Editorial Hero Anchor: 32pt distance + duration pill on left; right-aligned route on right
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(format: "%.1f", d.distanceKm))
                            .numericFont(size: 32)
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("km")
                            .appFont(size: 14, weight: .semibold)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    HStack(spacing: 4) {
                        Image(systemName: "clock.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(Formatters.formatDuration(minutes: d.durationMin))
                            .appFont(size: 11.5, weight: .semibold, design: .rounded)
                            .monospacedDigit()
                    }
                    .foregroundStyle(AppTheme.blue)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(AppTheme.blue.opacity(0.10))
                    .clipShape(Capsule())
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 7) {
                        Text(Formatters.maskAddress(d.startAddress, isPrivate: isPrivateMode))
                            .appFont(size: 13, weight: .semibold)
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Circle()
                            .fill(AppTheme.green)
                            .frame(width: 7, height: 7)
                            .overlay(Circle().stroke(AppTheme.green.opacity(0.22), lineWidth: 2.5))
                    }
                    HStack(spacing: 7) {
                        Text(Formatters.maskAddress(d.endAddress, isPrivate: isPrivateMode))
                            .appFont(size: 13, weight: .semibold)
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Circle()
                            .fill(AppTheme.red)
                            .frame(width: 7, height: 7)
                            .overlay(Circle().stroke(AppTheme.red.opacity(0.22), lineWidth: 2.5))
                    }
                }
            }

            // Full-width SoC & range progress bar
            VStack(spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    let s = d.startBatteryLevel.map { "\($0)%" } ?? "--"
                    let e = d.endBatteryLevel.map { "\($0)%" } ?? "--"
                    Text("电量 \(s) → \(e)")
                        .appFont(size: 12, weight: .bold, design: .rounded)
                        .foregroundStyle(AppTheme.textPrimary)
                        .monospacedDigit()
                    if let sVal = d.startBatteryLevel, let eVal = d.endBatteryLevel {
                        Text("(\(eVal - sVal >= 0 ? "+\(eVal - sVal)" : "\(eVal - sVal)")%)")
                            .appFont(size: 11.5, weight: .bold, design: .rounded)
                            .foregroundStyle(Color(hex: 0xD97706))
                            .monospacedDigit()
                    }
                    Spacer(minLength: 4)
                    if let sr = d.startRangeKm, let er = d.endRangeKm {
                        Text(String(format: "续航 %.1f → %.1f km", sr, er))
                            .appFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(AppTheme.textSecondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }

                if let sVal = d.startBatteryLevel, let eVal = d.endBatteryLevel {
                    let startFrac = CGFloat(min(max(sVal, 0), 100)) / 100.0
                    let endFrac = CGFloat(min(max(eVal, 0), 100)) / 100.0
                    let spanMax = max(startFrac, endFrac)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.black.opacity(0.08))
                            Capsule()
                                .fill(AppTheme.orange.opacity(0.35))
                                .frame(width: max(4, geo.size.width * spanMax))
                            Capsule()
                                .fill(AppTheme.green)
                                .frame(width: max(4, geo.size.width * endFrac))
                        }
                    }
                    .frame(height: 6)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(AppTheme.metricBoxBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .appCard()
    }

    // MARK: - 2-Col Bento Cards
    private func bentoCards(_ d: DriveDetail) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Left: Energy Card
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "leaf.fill").font(.system(size: 12)).foregroundStyle(AppTheme.green)
                    Text("平均能耗").appFont(size: 12.5, weight: .semibold).foregroundStyle(AppTheme.green)
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(d.displayAvgEfficiencyKwh100km.map { String(format: "%.1f", $0) } ?? "--")
                        .numericFont(size: 24)
                    Text("kWh/100km").appFont(size: 10.5).foregroundStyle(AppTheme.textSecondary)
                }

                // Achievement ring
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .stroke(AppTheme.metricBoxBackground, lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: min(1.0, Double(d.rangeAchievementPct ?? 0) / 100.0))
                            .stroke(AppTheme.teal, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(d.rangeAchievementPct.map { "\($0)%" } ?? "--")
                            .appFont(size: 12, weight: .bold, design: .rounded)
                            .monospacedDigit()
                    }
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("续航达成率").appFont(size: 11, weight: .medium).foregroundStyle(AppTheme.textSecondary)
                        Text(String(format: "%.1f / %.1f km", d.distanceKm, d.rangeUsedKm ?? 0))
                            .appFont(size: 10.5)
                            .foregroundStyle(AppTheme.textTertiary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(height: 50, alignment: .center)

                Divider()

                VStack(spacing: 7) {
                    kvRow("续航消耗", String(format: "%.1f km", d.rangeUsedKm ?? 0))
                    kvRow("消耗电量", String(format: "%.1f kWh", d.energyConsumedKwh))
                    kvRow("动能回收", String(format: "%.1f kWh", d.regenKwh), valueColor: AppTheme.darkGreen)
                    kvRow("行车费用", Formatters.formatCurrency(d.driveCost))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .appCard(padding: 14)

            // Right: Speed Card
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "speedometer").font(.system(size: 12)).foregroundStyle(AppTheme.blue)
                    Text("平均速度").appFont(size: 12.5, weight: .semibold).foregroundStyle(AppTheme.blue)
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(String(format: "%.1f", d.avgSpeedKmh))
                        .numericFont(size: 24)
                    Text("km/h").appFont(size: 11).foregroundStyle(AppTheme.textSecondary)
                }

                // 4-color speed distribution bar
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        let sd = d.speedDistribution
                        let total = max(1, sd.s0_20 + sd.s20_40 + sd.s40_80 + sd.s80Plus)
                        HStack(spacing: 2) {
                            Capsule().fill(AppTheme.red).frame(width: max(4, geo.size.width * CGFloat(sd.s0_20) / CGFloat(total) - 1.5))
                            Capsule().fill(AppTheme.orange).frame(width: max(4, geo.size.width * CGFloat(sd.s20_40) / CGFloat(total) - 1.5))
                            Capsule().fill(AppTheme.green).frame(width: max(4, geo.size.width * CGFloat(sd.s40_80) / CGFloat(total) - 1.5))
                            Capsule().fill(AppTheme.darkGreen).frame(width: max(4, geo.size.width * CGFloat(sd.s80Plus) / CGFloat(total) - 1.5))
                        }
                    }
                    .frame(height: 6)

                    let sd = d.speedDistribution
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            bandLegend(color: AppTheme.red, label: "0-20", pct: sd.s0_20)
                            bandLegend(color: AppTheme.orange, label: "20-40", pct: sd.s20_40)
                        }
                        HStack(spacing: 6) {
                            bandLegend(color: AppTheme.green, label: "40-80", pct: sd.s40_80)
                            bandLegend(color: AppTheme.darkGreen, label: "80+", pct: sd.s80Plus)
                        }
                    }
                }
                .frame(height: 50, alignment: .center)

                Divider()

                VStack(spacing: 7) {
                    kvRow("最高速度", "\(d.maxSpeedKmh) km/h")
                    kvRow("最大功率", "\(d.maxPowerKw) kW")
                    kvRow("拥堵时长", "\(d.congestionMin)min", valueColor: AppTheme.orange)
                    kvRow("急刹次数*", "\(d.harshBrakeCount) 次")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .appCard(padding: 14)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func kvRow(_ label: String, _ value: String, valueColor: Color = AppTheme.textPrimary) -> some View {
        HStack {
            Text(label)
                .appFont(size: 11.5)
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .appFont(size: 11.5, weight: .semibold, design: .rounded)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
        }
    }

    private func bandLegend(color: Color, label: String, pct: Int) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text("\(label) \(pct)%")
                .appFont(size: 9.5, weight: .medium)
                .foregroundStyle(AppTheme.textSecondary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Temperature & Elevation Strip
    private func tempElevationStrip(_ d: DriveDetail) -> some View {
        HStack {
            HStack(spacing: 6) {
                Image(systemName: "thermometer.medium")
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.blue)
                let outT = d.outsideTempAvg.map { String(format: "%.1f°", $0) } ?? "--"
                let inT = d.insideTempAvg.map { String(format: "%.1f°C", $0) } ?? "--"
                Text("车外 \(outT) · 车内 \(inT)")
                    .appFont(size: 12.5, weight: .medium)
                    .foregroundStyle(AppTheme.textPrimary)
                    .monospacedDigit()
            }

            Spacer()

            if d.hasElevation, let up = d.elevationGainM, let down = d.elevationLossM {
                HStack(spacing: 5) {
                    Image(systemName: "mountain.2.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.brown)
                    Text("↑\(up) ↓\(down) m")
                        .appFont(size: 12.5, weight: .medium)
                        .foregroundStyle(AppTheme.textPrimary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 2)
    }

    // MARK: - 3 Swift Charts (speed / power / elevation; NO battery or temperature chart)
    private func chartsSection(_ d: DriveDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分析")
                .appFont(size: 15, weight: .bold)
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.horizontal, 4)

            speedChartCard(d)
            powerChartCard(d)
            if d.hasElevation && !d.series.elevation.isEmpty {
                elevationChartCard(d)
            }

            Text("* 急刹次数基于采样速度差分（≤ -3.5 m/s²，5s 防抖）估算，仅供参考。")
                .appFont(size: 11)
                .foregroundStyle(AppTheme.textTertiary)
                .padding(.horizontal, 6)
        }
    }

    private func speedChartCard(_ d: DriveDetail) -> some View {
        let sel = nearestPoint(in: d.series.speed, to: selectedChartOffset)
        return chartCard(title: "速度", badge: "峰值 \(d.maxSpeedKmh) km/h", accent: AppTheme.blue) {
            Chart {
                ForEach(d.series.speed) { pt in
                    AreaMark(x: .value("时间", pt.t), y: .value("速度", pt.v))
                        .foregroundStyle(
                            LinearGradient(colors: [AppTheme.blue.opacity(0.28), AppTheme.blue.opacity(0.02)], startPoint: .top, endPoint: .bottom)
                        )
                    LineMark(x: .value("时间", pt.t), y: .value("速度", pt.v))
                        .foregroundStyle(AppTheme.blue)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                if let sel {
                    RuleMark(x: .value("选中", sel.t))
                        .foregroundStyle(AppTheme.blue.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            tooltipPill(
                                time: formattedPointTime(sel, driveStartISO: d.startDate),
                                value: String(format: "%.1f km/h", sel.v),
                                accent: AppTheme.blue
                            )
                        }
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(AppTheme.blue)
                        .symbolSize(55)
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(.white)
                        .symbolSize(16)
                }
            }
            .chartXAxis(.hidden)
            .chartXSelection(value: $selectedChartOffset)
            .frame(height: 128)
        }
    }

    private func powerChartCard(_ d: DriveDetail) -> some View {
        let sel = nearestPoint(in: d.series.power, to: selectedChartOffset)
        return chartCard(title: "功率", badge: "驱动 \(d.maxPowerKw) kW · 回收 \(d.maxRegenKw) kW", accent: AppTheme.orange) {
            Chart {
                RuleMark(y: .value("零线", 0.0))
                    .foregroundStyle(AppTheme.divider)
                ForEach(d.series.power) { pt in
                    BarMark(x: .value("时间", pt.t), y: .value("功率", pt.v))
                        .foregroundStyle(pt.v >= 0 ? AppTheme.orange : AppTheme.green)
                }
                if let sel {
                    let dotColor = sel.v >= 0 ? AppTheme.orange : AppTheme.green
                    RuleMark(x: .value("选中", sel.t))
                        .foregroundStyle(dotColor.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            tooltipPill(
                                time: formattedPointTime(sel, driveStartISO: d.startDate),
                                value: String(format: "%+.1f kW", sel.v),
                                accent: dotColor
                            )
                        }
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(dotColor)
                        .symbolSize(55)
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(.white)
                        .symbolSize(16)
                }
            }
            .chartXAxis(.hidden)
            .chartXSelection(value: $selectedChartOffset)
            .frame(height: 136)
        }
    }

    private func elevationChartCard(_ d: DriveDetail) -> some View {
        let minE = d.elevationMinM ?? 0
        let maxE = d.elevationMaxM ?? 0
        let sel = nearestPoint(in: d.series.elevation, to: selectedChartOffset)
        return chartCard(title: "海拔", badge: "\(minE)m ~ \(maxE)m", accent: AppTheme.brown) {
            Chart {
                ForEach(d.series.elevation) { pt in
                    AreaMark(x: .value("时间", pt.t), y: .value("海拔", pt.v))
                        .foregroundStyle(
                            LinearGradient(colors: [AppTheme.amber.opacity(0.32), AppTheme.amber.opacity(0.03)], startPoint: .top, endPoint: .bottom)
                        )
                    LineMark(x: .value("时间", pt.t), y: .value("海拔", pt.v))
                        .foregroundStyle(AppTheme.brown)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                if let sel {
                    RuleMark(x: .value("选中", sel.t))
                        .foregroundStyle(AppTheme.brown.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            tooltipPill(
                                time: formattedPointTime(sel, driveStartISO: d.startDate),
                                value: "\(Int(sel.v.rounded())) m",
                                accent: AppTheme.brown
                            )
                        }
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(AppTheme.brown)
                        .symbolSize(55)
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(.white)
                        .symbolSize(16)
                }
            }
            .chartXAxis(.hidden)
            .chartXSelection(value: $selectedChartOffset)
            .frame(height: 120)
        }
    }

    private func nearestPoint(in points: [DriveSeriesPoint], to targetT: Int?) -> DriveSeriesPoint? {
        guard let targetT, !points.isEmpty else { return nil }
        var low = 0
        var high = points.count - 1
        while low < high {
            let mid = (low + high) / 2
            if points[mid].t < targetT {
                low = mid + 1
            } else {
                high = mid
            }
        }
        if low > 0 && abs(points[low - 1].t - targetT) <= abs(points[low].t - targetT) {
            return points[low - 1]
        }
        return points[low]
    }

    private func formattedPointTime(_ pt: DriveSeriesPoint, driveStartISO: String) -> String {
        if let parsed = Formatters.parseISO(pt.ts) {
            return Formatters.formatHHMM(parsed)
        }
        if let start = Formatters.parseISO(driveStartISO) {
            return Formatters.formatHHMM(start.addingTimeInterval(TimeInterval(pt.t)))
        }
        return "\(pt.t / 60)min"
    }

    private func tooltipPill(time: String, value: String, accent: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(accent)
                .frame(width: 6, height: 6)
            Text(time)
                .appFont(size: 10.5, weight: .medium, design: .rounded)
                .foregroundStyle(AppTheme.textSecondary)
            Text(value)
                .appFont(size: 11, weight: .bold, design: .rounded)
                .foregroundStyle(AppTheme.textPrimary)
        }
        .monospacedDigit()
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.white)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(accent.opacity(0.32), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.10), radius: 6, x: 0, y: 2)
    }

    private func chartCard<Content: View>(title: String, badge: String, accent: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 3, height: 13)
                    Text(title).appFont(size: 14, weight: .semibold).foregroundStyle(AppTheme.textPrimary)
                }
                Spacer()
                Text(badge)
                    .appFont(size: 11.5, weight: .medium, design: .rounded)
                    .foregroundStyle(AppTheme.textSecondary)
                    .monospacedDigit()
            }
            content()
        }
        .appCard(padding: 14)
    }
}
