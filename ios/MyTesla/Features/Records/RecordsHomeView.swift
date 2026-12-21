import SwiftUI

enum RecordsRoute: Hashable {
    case drive(Int)
    case parking(String)
    case charge(Int)
}

struct RecordsHomeView: View {
    @Environment(AppState.self) private var appState
    @StateObject private var vm = RecordsViewModel()

    @State private var path = NavigationPath()
    @State private var showFilterSheet = false
    @State private var showBatchSheet = false
    @State private var editingParking: TimelineItem?
    @State private var editingCharge: TimelineItem?
    @State private var editingChargeParking: TimelineItem?
    @State private var showStationPromo = false
    @State private var promoStationForEdit: SuggestedChargingStation? = nil

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .top) {
                AppTheme.pageBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        // Active filter pill summary if filtered
                        if vm.hasActiveFilter && !vm.isBatchMode {
                            activeFilterBanner
                        }

                        // Frequent charging station TOU prompt banner (auto-hidden when filtered or in batch mode)
                        if !vm.hasActiveFilter && !vm.isBatchMode, let station = vm.suggestedStation {
                            FrequentStationBanner(
                                station: station,
                                onTap: { showStationPromo = true },
                                onDismiss: { Task { await vm.dismissSuggestedStation(api: appState.apiClient) } }
                            )
                        }

                        // Recent Drive Card (auto-hidden when filter is active or in batch mode)
                        if !vm.hasActiveFilter && !vm.isBatchMode, let recent = vm.recentDrive {
                            RecentDriveCard(drive: recent) {
                                path.append(RecordsRoute.drive(recent.driveId))
                            }
                        }

                        // Recent Charge Card directly below Recent Drive Card
                        if !vm.hasActiveFilter && !vm.isBatchMode, let recentCharge = vm.recentCharge {
                            RecentChargeCard(charge: recentCharge) {
                                path.append(RecordsRoute.charge(recentCharge.chargeId))
                            }
                        }

                        if vm.isLoading && vm.items.isEmpty {
                            ProgressView("加载行程记录中...")
                                .padding(.vertical, 48)
                        } else if let err = vm.errorMessage, vm.items.isEmpty {
                            EmptyStateCard(
                                icon: "wifi.exclamationmark",
                                title: "无法获取记录",
                                subtitle: err,
                                actionTitle: "重试"
                            ) {
                                Task { await vm.loadAll(api: appState.apiClient) }
                            }
                        } else if vm.items.isEmpty {
                            EmptyStateCard(
                                icon: "car.side",
                                title: "暂无匹配记录",
                                subtitle: vm.hasActiveFilter ? "当前筛选条件下没有行程、停车或充电记录" : "行驶一程后，TeslaMate 将自动同步记录",
                                actionTitle: vm.hasActiveFilter ? "重置筛选" : nil
                            ) {
                                vm.resetFilters()
                                Task { await vm.loadAll(api: appState.apiClient) }
                            }
                        } else {
                            LazyVStack(alignment: .leading, spacing: 12) {
                                ForEach(vm.groupedSections) { section in
                                    Section {
                                        ForEach(section.items) { item in
                                            timelineRow(item)
                                                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                                                .onAppear {
                                                    if item.id == vm.prefetchTriggerId && vm.hasMore {
                                                        Task { await vm.loadMore(api: appState.apiClient) }
                                                    }
                                                }
                                        }
                                    } header: {
                                        Text(section.title)
                                            .font(.system(size: 18, weight: .bold))
                                            .foregroundStyle(AppTheme.textPrimary)
                                            .padding(.horizontal, 4)
                                            .padding(.top, 10)
                                            .padding(.bottom, 2)
                                    }
                                }
                                if vm.isLoadingMore {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                        Text("加载更多记录...")
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(AppTheme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                } else if !vm.hasMore && !vm.items.isEmpty {
                                    Text("已加载全部记录")
                                        .font(.system(size: 12))
                                        .foregroundStyle(AppTheme.textTertiary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                }
                            }
                            .animation(.snappy(duration: 0.25), value: vm.isBatchMode)
                            .animation(.snappy(duration: 0.25), value: vm.hasActiveFilter)
                        }
                    }
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.bottom, vm.isBatchMode ? 110 : AppTheme.scrollBottomInset)
                }
                .contentMargins(.top, 54, for: .scrollContent)
                .contentMargins(.top, 54, for: .scrollIndicators)
                .refreshable {
                    await vm.loadAll(api: appState.apiClient)
                }

                // Sticky floating glass header
                VStack(spacing: 0) {
                    FloatingStickyHeader(fadeColor: AppTheme.pageBackground) {
                        headerBar
                    }
                    Spacer()
                }

                // Batch classification bottom action bar
                if vm.isBatchMode {
                    VStack(spacing: 0) {
                        Spacer()
                        batchActionBar
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(vm.isBatchMode ? .hidden : .visible, for: .tabBar)
            .enableSwipeBack()
            .navigationDestination(for: RecordsRoute.self) { route in
                switch route {
                case .drive(let id):
                    DriveDetailView(driveId: id)
                case .parking(let key):
                    ParkingDetailView(parkingKey: key)
                case .charge(let id):
                    ChargeDetailView(chargeId: id)
                }
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            RecordsFilterSheet(vm: vm) {
                Task { await vm.loadAll(api: appState.apiClient) }
            }
        }
        .sheet(isPresented: $showBatchSheet) {
            BatchCategorySheet(
                title: "批量分类",
                subtitle: "为选中的 \(vm.selectedDriveIds.count) 条行程设置标签"
            ) { cat in
                await vm.applyBatchCategory(cat, api: appState.apiClient)
            }
        }
        .sheet(item: $editingParking) { item in
            FeeEditSheet(
                title: "设置停车费用",
                subtitle: item.address,
                initialAmount: item.feeAmount ?? 0,
                presets: [0, 5, 10, 20],
                helperText: "手动修改后，围栏自动计费将不再覆盖此记录。"
            ) { amount in
                if let key = item.parkingKey {
                    let ok = await vm.updateParkingFee(parkingKey: key, fee: amount, api: appState.apiClient)
                    if ok { appState.notifyStatsChanged() }
                }
            }
        }
        .sheet(item: $editingCharge) { item in
            FeeEditSheet(
                title: "录入充电费用",
                subtitle: item.address,
                initialAmount: item.cost ?? 0,
                presets: [],
                helperText: "录入后将实时参与全局加权平均电价与行车费用计算。"
            ) { amount in
                if let cid = item.chargeId {
                    let ok = await vm.updateChargeCost(chargeId: cid, cost: amount, api: appState.apiClient)
                    if ok { appState.notifyStatsChanged() }
                }
            }
        }
        .sheet(item: $editingChargeParking) { item in
            FeeEditSheet(
                title: "设置充电停车费",
                subtitle: item.address,
                initialAmount: item.parkingFee ?? 0,
                presets: [0, 5, 10, 20],
                helperText: "仅计入统计页「停车费」与「估算用车成本」，不影响平均电价。"
            ) { amount in
                if let cid = item.chargeId {
                    let ok = await vm.updateChargeParkingFee(chargeId: cid, fee: amount, api: appState.apiClient)
                    if ok { appState.notifyStatsChanged() }
                }
            }
        }
        .sheet(isPresented: $showStationPromo) {
            if let station = vm.suggestedStation {
                FrequentStationPromoSheet(
                    station: station,
                    onConfigure: {
                        showStationPromo = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                            promoStationForEdit = station
                        }
                    },
                    onDismiss: {
                        showStationPromo = false
                        Task { await vm.dismissSuggestedStation(api: appState.apiClient) }
                    }
                )
            }
        }
        .sheet(item: $promoStationForEdit) { station in
            ChargingStationRuleEditSheet(
                prefillName: station.name,
                prefillLatitude: station.latitude,
                prefillLongitude: station.longitude,
                sampleEnergyKwh: station.sampleEnergyKwh
            ) {
                Task { await vm.loadAll(api: appState.apiClient, allowBackfill: false) }
            }
        }
        .task(id: appState.sessionVersion) {
            await vm.loadAll(api: appState.apiClient)
        }
        .onChange(of: appState.recordsRevision) { _, _ in
            Task { await vm.loadAll(api: appState.apiClient, allowBackfill: false) }
        }
        .onChange(of: path.count) { _, count in
            // Hide TabBar on immersive DriveDetail only; Parking/Charge keep TabBar visible.
            if count == 0 {
                appState.setLegacyTabBarHidden(false)
            }
        }
        .onChange(of: vm.isBatchMode) { _, active in
            appState.setLegacyTabBarHidden(active)
        }
    }

    // Top bar: left EMPTY, center 记录, right glass pill (筛选 + 分类)
    private var headerBar: some View {
        HStack {
            // Left intentionally empty per PRD v1.1
            Color.clear.frame(width: 84, height: 40)

            Spacer()

            Text("记录")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)

            Spacer()

            LiquidGlassPill {
                Button {
                    showFilterSheet = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(vm.hasActiveFilter ? AppTheme.blue : AppTheme.textPrimary)
                            .frame(width: 34, height: 32)
                        if vm.hasActiveFilter {
                            Circle()
                                .fill(AppTheme.blue)
                                .frame(width: 6, height: 6)
                                .offset(x: -4, y: 4)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(vm.isBatchMode)
                .opacity(vm.isBatchMode ? 0.35 : 1)

                Divider().frame(height: 16)

                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        vm.isBatchMode.toggle()
                        if !vm.isBatchMode { vm.selectedDriveIds.removeAll() }
                    }
                } label: {
                    Text(vm.isBatchMode ? "完成" : "分类")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(vm.isBatchMode ? AppTheme.blue : AppTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .frame(height: 32)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var activeFilterBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(AppTheme.blue)
                .font(.system(size: 14))
            Text(filterSummaryText)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            Button("清除") {
                vm.resetFilters()
                Task { await vm.loadAll(api: appState.apiClient) }
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(AppTheme.blue)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(AppTheme.blue.opacity(0.08))
        .clipShape(Capsule())
    }

    private var filterSummaryText: String {
        var parts: [String] = []
        if vm.selectedType != .all { parts.append(vm.selectedType.title) }
        if vm.useCustomDate {
            parts.append("\(Formatters.formatYMD(vm.customStartDate)) ~ \(Formatters.formatYMD(vm.customEndDate))")
        } else {
            parts.append(vm.selectedPeriod.title)
        }
        if let cat = vm.selectedCategory {
            let label: String
            switch cat {
            case "commute", "business": label = "通勤"
            case "travel": label = "旅游"
            default: label = "个人"
            }
            parts.append(label)
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func timelineRow(_ item: TimelineItem) -> some View {
        switch item.type {
        case "drive":
            let did = item.driveId ?? 0
            let isSelected = vm.selectedDriveIds.contains(did)
            DriveTimelineCard(
                item: item,
                isBatchMode: vm.isBatchMode,
                isSelected: isSelected
            ) {
                if vm.isBatchMode {
                    vm.toggleSelection(driveId: did)
                } else {
                    path.append(RecordsRoute.drive(did))
                }
            }
        case "parking":
            ParkingTimelineCard(
                item: item,
                isDimmed: vm.isBatchMode,
                onTapCard: {
                    guard !vm.isBatchMode, let key = item.parkingKey else { return }
                    path.append(RecordsRoute.parking(key))
                },
                onTapFee: {
                    guard !vm.isBatchMode else { return }
                    editingParking = item
                }
            )
        case "charge":
            ChargeTimelineCard(
                item: item,
                isDimmed: vm.isBatchMode,
                onTapCard: {
                    guard !vm.isBatchMode, let cid = item.chargeId else { return }
                    path.append(RecordsRoute.charge(cid))
                },
                onTapCost: {
                    guard !vm.isBatchMode else { return }
                    editingCharge = item
                },
                onTapParkingFee: {
                    guard !vm.isBatchMode else { return }
                    editingChargeParking = item
                }
            )
        default:
            EmptyView()
        }
    }

    private var batchActionBar: some View {
        HStack {
            Text("已选择 \(vm.selectedDriveIds.count) 条")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            Button {
                showBatchSheet = true
            } label: {
                Text("分类")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(vm.selectedDriveIds.isEmpty ? AppTheme.textTertiary : AppTheme.blue)
                    .clipShape(Capsule())
            }
            .disabled(vm.selectedDriveIds.isEmpty)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .liquidGlassRoundedRect(cornerRadius: 22, interactive: false)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
}

// MARK: - Recent Drive Card
private struct RecentDriveCard: View {
    let drive: RecentDriveSummary
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .trailing) {
                // Lightweight cached map snapshot backdrop on the right side (eliminates live MKMapView lag)
                if !drive.routePoints.isEmpty {
                    RouteSnapshotView(coords: drive.routePoints)
                    .frame(width: 200)
                    .opacity(0.62)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black.opacity(0.8), location: 0.42),
                                .init(color: .black, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .allowsHitTesting(false)
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("最近行程")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Image(systemName: "steeringwheel")
                            .font(.system(size: 15.5, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary.opacity(0.65))
                    }

                    VStack(spacing: 2) {
                        Text(Formatters.formatRelativeTime(from: drive.endDate))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(Formatters.formatDuration(minutes: drive.durationMin))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)

                    HStack(spacing: 0) {
                        VStack(spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(String(format: "%.1f", drive.distanceKm))
                                    .numericFont(size: 22)
                                Text("km")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .foregroundStyle(AppTheme.textPrimary)
                            Text("里程")
                                .font(.system(size: 11.5))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)

                        VStack(spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(drive.efficiencyWhKm.map(String.init) ?? "--")
                                    .numericFont(size: 22)
                                Text("Wh/km")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .foregroundStyle(AppTheme.textPrimary)
                            Text("能耗")
                                .font(.system(size: 11.5))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    HStack(alignment: .center, spacing: 9) {
                        VStack(spacing: 2) {
                            Circle()
                                .fill(AppTheme.green)
                                .frame(width: 7, height: 7)
                                .overlay(Circle().stroke(AppTheme.green.opacity(0.22), lineWidth: 3))
                            Rectangle()
                                .fill(Color(hex: 0xD1D5DB))
                                .frame(width: 1.5, height: 10)
                            Circle()
                                .fill(AppTheme.red)
                                .frame(width: 7, height: 7)
                                .overlay(Circle().stroke(AppTheme.red.opacity(0.22), lineWidth: 3))
                        }
                        .padding(.vertical, 2)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(drive.startAddress)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            Text(drive.endAddress)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
                .padding(16)
            }
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.035), radius: 10, x: 0, y: 3)
        }
        .buttonStyle(TactileCardButtonStyle())
    }
}

// MARK: - Recent Charge Card (1:1 MyTess Screenshot 4)
private struct RecentChargeCard: View {
    let charge: RecentChargeSummary
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ZStack {
                // Soft green power waveform backdrop
                if charge.powerPoints.count >= 2 {
                    PowerWaveformBackdrop(values: charge.powerPoints)
                        .frame(height: 112)
                        .offset(y: -4)
                        .allowsHitTesting(false)
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("最近充电")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Image(systemName: "bolt.car")
                            .font(.system(size: 15.5, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary.opacity(0.65))
                    }

                    ZStack(alignment: .leading) {
                        if let kw = charge.maxPowerKw, kw > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 7.5))
                                Text("\(kw) kW")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(AppTheme.darkGreen.opacity(0.85))
                        }

                        VStack(spacing: 2) {
                            Text(charge.isOngoing ? "正在充电" : Formatters.formatRelativeTime(from: charge.endDate ?? charge.startDate))
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(charge.isOngoing ? AppTheme.darkGreen : AppTheme.textPrimary)
                            Text(Formatters.formatDuration(minutes: charge.durationMin))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    HStack(spacing: 0) {
                        VStack(spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                let s = charge.startSoc.map { "\($0)%" } ?? "--"
                                let e = charge.endSoc.map { "\($0)%" } ?? "--"
                                Text("\(s) → \(e)")
                                    .numericFont(size: 19)
                                    .foregroundStyle(AppTheme.textPrimary)
                            }
                            Text("电池电量")
                                .font(.system(size: 11.5))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)

                        VStack(spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                let sr = charge.startRangeKm.map(String.init) ?? "--"
                                let er = charge.endRangeKm.map(String.init) ?? "--"
                                Text("\(sr) → \(er)")
                                    .numericFont(size: 19)
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("km")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            Text("续航增加")
                                .font(.system(size: 11.5))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    Divider().opacity(0.6)

                    HStack(alignment: .center) {
                        Text(charge.address)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
                .padding(16)
            }
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.035), radius: 10, x: 0, y: 3)
        }
        .buttonStyle(TactileCardButtonStyle())
    }
}

private struct PowerWaveformBackdrop: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            let maxVal = max(1.0, values.max() ?? 1.0)
            let count = values.count
            guard count >= 2 else { return }

            var linePath = Path()
            var fillPath = Path()
            let topPad: CGFloat = 10
            let usableH = max(1, size.height - topPad - 6)

            for i in 0..<count {
                let x = size.width * CGFloat(i) / CGFloat(count - 1)
                let norm = max(0, min(1, values[i] / maxVal))
                let y = size.height - 6 - CGFloat(norm) * usableH
                let pt = CGPoint(x: x, y: y)
                if i == 0 {
                    linePath.move(to: pt)
                    fillPath.move(to: CGPoint(x: 0, y: size.height))
                    fillPath.addLine(to: pt)
                } else {
                    linePath.addLine(to: pt)
                    fillPath.addLine(to: pt)
                }
            }
            fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
            fillPath.closeSubpath()

            context.fill(
                fillPath,
                with: .linearGradient(
                    Gradient(colors: [
                        AppTheme.green.opacity(0.16),
                        AppTheme.green.opacity(0.04)
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            context.stroke(
                linePath,
                with: .color(AppTheme.green.opacity(0.32)),
                style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
            )
        }
    }
}

// MARK: - Frequent Charging Station Prompt Banner & Promo Modal (Screenshots 5 & 6)
private struct GlowingChargePinIcon: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle()
                .fill(AppTheme.teal.opacity(0.16))
                .frame(width: size, height: size)
            Image(systemName: "bolt.fill")
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color(hex: 0xFACC15), AppTheme.teal],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
    }
}

private struct FrequentStationBanner: View {
    let station: SuggestedChargingStation
    let onTap: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) {
                HStack(spacing: 10) {
                    GlowingChargePinIcon(size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(station.name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Text("已在这里充电 \(station.visitCount) 次，设个电价自动计费")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(AppTheme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(AppTheme.metricBoxBackground)
                    .clipShape(Circle())
            }
            .buttonStyle(TactilePillButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.035), radius: 8, x: 0, y: 2)
    }
}

private struct FrequentStationPromoSheet: View {
    let station: SuggestedChargingStation
    let onConfigure: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            GlowingChargePinIcon(size: 64)
                .shadow(color: AppTheme.teal.opacity(0.28), radius: 14, x: 0, y: 6)
                .padding(.top, 12)

            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textSecondary)
                    Text(station.name)
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                Text("常去的充电站，自动计费")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("按时段设好峰谷电价，以后在这里充电自动算好费用。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }

            // Visual 3-tier preview box matching Screenshot 6
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    VStack(spacing: 4) {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.textSecondary)
                        Capsule()
                            .fill(AppTheme.teal)
                            .frame(height: 16)
                        Text("¥0.32")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    VStack(spacing: 4) {
                        Color.clear.frame(height: 13)
                        Capsule()
                            .fill(AppTheme.teal.opacity(0.45))
                            .frame(height: 16)
                        Text("¥0.66")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    VStack(spacing: 4) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.textSecondary)
                        Capsule()
                            .fill(AppTheme.teal.opacity(0.68))
                            .frame(height: 16)
                        Text("¥1.05")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                HStack {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(AppTheme.teal)
                        let sampleKwh = station.sampleEnergyKwh ?? 36.0
                        Text(String(format: "%.1f kWh", sampleKwh))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer()
                    let estCost = (station.sampleEnergyKwh ?? 36.0) * 0.32
                    Text(String(format: "≈ ¥%.2f", estCost))
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)
                        .monospacedDigit()
                }
            }
            .padding(14)
            .background(AppTheme.metricBoxBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 20)

            VStack(spacing: 12) {
                Button(action: onConfigure) {
                    Text("设置电价")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AppTheme.teal)
                        .clipShape(Capsule())
                }
                .buttonStyle(TactilePillButtonStyle())

                Button(action: onDismiss) {
                    Text("以后再说")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
        }
        .background(Color.white.ignoresSafeArea())
        .presentationDetents([.height(440)])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Drive Timeline Card
struct DriveTimelineCard: View {
    let item: TimelineItem
    var isBatchMode: Bool = false
    var isSelected: Bool = false
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                if isBatchMode {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? AppTheme.blue : AppTheme.textTertiary)
                }

                VStack(alignment: .leading, spacing: 11) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "steeringwheel")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(AppTheme.teal)
                            .frame(width: 20, height: 20)
                            .padding(.top, 7)

                        HStack(alignment: .center, spacing: 7) {
                            VStack(spacing: 2) {
                                Circle()
                                    .fill(AppTheme.green)
                                    .frame(width: 6.5, height: 6.5)
                                Rectangle()
                                    .fill(Color(hex: 0xD1D5DB))
                                    .frame(width: 1.5, height: 11)
                                Circle()
                                    .fill(AppTheme.red)
                                    .frame(width: 6.5, height: 6.5)
                            }
                            .padding(.vertical, 2)

                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.startAddress ?? "未知起点")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(1)
                                Text(item.endAddress ?? "未知终点")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        VStack(alignment: .trailing, spacing: 5) {
                            HStack(spacing: 3) {
                                Text(Formatters.formatTimeRange(startISO: item.startDate, endISO: item.endDate))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .monospacedDigit()
                                if !isBatchMode {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(AppTheme.textTertiary)
                                }
                            }
                            if let cat = item.category {
                                CategoryTagCapsule(category: cat)
                            }
                        }
                    }

                    // 4-col gray metric box with exact colored SF icons above every value
                    MetricGrid4Col(items: [
                        MetricBoxItem(icon: "clock.fill", iconColor: AppTheme.orange, value: Formatters.formatDuration(minutes: item.durationMin), label: "时长"),
                        MetricBoxItem(icon: "road.lanes", iconColor: AppTheme.blue, value: String(format: "%.1fkm", item.distanceKm ?? 0), label: "里程"),
                        MetricBoxItem(icon: "leaf.fill", iconColor: AppTheme.green, value: item.efficiencyWhKm.map { "\($0)Wh/km" } ?? "--", label: "能耗"),
                        MetricBoxItem(icon: "battery.50percent", iconColor: AppTheme.orange, value: Formatters.formatSignedPercent(item.socDelta), label: "SoC")
                    ])
                }
            }
            .appCard(padding: 14)
        }
        .buttonStyle(TactileCardButtonStyle())
    }
}

