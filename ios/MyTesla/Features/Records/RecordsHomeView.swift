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
    @State private var openSwipeDriveId: Int? = nil
    @State private var heroTab: Int = 0

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .top) {
                AppTheme.pageBackground.ignoresSafeArea()

                PullToRefreshScrollView(
                    topMargin: 54,
                    loadingText: "正在刷新记录...",
                    initialRefreshID: appState.sessionVersion,
                    initialLoadingText: "正在同步最新记录...",
                    isEnabled: !vm.isBatchMode,
                    onPullStart: { openSwipeDriveId = nil },
                    onRefresh: { await vm.refresh(api: appState.apiClient) }
                ) {
                    VStack(spacing: 14) {
                        // Compact AC slow-charge calibration reminder (Style B)
                        if shouldShowSlowChargeReminder, let reminder = vm.slowChargeReminder {
                            SlowChargeReminderBanner(reminder: reminder) {
                                appState.snoozeSlowChargeReminder(
                                    carId: appState.selectedCarId ?? appState.cars.first?.id,
                                    days: 3
                                )
                            }
                        }

                        // Active filter pill summary if filtered
                        if vm.hasActiveFilter && !vm.isBatchMode {
                            activeFilterBanner
                        }

                        // Single-slot switchable Hero card (Option B): 最近行程 / 最近充电
                        if !vm.hasActiveFilter && !vm.isBatchMode,
                           (vm.recentDrive != nil || vm.recentCharge != nil) {
                            RecentHeroCard(
                                drive: vm.recentDrive,
                                charge: vm.recentCharge,
                                selectedTab: $heroTab,
                                onTapDrive: { driveId in
                                    openSwipeDriveId = nil
                                    path.append(RecordsRoute.drive(driveId))
                                },
                                onTapCharge: { chargeId in
                                    openSwipeDriveId = nil
                                    path.append(RecordsRoute.charge(chargeId))
                                }
                            )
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
                                ForEach(Array(vm.groupedSections.enumerated()), id: \.element.id) { sectionIdx, section in
                                    Section {
                                        ForEach(section.items) { item in
                                            timelineRow(item)
                                                .onAppear {
                                                    if item.id == vm.prefetchTriggerId && vm.hasMore {
                                                        Task { await vm.loadMore(api: appState.apiClient) }
                                                    }
                                                }
                                        }
                                    } header: {
                                        Text(section.title)
                                            .appFont(size: 18, weight: .bold)
                                            .foregroundStyle(AppTheme.textPrimary)
                                            .padding(.horizontal, 4)
                                            .padding(.top, sectionIdx == 0 ? 4 : 18)
                                            .padding(.bottom, 2)
                                    }
                                }
                                if vm.isLoadingMore {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                        Text("加载更多记录...")
                                            .appFont(size: 12.5, weight: .medium)
                                            .foregroundStyle(AppTheme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                } else if !vm.hasMore && !vm.items.isEmpty {
                                    Text("已加载全部记录")
                                        .appFont(size: 12)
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
        .onChange(of: appState.recordsRevision) { _, _ in
            Task { await vm.loadAll(api: appState.apiClient, allowBackfill: false) }
        }
        .onChange(of: vm.slowChargeReminder) { _, latest in
            if latest?.shouldRemind == false {
                appState.clearSlowChargeReminderSnooze(carId: appState.selectedCarId ?? appState.cars.first?.id)
            }
        }
        .onChange(of: path.count) { _, count in
            // Hide TabBar on immersive DriveDetail only; Parking/Charge keep TabBar visible.
            if count == 0 {
                appState.setLegacyTabBarHidden(false)
            } else {
                openSwipeDriveId = nil
            }
        }
        .onChange(of: vm.isBatchMode) { _, active in
            if active { openSwipeDriveId = nil }
            appState.setLegacyTabBarHidden(active)
        }
    }

    private var shouldShowSlowChargeReminder: Bool {
        guard appState.slowChargeReminderEnabled,
              !vm.hasActiveFilter,
              !vm.isBatchMode,
              vm.slowChargeReminder?.shouldRemind == true else {
            return false
        }
        let cid = appState.selectedCarId ?? appState.cars.first?.id
        return !appState.isSlowChargeReminderSnoozed(carId: cid)
    }

    // Top bar: left EMPTY, center 记录, right glass pill (筛选 + 分类)
    private var headerBar: some View {
        HStack {
            // Left intentionally empty per PRD v1.1
            Color.clear.frame(width: 84, height: 40)

            Spacer()

            Text("记录")
                .appFont(size: 17, weight: .semibold)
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
                        .appFont(size: 13.5, weight: .semibold)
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
                .appFont(size: 12.5, weight: .medium)
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            Button("清除") {
                vm.resetFilters()
                Task { await vm.loadAll(api: appState.apiClient) }
            }
            .appFont(size: 12.5, weight: .semibold)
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
            case "uncategorized": label = "待分类"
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
            SwipeableDriveRow(
                driveId: did,
                currentCategory: item.category,
                isDisabled: vm.isBatchMode,
                openSwipeDriveId: $openSwipeDriveId,
                onSelectCategory: { category in
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task {
                        let ok = await vm.quickTagDrive(driveId: did, category: category, api: appState.apiClient)
                        if ok { appState.notifyStatsChanged() }
                    }
                },
                onTap: {
                    if vm.isBatchMode {
                        vm.toggleSelection(driveId: did)
                    } else if openSwipeDriveId == did {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            openSwipeDriveId = nil
                        }
                    } else {
                        openSwipeDriveId = nil
                        path.append(RecordsRoute.drive(did))
                    }
                }
            ) {
                DriveTimelineCard(
                    item: item,
                    isBatchMode: vm.isBatchMode,
                    isSelected: isSelected,
                    handlesTapInternally: false
                ) {}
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
                .appFont(size: 14.5, weight: .semibold)
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            Button {
                showBatchSheet = true
            } label: {
                Text("分类")
                    .appFont(size: 14, weight: .semibold)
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

// MARK: - Style B Compact AC Slow-Charge Calibration Reminder Banner
private struct SlowChargeReminderBanner: View {
    let reminder: SlowChargeReminder
    let onDismiss: () -> Void

    @State private var isDismissing = false
    @State private var isContentHidden = false
    @State private var isCollapsed = false

    private var titleText: String {
        if let days = reminder.daysSinceLastAc {
            return "已 \(days) 天未慢充校准"
        }
        return "近 \(reminder.thresholdDays) 天未慢充校准"
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(AppTheme.amber.opacity(0.16))
                Image(systemName: "bolt.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(hex: 0xD97706))
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(titleText)
                    .appFont(size: 12.5, weight: .bold)
                    .foregroundStyle(Color(hex: 0x78350F))
                    .lineLimit(1)
                Text("建议近期交流慢充至 95% 以上")
                    .appFont(size: 11, weight: .medium)
                    .foregroundStyle(Color(hex: 0x92400E).opacity(0.84))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                triggerDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(Color.black.opacity(0.055))
                    .clipShape(Circle())
            }
            .buttonStyle(TactilePillButtonStyle())
            .accessibilityLabel("关闭慢充提醒")
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.vertical, 9)
        .background(Color(hex: 0xFFFBEB).opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.amber.opacity(0.24), lineWidth: 0.9)
        )
        .shadow(color: AppTheme.amber.opacity(0.07), radius: 8, x: 0, y: 3)
        .opacity(isContentHidden ? 0 : 1)
        .scaleEffect(isContentHidden ? 0.94 : 1.0)
        .blur(radius: isContentHidden ? 2.5 : 0)
        .frame(maxHeight: isCollapsed ? 0 : 88)
        .clipped()
        .padding(.bottom, isCollapsed ? -14 : 0)
    }

    private func triggerDismiss() {
        guard !isDismissing else { return }
        isDismissing = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        // Stage 1: softly dissolve banner content first (opacity + scale + blur)
        withAnimation(.easeOut(duration: 0.22)) {
            isContentHidden = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            // Stage 2: smoothly collapse vertical height & parent spacing
            withAnimation(.easeInOut(duration: 0.34)) {
                isCollapsed = true
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
            onDismiss()
        }
    }
}

// MARK: - Unified Single-Slot Switchable Hero Card (Option B)
private struct RecentHeroCard: View {
    let drive: RecentDriveSummary?
    let charge: RecentChargeSummary?
    @Binding var selectedTab: Int
    let onTapDrive: (Int) -> Void
    let onTapCharge: (Int) -> Void

    @Namespace private var heroSegmentNS
    @State private var pillTab: Int = 0
    private let slideHeight: CGFloat = 116

    private var hasBoth: Bool { drive != nil && charge != nil }
    private var activeTab: Int {
        if hasBoth { return selectedTab == 1 ? 1 : 0 }
        return drive != nil ? 0 : 1
    }
    private var displayTab: Int {
        hasBoth ? (pillTab == 1 ? 1 : 0) : activeTab
    }

    private var bgGradient: LinearGradient {
        if displayTab == 1 {
            return LinearGradient(
                colors: [Color(hex: 0xF2FCF7), Color.white],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [Color(hex: 0xF5FAFF), Color.white],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var borderTint: Color {
        displayTab == 1 ? AppTheme.green.opacity(0.14) : AppTheme.blue.opacity(0.10)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Top bar inside card: segmented pill + right meta string
            HStack(spacing: 8) {
                if hasBoth {
                    HStack(spacing: 2) {
                        segmentChip(title: "最近行程", tag: 0)
                        segmentChip(title: "最近充电", tag: 1)
                    }
                    .padding(2.5)
                    .background(Color.black.opacity(0.055))
                    .clipShape(Capsule())
                } else {
                    Text(drive != nil ? "最近行程" : "最近充电")
                        .appFont(size: 12, weight: .bold)
                        .foregroundStyle(drive != nil ? AppTheme.blue : AppTheme.darkGreen)
                }

                Spacer(minLength: 4)

                metaText
                    .id(displayTab)
                    .transition(.opacity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .animation(.easeInOut(duration: 0.25), value: displayTab)

            if hasBoth, let drive, let charge {
                TabView(selection: $selectedTab) {
                    driveSlide(drive, showDots: true)
                        .tag(0)
                    chargeSlide(charge, showDots: true)
                        .tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: slideHeight)
            } else if let drive {
                driveSlide(drive, showDots: false)
                    .frame(height: slideHeight)
            } else if let charge {
                chargeSlide(charge, showDots: false)
                    .frame(height: slideHeight)
            }
        }
        .background(bgGradient)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                .stroke(borderTint, lineWidth: 0.7)
        )
        .shadow(color: Color.black.opacity(0.035), radius: 10, x: 0, y: 3)
        .animation(.easeInOut(duration: 0.25), value: displayTab)
        .onAppear {
            pillTab = activeTab
        }
        .onChange(of: selectedTab) { _, newVal in
            let target = newVal == 1 ? 1 : 0
            guard pillTab != target else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                pillTab = target
            }
        }
    }

    private func segmentChip(title: String, tag: Int) -> some View {
        let isActive = displayTab == tag
        return Button {
            guard displayTab != tag else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                pillTab = tag
                selectedTab = tag
            }
        } label: {
            Text(title)
                .appFont(size: 11.5, weight: .semibold)
                .foregroundStyle(isActive ? AppTheme.textPrimary : AppTheme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    ZStack {
                        if isActive {
                            Capsule()
                                .fill(Color.white)
                                .shadow(color: Color.black.opacity(0.08), radius: 2, x: 0, y: 1)
                                .matchedGeometryEffect(id: "heroSegThumb", in: heroSegmentNS)
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var metaText: some View {
        if displayTab == 0, let drive {
            Text("\(Formatters.formatRelativeTime(from: drive.endDate)) · \(Formatters.formatDuration(minutes: drive.durationMin))")
                .appFont(size: 11.5, weight: .medium, design: .rounded)
                .foregroundStyle(AppTheme.textSecondary)
                .monospacedDigit()
        } else if let charge {
            let status = charge.isOngoing ? "正在充电" : Formatters.formatRelativeTime(from: charge.endDate ?? charge.startDate)
            HStack(spacing: 4) {
                if charge.isOngoing {
                    BreathingDot(color: AppTheme.green)
                }
                Text("\(status) · \(Formatters.formatDuration(minutes: charge.durationMin))")
                    .appFont(size: 11.5, weight: charge.isOngoing ? .semibold : .medium, design: .rounded)
                    .foregroundStyle(charge.isOngoing ? AppTheme.darkGreen : AppTheme.textSecondary)
                    .monospacedDigit()
            }
        }
    }

    private func pageDots(current: Int, frosted: Bool = false) -> some View {
        HStack(spacing: 4) {
            Capsule()
                .fill(current == 0 ? AppTheme.blue : Color.black.opacity(0.16))
                .frame(width: current == 0 ? 12 : 4, height: 4)
            Capsule()
                .fill(current == 1 ? AppTheme.green : Color.black.opacity(0.16))
                .frame(width: current == 1 ? 12 : 4, height: 4)
        }
        .padding(.horizontal, frosted ? 6 : 0)
        .padding(.vertical, frosted ? 4 : 0)
        .background {
            if frosted {
                Capsule().fill(Color.white.opacity(0.84))
            }
        }
    }

    private func driveSlide(_ drive: RecentDriveSummary, showDots: Bool) -> some View {
        Button {
            onTapDrive(drive.driveId)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 2)

                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(String(format: "%.1f", drive.distanceKm))
                                .numericFont(size: 24)
                            Text("km")
                                .appFont(size: 11.5, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .foregroundStyle(AppTheme.textPrimary)
                        Text("里程")
                            .appFont(size: 11)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(drive.displayEfficiencyKwh100km.map { String(format: "%.1f", $0) } ?? "--")
                                .numericFont(size: 24)
                            Text("kWh/100km")
                                .appFont(size: 10.5, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .foregroundStyle(AppTheme.textPrimary)
                        Text("能耗")
                            .appFont(size: 11)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Spacer(minLength: 0)
                }

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    Circle()
                        .fill(AppTheme.green)
                        .frame(width: 6, height: 6)
                    Text("\(drive.startAddress) → \(drive.endAddress)")
                        .appFont(size: 12, weight: .medium)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if showDots {
                        pageDots(current: 0, frosted: true)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(alignment: .trailing) {
                if !drive.routePoints.isEmpty {
                    RouteSnapshotView(
                        coords: drive.routePoints,
                        style: .speedColored,
                        size: CGSize(width: 185, height: 120)
                    )
                    .frame(width: 175, height: slideHeight)
                    .clipped()
                    .opacity(0.78)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black.opacity(0.78), location: 0.44),
                                .init(color: .black, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileCardButtonStyle())
    }

    private func chargeSlide(_ charge: RecentChargeSummary, showDots: Bool) -> some View {
        Button {
            onTapCharge(charge.chargeId)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 2)

                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 2) {
                        let s = charge.startSoc.map { "\($0)%" } ?? "--"
                        let e = charge.endSoc.map { "\($0)%" } ?? "--"
                        Text("\(s) → \(e)")
                            .numericFont(size: 21)
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("电池电量")
                            .appFont(size: 11)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            let sr = charge.startRangeKm.map(String.init) ?? "--"
                            let er = charge.endRangeKm.map(String.init) ?? "--"
                            Text("\(sr) → \(er)")
                                .numericFont(size: 21)
                            Text("km")
                                .appFont(size: 11, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .foregroundStyle(AppTheme.textPrimary)
                        HStack(spacing: 6) {
                            Text("续航增加")
                                .appFont(size: 11)
                                .foregroundStyle(AppTheme.textSecondary)
                            if let kw = charge.maxPowerKw, kw > 0 {
                                Text("峰值 \(kw)kW")
                                    .appFont(size: 10, weight: .semibold, design: .rounded)
                                    .foregroundStyle(AppTheme.darkGreen)
                                    .monospacedDigit()
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    Circle()
                        .fill(AppTheme.green)
                        .frame(width: 6, height: 6)
                    Text(charge.address)
                        .appFont(size: 12, weight: .medium)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if showDots {
                        pageDots(current: 1, frosted: true)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(alignment: .bottom) {
                if charge.powerPoints.count >= 2 {
                    PowerWaveformBackdrop(values: charge.powerPoints)
                        .frame(height: 62)
                        .opacity(0.85)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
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

// MARK: - Direction-Gated UIKit Horizontal Swipe + Tap Overlay (zero ScrollView conflict)
private struct HorizontalSwipeGestureOverlay: UIViewRepresentable {
    let isOpen: Bool
    let isDisabled: Bool
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: (CGFloat, CGFloat) -> Void
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = true
        view.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.require(toFail: pan)
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        context.coordinator.panRecognizer = pan
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: HorizontalSwipeGestureOverlay
        weak var panRecognizer: UIPanGestureRecognizer?

        init(parent: HorizontalSwipeGestureOverlay) {
            self.parent = parent
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            if parent.isDisabled { return false }
            // Preserve iOS left-edge swipe-back gesture
            if pan.location(in: nil).x < 24 { return false }
            let v = pan.velocity(in: pan.view)
            // Reject vertical drags immediately on frame 1 so ScrollView scrolls smoothly
            guard abs(v.x) > abs(v.y) * 1.45 && abs(v.x) > 15 else { return false }
            // When closed, only allow leftward swipe; when open, allow both directions
            return parent.isOpen || v.x < 0
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            let dx = pan.translation(in: pan.view).x
            switch pan.state {
            case .began, .changed:
                parent.onDragChanged(dx)
            case .ended, .cancelled, .failed:
                let vx = pan.velocity(in: pan.view).x
                parent.onDragEnded(dx, vx)
            default:
                break
            }
        }

        @objc func handleTap(_ tap: UITapGestureRecognizer) {
            if tap.state == .ended {
                parent.onTap()
            }
        }
    }
}

// MARK: - Swipe-Left Quick Category Row for Drive Cards
private struct SwipeableDriveRow<Content: View>: View {
    let driveId: Int
    let currentCategory: String?
    let isDisabled: Bool
    @Binding var openSwipeDriveId: Int?
    let onSelectCategory: (String?) -> Void
    let onTap: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var dragX: CGFloat = 0

    private let revealWidth: CGFloat = 198

    private var normalizedCategory: String? {
        guard let c = currentCategory else { return nil }
        return c == "business" ? "commute" : c
    }

    private var isOpen: Bool { openSwipeDriveId == driveId }

    private var effectiveOffset: CGFloat {
        guard !isDisabled else { return 0 }
        let base: CGFloat = isOpen ? -revealWidth : 0
        let raw = base + dragX
        if raw > 0 { return 0 }
        if raw < -revealWidth {
            return -revealWidth - (abs(raw) - revealWidth) * 0.2
        }
        return raw
    }

    private var revealProgress: CGFloat {
        min(1, max(0, -effectiveOffset / revealWidth))
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // Trailing quick category action tray
            HStack(spacing: 6) {
                quickActionButton(key: "commute", label: "通勤", icon: "briefcase.fill", color: Color(hex: 0x4F46E5))
                quickActionButton(key: "personal", label: "个人", icon: "person.fill", color: AppTheme.teal)
                quickActionButton(key: "travel", label: "旅游", icon: "suitcase.rolling.fill", color: AppTheme.orange)
            }
            .padding(.trailing, 4)
            .frame(width: revealWidth)
            .opacity(Double(revealProgress))
            .scaleEffect(0.92 + 0.08 * revealProgress, anchor: .trailing)
            .allowsHitTesting(!isDisabled && isOpen)

            content()
                .overlay {
                    HorizontalSwipeGestureOverlay(
                        isOpen: isOpen,
                        isDisabled: isDisabled,
                        onDragChanged: { dx in
                            dragX = dx
                        },
                        onDragEnded: { dx, vx in
                            let base: CGFloat = isOpen ? -revealWidth : 0
                            let finalX = base + dx
                            let projectedX = finalX + vx * 0.14
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                dragX = 0
                                if isOpen {
                                    if finalX > -revealWidth * 0.72 || projectedX > -revealWidth * 0.55 {
                                        openSwipeDriveId = nil
                                    } else {
                                        openSwipeDriveId = driveId
                                    }
                                } else if finalX < -revealWidth * 0.30 || projectedX < -revealWidth * 0.45 {
                                    openSwipeDriveId = driveId
                                }
                            }
                        },
                        onTap: onTap
                    )
                }
                .offset(x: effectiveOffset)
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: isOpen)
        .onChange(of: isDisabled) { _, disabled in
            if disabled { dragX = 0 }
        }
    }

    private func quickActionButton(key: String, label: String, icon: String, color: Color) -> some View {
        let isActive = normalizedCategory == key
        return Button {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                openSwipeDriveId = nil
                dragX = 0
            }
            if !isActive {
                onSelectCategory(key)
            }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: isActive ? "checkmark.circle.fill" : icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(label)
                    .appFont(size: 11.5, weight: .semibold)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 12)
            .background(isActive ? color : color.opacity(0.86))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(isActive ? 0.85 : 0.0), lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(TactilePillButtonStyle())
    }
}

// MARK: - Drive Timeline Card
struct DriveTimelineCard: View {
    let item: TimelineItem
    var isBatchMode: Bool = false
    var isSelected: Bool = false
    var handlesTapInternally: Bool = true
    let onTap: () -> Void

    var body: some View {
        if handlesTapInternally {
            Button(action: onTap) {
                cardBody
            }
            .buttonStyle(TactileCardButtonStyle())
        } else {
            cardBody
                .contentShape(Rectangle())
        }
    }

    private var cardBody: some View {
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
                                    .appFont(size: 13.5, weight: .semibold)
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(1)
                                Text(item.endAddress ?? "未知终点")
                                    .appFont(size: 13.5, weight: .semibold)
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        VStack(alignment: .trailing, spacing: 5) {
                            HStack(spacing: 3) {
                                Text(Formatters.formatTimeRange(startISO: item.startDate, endISO: item.endDate))
                                    .appFont(size: 11.5, weight: .medium)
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
                        MetricBoxItem(icon: "leaf.fill", iconColor: AppTheme.green, value: item.displayEfficiencyKwh100km.map { String(format: "%.1fkWh", $0) } ?? "--", label: "百公里能耗"),
                        MetricBoxItem(icon: "battery.50percent", iconColor: AppTheme.orange, value: Formatters.formatSignedPercent(item.socDelta), label: "SoC")
                    ])
                }
            }
            .appCard(padding: 14)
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
                                .appFont(size: 11, weight: .bold, design: .rounded)
                                .foregroundStyle(.white)
                        }

                        Text(item.address ?? "未知地点")
                            .appFont(size: 14, weight: .semibold)
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if ongoing {
                            HStack(spacing: 5) {
                                BreathingDot(color: AppTheme.green)
                                Text("驻车中")
                                    .appFont(size: 11, weight: .semibold)
                                    .foregroundStyle(AppTheme.darkGreen)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(AppTheme.green.opacity(0.13))
                            .clipShape(Capsule())
                        } else {
                            HStack(spacing: 3) {
                                Text(Formatters.formatTimeRange(startISO: item.startDate, endISO: item.endDate))
                                    .appFont(size: 11.5, weight: .medium)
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
                        MetricBoxItem(icon: "bolt.fill", iconColor: AppTheme.orange, value: ongoing ? "--" : String(format: "%.1fkWh", item.energyLossKwh ?? 0), label: "消耗电量"),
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
        case "daily_charged":
            return ParkingFeeBadgeStyle(
                text: Formatters.formatCurrency(feeAmount, freeWhenZero: true),
                tint: AppTheme.blue,
                background: AppTheme.blue.opacity(0.11),
                showEditIcon: false
            )
        case "daily_included":
            return ParkingFeeBadgeStyle(
                text: "当日已计",
                tint: AppTheme.teal,
                background: AppTheme.teal.opacity(0.11),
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
                            .appFont(size: 14, weight: .semibold)
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if item.isOngoing == true {
                            HStack(spacing: 5) {
                                BreathingDot(color: AppTheme.green)
                                Text("充电中")
                                    .appFont(size: 11, weight: .semibold)
                                    .foregroundStyle(AppTheme.darkGreen)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(AppTheme.green.opacity(0.13))
                            .clipShape(Capsule())
                        } else {
                            HStack(spacing: 3) {
                                Text(Formatters.formatTimeRange(startISO: item.startDate, endISO: item.endDate, isOngoing: false))
                                    .appFont(size: 11.5, weight: .medium)
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .monospacedDigit()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(AppTheme.textTertiary)
                            }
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
                } else if item.isOngoing == true && (item.matchedStationRuleId ?? item.stationRuleId) != nil {
                    FeeBadgeButton(
                        text: "自动计费中",
                        icon: "bolt.fill",
                        tint: AppTheme.teal,
                        backgroundColor: AppTheme.teal.opacity(0.12),
                        showEditIcon: false
                    ) {
                        onTapCard()
                    }
                } else if item.isOngoing == true {
                    FeeBadgeButton(
                        text: "充电中 · 待计费",
                        icon: "bolt.fill",
                        tint: AppTheme.orange,
                        backgroundColor: AppTheme.orange.opacity(0.12),
                        showEditIcon: false
                    ) {
                        onTapCard()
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
