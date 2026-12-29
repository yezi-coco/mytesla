import Foundation
import SwiftUI

enum StatsMode: String, CaseIterable, Identifiable {
    case summary
    case calendar

    var id: String { rawValue }
    var title: String { self == .summary ? "统计" : "日历" }
    var icon: String { self == .summary ? "chart.bar.fill" : "calendar" }
}

struct CalendarGridCell: Identifiable, Equatable {
    let id: String
    let day: Int?
}

/// Precomputed immutable month presentation model so calendar scrolling performs zero per-frame Calendar math.
struct CalendarMonthDisplayModel: Identifiable {
    let id: String
    let year: Int
    let month: Int
    let title: String
    let isCurrentMonth: Bool
    let todayKey: String
    let dayMap: [String: CalendarDayItem]
    let maxDist: Double
    let weeks: [[CalendarGridCell]]

    static func build(from data: CalendarMonthResponse, now: Date = Date()) -> CalendarMonthDisplayModel {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday-first
        let curYear = cal.component(.year, from: now)
        let curMonth = cal.component(.month, from: now)
        let todayKey = Formatters.formatYMD(now)

        let dayMap = Dictionary(uniqueKeysWithValues: data.days.map { ($0.date, $0) })
        let maxDist = max(1.0, data.days.map(\.distanceKm).max() ?? 1.0)

        var weeks: [[CalendarGridCell]] = []
        if let first = cal.date(from: DateComponents(year: data.year, month: data.month, day: 1)),
           let range = cal.range(of: .day, in: .month, for: first) {
            let weekday = cal.component(.weekday, from: first) // 1=Sun, 2=Mon, ..., 7=Sat
            let leadingBlanks = (weekday + 5) % 7 // Mon=0, ..., Sun=6
            var flat: [CalendarGridCell] = []
            for i in 0..<leadingBlanks {
                flat.append(CalendarGridCell(id: "b_\(i)", day: nil))
            }
            for d in range {
                flat.append(CalendarGridCell(id: "d_\(d)", day: d))
            }
            let remainder = flat.count % 7
            if remainder != 0 {
                for i in 0..<(7 - remainder) {
                    flat.append(CalendarGridCell(id: "t_\(i)", day: nil))
                }
            }
            for start in stride(from: 0, to: flat.count, by: 7) {
                weeks.append(Array(flat[start..<(start + 7)]))
            }
        }

        return CalendarMonthDisplayModel(
            id: "\(data.year)-\(data.month)",
            year: data.year,
            month: data.month,
            title: data.year == curYear ? "\(data.month)月" : "\(data.year)年\(data.month)月",
            isCurrentMonth: data.year == curYear && data.month == curMonth,
            todayKey: todayKey,
            dayMap: dayMap,
            maxDist: maxDist,
            weeks: weeks
        )
    }
}

@MainActor
final class StatsViewModel: ObservableObject {
    @Published var mode: StatsMode = .summary
    @Published var selectedPeriod: DatePeriodPreset = .last30d
    @Published var useCustomDate: Bool = false
    @Published var customStartDate: Date = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    @Published var customEndDate: Date = Date()

    @Published var summary: StatsSummaryResponse?
    @Published var calendarMonths: [CalendarMonthResponse] = [] {
        didSet { rebuildCalendarDisplayModels() }
    }
    @Published private(set) var calendarDisplayMonths: [CalendarMonthDisplayModel] = []
    @Published var isLoadingEarlierMonths = false
    @Published var recentParkings: [TimelineItem] = []
    @Published var dayRecords: DayRecordsResponse?
    @Published var isLoading = false
    @Published var isRefreshing = false
    @Published var errorMessage: String?

    private func rebuildCalendarDisplayModels() {
        let now = Date()
        calendarDisplayMonths = calendarMonths.map { CalendarMonthDisplayModel.build(from: $0, now: now) }
    }

    var periodTitle: String {
        if useCustomDate {
            return "\(Formatters.formatYMD(customStartDate)) ~ \(Formatters.formatYMD(customEndDate))"
        }
        return selectedPeriod.title
    }

