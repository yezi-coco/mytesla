import SwiftUI

struct StatsCalendarView: View {
    @ObservedObject var vm: StatsViewModel
    let onLoadEarlier: () -> Void
    let onTapActiveDay: (String) -> Void

    @State private var hasAnchoredBottom = false
    @State private var pendingAnchorId: String? = nil

    // Monday-first (`周一~周日`)
    private let weekdayHeaders = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 28) {
                    if vm.calendarDisplayMonths.isEmpty {
                        ProgressView("加载日历...")
                            .padding(.vertical, 60)
                    } else {
                        Button {
                            pendingAnchorId = vm.calendarDisplayMonths.first?.id
                            onLoadEarlier()
                        } label: {
                            HStack(spacing: 6) {
                                if vm.isLoadingEarlierMonths {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                Text(vm.isLoadingEarlierMonths ? "正在加载..." : "加载更早月份")
                                    .appFont(size: 12.5, weight: .semibold)
                            }
                            .foregroundStyle(AppTheme.textSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.05))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(TactilePillButtonStyle())
                        .disabled(vm.isLoadingEarlierMonths)
                        .padding(.top, 4)

                        ForEach(vm.calendarDisplayMonths) { model in
                            monthSection(model)
                                .id(model.id)
                        }
                    }
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.top, 8)
                .padding(.bottom, AppTheme.scrollBottomInset)
            }
            .defaultScrollAnchor(.bottom)
            .contentMargins(.top, 54, for: .scrollContent)
            .contentMargins(.top, 54, for: .scrollIndicators)
            .onAppear {
                anchorToLatestIfNeeded(proxy: proxy)
            }
            .onChange(of: vm.calendarDisplayMonths.last?.id) { _, _ in
                anchorToLatestIfNeeded(proxy: proxy)
            }
            .onChange(of: vm.calendarDisplayMonths.first?.id) { _, _ in
                if let anchor = pendingAnchorId {
                    proxy.scrollTo(anchor, anchor: .top)
                    pendingAnchorId = nil
                }
            }
        }
    }

    private func anchorToLatestIfNeeded(proxy: ScrollViewProxy) {
        guard !hasAnchoredBottom, let lastId = vm.calendarDisplayMonths.last?.id else { return }
        hasAnchoredBottom = true
        proxy.scrollTo(lastId, anchor: .bottom)
    }

    private func monthSection(_ model: CalendarMonthDisplayModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Month header: clean left-aligned "12月" (red for current month), NO '>', NO top-right km/trips text!
            HStack {
                Text(model.title)
                    .appFont(size: 22, weight: .bold)
                    .foregroundStyle(model.isCurrentMonth ? AppTheme.red : AppTheme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 4)

            // Monday-first weekday row
            HStack(spacing: 0) {
                ForEach(weekdayHeaders, id: \.self) { label in
                    Text(label)
                        .appFont(size: 12, weight: .medium)
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 4)

            // Week rows separated by subtle horizontal hairlines matching reference screenshot
            VStack(spacing: 0) {
                ForEach(Array(model.weeks.enumerated()), id: \.offset) { rowIdx, weekCells in
                    HStack(spacing: 0) {
                        ForEach(weekCells) { cell in
                            if let day = cell.day {
                                let dateKey = String(format: "%04d-%02d-%02d", model.year, model.month, day)
                                let info = model.dayMap[dateKey]
                                let isToday = dateKey == model.todayKey
                                let isFuture = dateKey > model.todayKey
                                let hasDrive = (info?.distanceKm ?? 0) > 0

                                Button {
                                    if hasDrive { onTapActiveDay(dateKey) }
                                } label: {
                                    VStack(spacing: 4) {
                                        Text("\(day)")
                                            .appFont(size: 16, weight: (isToday || hasDrive) ? .bold : .medium, design: .rounded)
                                            .foregroundStyle(
                                                isToday ? .white : (hasDrive ? AppTheme.textPrimary : AppTheme.textSecondary)
                                            )
                                            .frame(width: 30, height: 30)
                                            .background(isToday ? AppTheme.red : Color.clear)
                                            .clipShape(Circle())

                                        if let dist = info?.distanceKm, dist > 0 {
                                            Text(String(format: "%.1fkm", dist))
                                                .appFont(size: 10, weight: .medium, design: .rounded)
                                                .foregroundStyle(AppTheme.textSecondary)
                                                .monospacedDigit()
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.72)

                                            Capsule()
                                                .fill(AppTheme.skyBlue)
                                                .frame(width: barWidth(dist: dist, maxDist: model.maxDist), height: 3.5)
                                        } else if !isFuture {
                                            Image(systemName: "moon.zzz.fill")
                                                .font(.system(size: 10))
                                                .foregroundStyle(Color(hex: 0xD1D5DB))
                                                .frame(height: 19)
                                        } else {
                                            Color.clear.frame(height: 19)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 62, alignment: .top)
                                    .padding(.top, 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(TactilePillButtonStyle())
                                .disabled(!hasDrive)
                            } else {
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 62)
                                    .padding(.top, 8)
                            }
                        }
                    }
                    if rowIdx < model.weeks.count - 1 {
                        Rectangle()
                            .fill(Color.black.opacity(0.055))
                            .frame(height: 0.7)
                    }
                }
            }
        }
    }

    private func barWidth(dist: Double, maxDist: Double) -> CGFloat {
        let ratio = min(1.0, max(0.0, dist / maxDist))
        return 14 + 16 * CGFloat(ratio)
    }
}

struct DayRecordsSheet: View {
    let dateKey: String
    let response: DayRecordsResponse?
    let onSelectRoute: (RecordsRoute) -> Void
    var onFeeUpdated: (() -> Void)? = nil

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var editingParking: TimelineItem? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let res = response {
                        HStack {
                            Text("当日总里程")
                                .appFont(size: 13.5, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer()
                            Text(String(format: "%.1f km", res.totalDistanceKm))
                                .numericFont(size: 18)
                                .foregroundStyle(AppTheme.blue)
                        }
                        .padding(.horizontal, 4)

                        ForEach(res.items) { item in
                            if item.type == "drive", let did = item.driveId {
                                DriveTimelineCard(item: item) { onSelectRoute(.drive(did)) }
                            } else if item.type == "parking", let key = item.parkingKey {
                                ParkingTimelineCard(
                                    item: item,
                                    onTapCard: { onSelectRoute(.parking(key)) },
                                    onTapFee: { editingParking = item }
                                )
                            }
                        }
                    } else {
                        ProgressView("加载当日记录...")
                            .padding(.vertical, 40)
                    }
                }
                .padding(16)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(dateKey)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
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
                        try? await appState.apiClient.updateParkingFee(parkingKey: key, feeAmount: amount)
                        appState.notifyRecordsChanged()
                        appState.notifyStatsChanged()
                        onFeeUpdated?()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
