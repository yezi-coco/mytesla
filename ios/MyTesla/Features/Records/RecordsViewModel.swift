import Foundation
import SwiftUI

enum RecordTypeFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case drive = "drive"
    case charge = "charge"
    case parking = "parking"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "全部"
        case .drive: return "行程"
        case .charge: return "充电"
        case .parking: return "停车"
        }
    }
    var icon: String {
        switch self {
        case .all: return "line.3.horizontal.decrease.circle"
        case .drive: return "steeringwheel"
        case .charge: return "bolt.car.fill"
        case .parking: return "p.circle.fill"
        }
    }
}

enum DatePeriodPreset: String, CaseIterable, Identifiable {
    case last30d = "30d"
    case thisWeek = "this_week"
    case thisMonth = "this_month"
    case thisYear = "this_year"
    case all = "all"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .last30d: return "近 30 天"
        case .thisWeek: return "本周"
        case .thisMonth: return "本月"
        case .thisYear: return "本年"
        case .all: return "全部"
        }
    }

    var icon: String {
        switch self {
        case .last30d: return "30.square"
        case .thisWeek: return "calendar"
        case .thisMonth: return "calendar.badge.clock"
        case .thisYear: return "calendar.circle"
        case .all: return "infinity"
        }
    }
}

struct TimelineSection: Identifiable {
    let id: String // YYYY-MM-DD
    let title: String
    let items: [TimelineItem]
}

private struct CachedRecentSummary: Codable {
    let drive: RecentDriveSummary?
    let charge: RecentChargeSummary?
    let slowChargeReminder: SlowChargeReminder?
}

@MainActor
final class RecordsViewModel: ObservableObject {
    @Published var recentDrive: RecentDriveSummary?
    @Published var recentCharge: RecentChargeSummary?
    @Published var slowChargeReminder: SlowChargeReminder?
    @Published var items: [TimelineItem] = [] {
        didSet { rebuildSections() }
    }
    @Published private(set) var groupedSections: [TimelineSection] = []
    private(set) var prefetchTriggerId: String? = nil
    @Published var isLoading = false
    @Published var isRefreshing = false
    @Published var isLoadingMore = false
    @Published var hasMore = false
    @Published var errorMessage: String?

    // Filters
    @Published var selectedType: RecordTypeFilter = .all
    @Published var selectedPeriod: DatePeriodPreset = .last30d
    @Published var useCustomDate: Bool = false
    @Published var customStartDate: Date = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @Published var customEndDate: Date = Date()
    @Published var selectedCategory: String? = nil

    // Batch classification mode
    @Published var isBatchMode: Bool = false
    @Published var selectedDriveIds: Set<Int> = []

    private var currentPage: Int = 1
    private let pageSize: Int = 10
    private var resolvedBackfillKeys: Set<String> = []
    private var backfillAttempts: [String: Int] = [:]

    var hasActiveFilter: Bool {
        selectedType != .all || selectedPeriod != .last30d || useCustomDate || selectedCategory != nil
    }

    private func rebuildSections() {
        var order: [String] = []
        var dict: [String: [TimelineItem]] = [:]
        for item in items {
            let key = Formatters.dayKey(from: item.startDate)
            if dict[key] == nil {
                order.append(key)
                dict[key] = []
            }
            dict[key]?.append(item)
        }
        let now = Date()
        groupedSections = order.map { key in
            let firstISO = dict[key]?.first?.startDate ?? ""
            return TimelineSection(
                id: key,
                title: Formatters.formatTimelineDayHeader(firstISO, now: now),
                items: dict[key] ?? []
            )
        }
        prefetchTriggerId = items.isEmpty ? nil : items[max(0, items.count - 3)].id
    }