    @discardableResult
    func loadSummary(api: APIClient, showInitialSpinner: Bool = true) async -> Bool {
        if showInitialSpinner || summary == nil {
            isLoading = true
        }
        errorMessage = nil
        var succeeded = false
        if !api.isDemoMode && summary == nil {
            if let cached: StatsSummaryResponse = await LocalDiskCache.shared.load(StatsSummaryResponse.self, key: "stats_30d") {
                summary = cached
            }
        }
        do {
            let res = try await api.fetchStatsSummary(
                period: useCustomDate ? "custom" : selectedPeriod.rawValue,
                startDate: useCustomDate ? Formatters.formatYMD(customStartDate) : nil,
                endDate: useCustomDate ? Formatters.formatYMD(customEndDate) : nil
            )
            summary = res
            succeeded = true
            if !api.isDemoMode && !useCustomDate && selectedPeriod == .last30d {
                await LocalDiskCache.shared.save(res, key: "stats_30d")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
        return succeeded
    }

    func hydrateDiskCacheIfNeeded(api: APIClient) async {
        guard !api.isDemoMode, summary == nil else { return }
        if let cached: StatsSummaryResponse = await LocalDiskCache.shared.load(StatsSummaryResponse.self, key: "stats_30d") {
            summary = cached
        }
    }

    /// Cancellation-safe pull-to-refresh / cold-start sync returning an explicit outcome for the docked banner.
    func refresh(api: APIClient) async -> RefreshOutcome {
        guard !isRefreshing else { return .success("正在刷新") }
        isRefreshing = true
        defer { isRefreshing = false }

        await hydrateDiskCacheIfNeeded(api: api)
        let ok = await Task { @MainActor in
            await self.loadSummary(api: api, showInitialSpinner: false)
        }.value

        return ok ? .success("统计已更新 · 刚刚") : .failure("刷新失败 · 点此重试")
    }

    func loadRecentMonths(api: APIClient, count: Int = 6, force: Bool = false) async {
        if !force && !calendarMonths.isEmpty { return }
        let cal = Calendar.current
        let now = Date()
        let targets: [(Int, Int)] = (0..<count).compactMap { offset in
            guard let d = cal.date(byAdding: .month, value: -offset, to: now) else { return nil }
            return (cal.component(.year, from: d), cal.component(.month, from: d))
        }
        // Fetch all months in parallel, then sort chronologically ascending (oldest top, current bottom)
        let results = await fetchMonthsParallel(targets: targets, api: api)
        calendarMonths = results
    }

    func loadEarlierMonths(api: APIClient, count: Int = 6) async {
        guard !isLoadingEarlierMonths else { return }
        guard let first = calendarMonths.first else {
            await loadRecentMonths(api: api, count: count)
            return
        }
        isLoadingEarlierMonths = true
        defer { isLoadingEarlierMonths = false }

        let cal = Calendar.current
        guard let earliestDate = cal.date(from: DateComponents(year: first.year, month: first.month, day: 1)) else {
            return
        }
        let targets: [(Int, Int)] = (1...count).compactMap { offset in
            guard let d = cal.date(byAdding: .month, value: -offset, to: earliestDate) else { return nil }
            return (cal.component(.year, from: d), cal.component(.month, from: d))
        }
        let existingKeys = Set(calendarMonths.map { "\($0.year)-\($0.month)" })
        let older = await fetchMonthsParallel(targets: targets, api: api)
            .filter { !existingKeys.contains("\($0.year)-\($0.month)") }
        if !older.isEmpty {
            calendarMonths = older + calendarMonths
        }
    }

    private func fetchMonthsParallel(targets: [(Int, Int)], api: APIClient) async -> [CalendarMonthResponse] {
        await withTaskGroup(of: CalendarMonthResponse?.self) { group in
            for pair in targets {
                group.addTask {
                    try? await api.fetchCalendarMonth(year: pair.0, month: pair.1)
                }
            }
            var collected: [CalendarMonthResponse] = []
            for await res in group {
                if let res { collected.append(res) }
            }
            return collected.sorted { ($0.year, $0.month) < ($1.year, $1.month) }
        }
    }

    func loadRecentParkings(api: APIClient) async {
        if let res = try? await api.fetchRecentParkings(period: selectedPeriod.rawValue, limit: 25) {
            recentParkings = res.items
        }
    }

    func updateParkingFee(parkingKey: String, fee: Double, api: APIClient) async -> Bool {
        do {
            try await api.updateParkingFee(parkingKey: parkingKey, feeAmount: fee)
            if let idx = recentParkings.firstIndex(where: { $0.parkingKey == parkingKey }) {
                recentParkings[idx].feeAmount = fee
                recentParkings[idx].isManualFee = true
            }
            await loadSummary(api: api)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func loadDayRecords(date: String, api: APIClient) async {
        dayRecords = nil
        dayRecords = try? await api.fetchDayRecords(date: date)
    }
}