// MARK: - Parking Timeline Card
struct ParkingTimelineCard: View {
    let item: TimelineItem
    var isDimmed: Bool = false
    let onTapCard: () -> Void
    let onTapFee: () -> Void

    private var ongoing: Bool { item.isOngoing == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Button(action: onTapCard) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 9) {
                        ZStack {
                            Circle()
                                .fill(AppTheme.blue)
                                .frame(width: 20, height: 20)
                            Text("P")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                        }

                        Text(item.address ?? "未知地点")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if ongoing {
                            HStack(spacing: 5) {
                                BreathingDot(color: AppTheme.green)
                                Text("驻车中")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(AppTheme.darkGreen)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(AppTheme.green.opacity(0.13))
                            .clipShape(Capsule())
                        } else {
                            HStack(spacing: 3) {
                                Text(Formatters.formatTimeRange(startISO: item.startDate, endISO: item.endDate))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .monospacedDigit()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(AppTheme.textTertiary)
                            }
                        }
                    }

                    // 4-col gray metric box (orange clock / blue road / orange bolt / orange battery)
                    MetricGrid4Col(items: [
                        MetricBoxItem(icon: "clock.fill", iconColor: AppTheme.orange, value: Formatters.formatDuration(minutes: item.durationMin), label: "时长"),
                        MetricBoxItem(icon: "road.lanes", iconColor: AppTheme.blue, value: ongoing ? "--" : String(format: "%.1fkm", item.rangeLossKm ?? 0), label: "续航消耗"),
                        MetricBoxItem(icon: "bolt.fill", iconColor: AppTheme.orange, value: ongoing ? "--" : String(format: "%.2fkWh", item.energyLossKwh ?? 0), label: "消耗电量"),
                        MetricBoxItem(icon: "battery.50percent", iconColor: AppTheme.orange, value: ongoing ? "--" : Formatters.formatSignedPercent(item.socDelta), label: "SoC")
                    ])
                }
            }
            .buttonStyle(TactileCardButtonStyle())

            HStack {
                let badge = ParkingFeeBadgeStyle.resolve(from: item)
                FeeBadgeButton(
                    text: badge.text,
                    icon: "p.circle.fill",
                    tint: badge.tint,
                    backgroundColor: badge.background,
                    showEditIcon: badge.showEditIcon
                ) {
                    onTapFee()
                }
                Spacer()
            }
        }
        .appCard(padding: 14)
        .opacity(isDimmed ? 0.5 : 1)
    }
}