    @discardableResult
    func loadAll(api: APIClient, allowBackfill: Bool = true, showInitialSpinner: Bool = true) async -> Bool {
        if showInitialSpinner || items.isEmpty {
            isLoading = true
        }
        errorMessage = nil
        currentPage = 1
        var succeeded = false

        if !api.isDemoMode && items.isEmpty {
            if let cached: [TimelineItem] = await LocalDiskCache.shared.load([TimelineItem].self, key: "timeline_default") {
                items = cached
            }
            if let cachedSummary: CachedRecentSummary = await LocalDiskCache.shared.load(CachedRecentSummary.self, key: "recent_summary") {
                recentDrive = cachedSummary.drive
                recentCharge = cachedSummary.charge
                slowChargeReminder = cachedSummary.slowChargeReminder
            } else if let cachedRecent: RecentDriveSummary = await LocalDiskCache.shared.load(RecentDriveSummary.self, key: "recent_drive") {
                recentDrive = cachedRecent
            }
        }

        do {
            async let recentTask = api.fetchRecentDrive()
            async let timelineTask = api.fetchTimeline(
                type: selectedType.rawValue,
                period: useCustomDate ? nil : selectedPeriod.rawValue,
                startDate: useCustomDate ? Formatters.formatYMD(customStartDate) : nil,
                endDate: useCustomDate ? Formatters.formatYMD(customEndDate) : nil,
                category: selectedCategory,
                page: 1,
                pageSize: pageSize
            )
            let (recentRes, timelineRes) = try await (recentTask, timelineTask)
            self.recentDrive = recentRes.drive
            self.recentCharge = recentRes.charge
            self.slowChargeReminder = recentRes.slowChargeReminder
            self.items = timelineRes.items
            self.hasMore = timelineRes.hasMore
            succeeded = true
            if !api.isDemoMode && !hasActiveFilter {
                await LocalDiskCache.shared.save(timelineRes.items, key: "timeline_default")
                await LocalDiskCache.shared.save(
                    CachedRecentSummary(
                        drive: recentRes.drive,
                        charge: recentRes.charge,
                        slowChargeReminder: recentRes.slowChargeReminder
                    ),
                    key: "recent_summary"
                )
            }
            if !api.isDemoMode && allowBackfill {
                Task { await backfillMissingAddresses(api: api) }
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
        return succeeded
    }

    func hydrateDiskCacheIfNeeded(api: APIClient) async {
        guard !api.isDemoMode, items.isEmpty else { return }
        if let cached: [TimelineItem] = await LocalDiskCache.shared.load([TimelineItem].self, key: "timeline_default") {
            items = cached
        }
        if let cachedSummary: CachedRecentSummary = await LocalDiskCache.shared.load(CachedRecentSummary.self, key: "recent_summary") {
            recentDrive = cachedSummary.drive
            recentCharge = cachedSummary.charge
            slowChargeReminder = cachedSummary.slowChargeReminder
        } else if let cachedRecent: RecentDriveSummary = await LocalDiskCache.shared.load(RecentDriveSummary.self, key: "recent_drive") {
            recentDrive = cachedRecent
        }
    }

    /// Cancellation-safe pull-to-refresh / cold-start sync returning an explicit user-facing outcome.
    func refresh(api: APIClient) async -> RefreshOutcome {
        guard !isRefreshing else { return .success("正在刷新") }
        isRefreshing = true
        defer { isRefreshing = false }

        await hydrateDiskCacheIfNeeded(api: api)
        let previousIds = Set(items.map(\.id))
        let ok = await Task { @MainActor in
            await self.loadAll(api: api, allowBackfill: true, showInitialSpinner: false)
        }.value

        guard ok else {
            return .failure("刷新失败 · 点此重试")
        }
        let addedCount = previousIds.isEmpty ? 0 : items.filter { !previousIds.contains($0.id) }.count
        if addedCount > 0 {
            return .success("已更新 · 新增 \(addedCount) 条")
        }
        return .success("已更新 · 已是最新")
    }

    func loadMore(api: APIClient) async {
        guard hasMore, !isLoadingMore, !isLoading else { return }
        isLoadingMore = true
        let nextPage = currentPage + 1
        do {
            let res = try await api.fetchTimeline(
                type: selectedType.rawValue,
                period: useCustomDate ? nil : selectedPeriod.rawValue,
                startDate: useCustomDate ? Formatters.formatYMD(customStartDate) : nil,
                endDate: useCustomDate ? Formatters.formatYMD(customEndDate) : nil,
                category: selectedCategory,
                page: nextPage,
                pageSize: pageSize
            )
            let existing = Set(items.map(\.id))
            let newOnes = res.items.filter { !existing.contains($0.id) }
            if !newOnes.isEmpty {
                items.append(contentsOf: newOnes)
                if !api.isDemoMode {
                    Task { await backfillMissingAddresses(api: api, targetItems: newOnes) }
                }
            }
            hasMore = res.hasMore
            currentPage = nextPage
        } catch {
            // Keep silent on load-more errors
        }
        isLoadingMore = false
    }

    func toggleSelection(driveId: Int) {
        if selectedDriveIds.contains(driveId) {
            selectedDriveIds.remove(driveId)
        } else {
            selectedDriveIds.insert(driveId)
        }
    }

    private func matchesSelectedCategory(_ category: String?) -> Bool {
        guard let filter = selectedCategory else { return true }
        if filter == "uncategorized" { return category == nil }
        return category == filter
    }

    func applyBatchCategory(_ category: String?, api: APIClient) async {
        let ids = Array(selectedDriveIds)
        guard !ids.isEmpty else { return }
        do {
            try await api.batchTagDrives(driveIds: ids, category: category)
            let taggedIds = selectedDriveIds
            withAnimation(.snappy(duration: 0.25)) {
                for idx in items.indices {
                    if let did = items[idx].driveId, taggedIds.contains(did) {
                        items[idx].category = category
                    }
                }
                if selectedCategory != nil && !matchesSelectedCategory(category) {
                    items.removeAll { item in
                        guard let did = item.driveId else { return false }
                        return taggedIds.contains(did)
                    }
                }
                selectedDriveIds.removeAll()
                isBatchMode = false
            }
            if items.isEmpty && hasMore {
                await loadMore(api: api)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateParkingFee(parkingKey: String, fee: Double, api: APIClient) async -> Bool {
        do {
            try await api.updateParkingFee(parkingKey: parkingKey, feeAmount: fee)
            if let idx = items.firstIndex(where: { $0.parkingKey == parkingKey }) {
                items[idx].feeAmount = fee
                items[idx].feeStatus = "manual"
                items[idx].isManualFee = true
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func updateChargeCost(chargeId: Int, cost: Double, api: APIClient) async -> Bool {
        do {
            try await api.updateChargeCost(chargeId: chargeId, cost: cost)
            if let idx = items.firstIndex(where: { $0.chargeId == chargeId }) {
                items[idx].cost = cost
                items[idx].isManualCost = true
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func updateChargeParkingFee(chargeId: Int, fee: Double, api: APIClient) async -> Bool {
        do {
            try await api.updateChargeParkingFee(chargeId: chargeId, parkingFee: fee)
            if let idx = items.firstIndex(where: { $0.chargeId == chargeId }) {
                items[idx].parkingFee = fee
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func quickTagDrive(driveId: Int, category: String?, api: APIClient) async -> Bool {
        guard let idx = items.firstIndex(where: { $0.driveId == driveId }) else { return false }
        let previous = items[idx].category
        items[idx].category = category
        do {
            try await api.batchTagDrives(driveIds: [driveId], category: category)
            if selectedCategory != nil && !matchesSelectedCategory(category) {
                withAnimation(.snappy(duration: 0.25)) {
                    items.removeAll { $0.driveId == driveId }
                }
                if items.isEmpty && hasMore {
                    await loadMore(api: api)
                }
            }
            return true
        } catch {
            if let restoreIdx = items.firstIndex(where: { $0.driveId == driveId }) {
                items[restoreIdx].category = previous
            }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func resetFilters() {
        selectedType = .all
        selectedPeriod = .last30d
        useCustomDate = false
        selectedCategory = nil
    }

    private func backfillMissingAddresses(api: APIClient, targetItems: [TimelineItem]? = nil) async {
        var coords: [(Double, Double)] = []
        if targetItems == nil {
            if let drive = recentDrive, drive.needsGeocode {
                if let lat = drive.startLat, let lon = drive.startLon { coords.append((lat, lon)) }
                if let lat = drive.endLat, let lon = drive.endLon { coords.append((lat, lon)) }
            }
            if let charge = recentCharge, charge.needsGeocode == true {
                if let lat = charge.lat, let lon = charge.lon { coords.append((lat, lon)) }
            }
        }
        for item in (targetItems ?? items) where item.needsGeocode == true {
            if let lat = item.startLat, let lon = item.startLon { coords.append((lat, lon)) }
            if let lat = item.endLat, let lon = item.endLon { coords.append((lat, lon)) }
            if let lat = item.lat, let lon = item.lon { coords.append((lat, lon)) }
        }
        var seen: Set<String> = []
        let freshCoords = coords.filter { lat, lon in
            let key = String(format: "%.4f,%.4f", lat, lon)
            guard !seen.contains(key),
                  !resolvedBackfillKeys.contains(key),
                  (backfillAttempts[key] ?? 0) < 2 else { return false }
            seen.insert(key)
            return true
        }
        guard !freshCoords.isEmpty else { return }
        var resolvedAny = false
        for (lat, lon) in freshCoords.prefix(12) {
            let key = String(format: "%.4f,%.4f", lat, lon)
            backfillAttempts[key, default: 0] += 1
            if await ReverseGeocoderService.shared.resolveAndCache(lat: lat, lon: lon, apiClient: api) != nil {
                resolvedBackfillKeys.insert(key)
                resolvedAny = true
            }
        }
        if resolvedAny {
            await loadAll(api: api, allowBackfill: false, showInitialSpinner: false)
        }
    }
}
