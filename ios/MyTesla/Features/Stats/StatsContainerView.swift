import SwiftUI

struct StatsContainerView: View {
    @Environment(AppState.self) private var appState
    @StateObject private var vm = StatsViewModel()

    @State private var path = NavigationPath()
    @State private var showDateFilter = false
    @State private var showCalendarShare = false
    @State private var selectedDayKey: String? = nil

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .top) {
                (vm.mode == .calendar ? Color.white : AppTheme.pageBackground)
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.2), value: vm.mode)

                if vm.mode == .summary {
                    ScrollView {
                        VStack(spacing: 12) {
                            if vm.isRefreshing {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("正在刷新统计...")
                                        .appFont(size: 12.5, weight: .medium)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.95))
                                .clipShape(Capsule())
                                .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            StatsSummaryView(vm: vm)
                        }
                        .animation(.snappy(duration: 0.22), value: vm.isRefreshing)
                        .padding(.horizontal, AppTheme.pagePadding)
                        .padding(.bottom, AppTheme.scrollBottomInset)
                    }
                    .contentMargins(.top, 54, for: .scrollContent)
                    .contentMargins(.top, 54, for: .scrollIndicators)
                    .refreshable {
                        await vm.refresh(api: appState.apiClient)
                    }
                    .transition(.opacity.combined(with: .move(edge: .leading)))
                } else {
                    StatsCalendarView(
                        vm: vm,
                        onLoadEarlier: {
                            Task { await vm.loadEarlierMonths(api: appState.apiClient) }
                        },
                        onTapActiveDay: { dateKey in
                            selectedDayKey = dateKey
                            Task { await vm.loadDayRecords(date: dateKey, api: appState.apiClient) }
                        }
                    )
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                }

                // Sticky floating glass header
                FloatingStickyHeader(fadeColor: vm.mode == .calendar ? Color.white : AppTheme.pageBackground) {
                    headerBar
                }
            }
            .toolbar(.hidden, for: .navigationBar)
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
        .sheet(isPresented: $showDateFilter) {
            StatsDateFilterSheet(vm: vm) {
                Task { await vm.loadSummary(api: appState.apiClient) }
            }
        }
        .sheet(isPresented: $showCalendarShare) {
            CalendarShareSheet(api: appState.apiClient)
        }
        .sheet(item: Binding(
            get: { selectedDayKey.map { IdentifiableString(id: $0) } },
            set: { selectedDayKey = $0?.id }
        )) { wrapper in
            DayRecordsSheet(
                dateKey: wrapper.id,
                response: vm.dayRecords,
                onSelectRoute: { route in
                    selectedDayKey = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        path.append(route)
                    }
                },
                onFeeUpdated: {
                    Task { await vm.loadDayRecords(date: wrapper.id, api: appState.apiClient) }
                }
            )
        }
        .task(id: appState.sessionVersion) {
            await vm.loadSummary(api: appState.apiClient)
            // Calendar months load lazily when switching to .calendar (eliminates wasted startup work)
            if vm.mode == .calendar {
                await vm.loadRecentMonths(api: appState.apiClient, force: true)
            }
        }
        .onChange(of: appState.statsRevision) { _, _ in
            Task { await vm.loadSummary(api: appState.apiClient) }
        }
        .onChange(of: path.count) { _, count in
            if count == 0 { appState.setLegacyTabBarHidden(false) }
        }
    }

    private var headerBar: some View {
        HStack {
            // Top-left 2-item switcher ONLY (统计 / 日历; NO 成就 or 排行!)
            Menu {
                ForEach(StatsMode.allCases) { m in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            vm.mode = m
                        }
                        if m == .calendar && vm.calendarMonths.isEmpty {
                            Task { await vm.loadRecentMonths(api: appState.apiClient) }
                        }
                    } label: {
                        Label(m.title, systemImage: vm.mode == m ? "checkmark" : m.icon)
                    }
                }
            } label: {
                Image(systemName: vm.mode == .summary ? "chart.bar.fill" : "calendar")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 40, height: 40)
                    .liquidGlassCircle(interactive: true)
            }

            Spacer()

            Text(vm.mode == .summary ? "统计 · \(vm.periodTitle)" : "日历")
                .appFont(size: 17, weight: .semibold)
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)

            Spacer()

            // Summary top-right: ONLY filter; Calendar top-right: ONLY share
            if vm.mode == .summary {
                LiquidGlassCircleButton(systemName: "line.3.horizontal.decrease") {
                    showDateFilter = true
                }
            } else {
                LiquidGlassCircleButton(systemName: "square.and.arrow.up") {
                    showCalendarShare = true
                }
            }
        }
    }
}

private struct IdentifiableString: Identifiable {
    let id: String
}