struct ParkingFeeBadgeStyle {
    let text: String
    let tint: Color
    let background: Color
    let showEditIcon: Bool

    static func resolve(
        feeStatus: String?,
        feeAmount: Double,
        isManualFee: Bool,
        geofenceId: Int?,
        durationMin: Double
    ) -> ParkingFeeBadgeStyle {
        switch feeStatus {
        case "monthly":
            return ParkingFeeBadgeStyle(
                text: "包月",
                tint: AppTheme.blue,
                background: AppTheme.blue.opacity(0.11),
                showEditIcon: false
            )
        case "geofence_ongoing":
            return ParkingFeeBadgeStyle(
                text: "围栏计费中",
                tint: AppTheme.blue,
                background: AppTheme.blue.opacity(0.11),
                showEditIcon: false
            )
        case "pending":
            return ParkingFeeBadgeStyle(
                text: "待记录停车费",
                tint: AppTheme.orange,
                background: AppTheme.orange.opacity(0.12),
                showEditIcon: true
            )
        case "manual", "geofence_settled", "free_short":
            return ParkingFeeBadgeStyle(
                text: Formatters.formatCurrency(feeAmount, freeWhenZero: true),
                tint: feeAmount > 0 ? AppTheme.blue : AppTheme.textSecondary,
                background: AppTheme.metricBoxBackground,
                showEditIcon: false
            )
        default:
            // Fallback for older backends without `fee_status`
            if isManualFee || feeAmount > 0.001 {
                return ParkingFeeBadgeStyle(
                    text: Formatters.formatCurrency(feeAmount, freeWhenZero: true),
                    tint: feeAmount > 0 ? AppTheme.blue : AppTheme.textSecondary,
                    background: AppTheme.metricBoxBackground,
                    showEditIcon: false
                )
            }
            if geofenceId == nil && durationMin >= 15.0 {
                return ParkingFeeBadgeStyle(
                    text: "待记录停车费",
                    tint: AppTheme.orange,
                    background: AppTheme.orange.opacity(0.12),
                    showEditIcon: true
                )
            }
            return ParkingFeeBadgeStyle(
                text: "¥ 免费",
                tint: AppTheme.textSecondary,
                background: AppTheme.metricBoxBackground,
                showEditIcon: false
            )
        }
    }

    static func resolve(from item: TimelineItem) -> ParkingFeeBadgeStyle {
        resolve(
            feeStatus: item.feeStatus,
            feeAmount: item.feeAmount ?? 0,
            isManualFee: item.isManualFee ?? false,
            geofenceId: item.geofenceId,
            durationMin: item.durationMin
        )
    }
}

// MARK: - Charge Timeline Card (Dual capsules: charging fee + parking fee)
struct ChargeTimelineCard: View {
    let item: TimelineItem
    var isDimmed: Bool = false
    let onTapCard: () -> Void
    let onTapCost: () -> Void
    var onTapParkingFee: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Button(action: onTapCard) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 9) {
                        ZStack {
                            Circle()
                                .fill(AppTheme.green)
                                .frame(width: 20, height: 20)
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                        }

                        Text(item.address ?? "未知充电站")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        HStack(spacing: 3) {
                            Text(Formatters.formatTimeRange(startISO: item.startDate, endISO: item.endDate, isOngoing: item.isOngoing == true))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(AppTheme.textTertiary)
                        }
                    }

                    // Exact PRD v1.1 format: NO leading '+' on 充入电量 & 增加续航; SoC shows delta like +54%
                    MetricGrid4Col(items: [
                        MetricBoxItem(icon: "clock.fill", iconColor: AppTheme.orange, value: Formatters.formatDuration(minutes: item.durationMin), label: "时长"),
                        MetricBoxItem(icon: "bolt.fill", iconColor: AppTheme.green, value: String(format: "%.1fkWh", item.energyAddedKwh ?? 0), label: "充入电量"),
                        MetricBoxItem(icon: "road.lanes", iconColor: AppTheme.blue, value: item.rangeAddedKm.map { "\($0)km" } ?? "--", label: "增加续航"),
                        MetricBoxItem(icon: "battery.100percent.bolt", iconColor: AppTheme.green, value: Formatters.formatSignedPercent(item.socDelta), label: "SoC")
                    ])
                }
            }
            .buttonStyle(TactileCardButtonStyle())

            HStack(spacing: 8) {
                if let cost = item.cost {
                    FeeBadgeButton(
                        text: Formatters.formatCurrency(cost),
                        icon: "bolt.fill",
                        tint: AppTheme.darkGreen,
                        backgroundColor: AppTheme.green.opacity(0.11),
                        showEditIcon: false
                    ) {
                        onTapCost()
                    }
                } else {
                    FeeBadgeButton(
                        text: "待记录充电费",
                        icon: "bolt.fill",
                        tint: AppTheme.orange,
                        backgroundColor: AppTheme.orange.opacity(0.12),
                        showEditIcon: true
                    ) {
                        onTapCost()
                    }
                }

                let pf = item.parkingFee ?? 0
                FeeBadgeButton(
                    text: Formatters.formatCurrency(pf, freeWhenZero: true),
                    icon: "p.circle.fill",
                    tint: pf > 0 ? AppTheme.blue : AppTheme.textSecondary,
                    backgroundColor: AppTheme.metricBoxBackground,
                    showEditIcon: pf <= 0
                ) {
                    onTapParkingFee?()
                }
                Spacer()
            }
        }
        .appCard(padding: 14)
        .opacity(isDimmed ? 0.5 : 1)
    }
}
