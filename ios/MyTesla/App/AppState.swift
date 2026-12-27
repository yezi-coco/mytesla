import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppState {
    var serverBaseURL: String {
        didSet {
            UserDefaults.standard.set(serverBaseURL, forKey: Keys.serverBaseURL)
            apiClient.baseURL = serverBaseURL
        }
    }

    var apiToken: String {
        didSet {
            UserDefaults.standard.set(apiToken, forKey: Keys.apiToken)
            apiClient.apiToken = apiToken
        }
    }

    var isDemoMode: Bool {
        didSet {
            UserDefaults.standard.set(isDemoMode, forKey: Keys.isDemoMode)
            apiClient.isDemoMode = isDemoMode
        }
    }

    var selectedCarId: Int? {
        didSet {
            if let id = selectedCarId {
                UserDefaults.standard.set(id, forKey: Keys.selectedCarId)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.selectedCarId)
            }
            apiClient.selectedCarId = selectedCarId
        }
    }

    var fontConfig: AppFontConfig {
        didSet {
            if let data = try? JSONEncoder().encode(fontConfig) {
                UserDefaults.standard.set(data, forKey: Keys.fontConfig)
            }
        }
    }

    var importedFonts: [ImportedFontRecord] {
        didSet {
            if let data = try? JSONEncoder().encode(importedFonts) {
                UserDefaults.standard.set(data, forKey: Keys.importedFonts)
            }
            AppFontCatalog.setImportedRecords(importedFonts)
        }
    }

    var slowChargeReminderEnabled: Bool {
        didSet {
            UserDefaults.standard.set(slowChargeReminderEnabled, forKey: Keys.slowChargeReminderEnabled)
            if slowChargeReminderEnabled {
                clearSlowChargeReminderSnooze(carId: selectedCarId ?? cars.first?.id)
            }
        }
    }

    var slowChargeSnoozeVersion: Int = 0
    var cars: [CarItem] = []
    var health: HealthResponse?
    var selectedTab: AppTab = .records
    var hideTabBar: Bool = false
    var sessionVersion: Int = 0
    var statsRevision: Int = 0
    var recordsRevision: Int = 0

    @ObservationIgnored let apiClient: APIClient
    @ObservationIgnored private var isRefreshingMetadata = false
    @ObservationIgnored private var lastMetadataRefreshAt: Date?

    private enum Keys {
        static let serverBaseURL = "mytesla.serverBaseURL"
        static let apiToken = "mytesla.apiToken"
        static let isDemoMode = "mytesla.isDemoMode"
        static let selectedCarId = "mytesla.selectedCarId"
        static let fontConfig = "mytesla.fontConfig"
        static let importedFonts = "mytesla.importedFonts"
        static let slowChargeReminderEnabled = "mytesla.slowChargeReminderEnabled"
        static let slowChargeSnoozePrefix = "mytesla.slowChargeSnoozeUntil_"
    }

    init() {
        let savedURL = UserDefaults.standard.string(forKey: Keys.serverBaseURL) ?? ""
        let savedToken = UserDefaults.standard.string(forKey: Keys.apiToken) ?? ""
        let savedDemo = UserDefaults.standard.bool(forKey: Keys.isDemoMode)
        let rawCar = UserDefaults.standard.integer(forKey: Keys.selectedCarId)
        let savedCarId: Int? = rawCar > 0 ? rawCar : nil

        let loadedImported: [ImportedFontRecord]
        if let impData = UserDefaults.standard.data(forKey: Keys.importedFonts),
           let decoded = try? JSONDecoder().decode([ImportedFontRecord].self, from: impData) {
            loadedImported = decoded
        } else {
            loadedImported = []
        }

        let loadedFontConfig: AppFontConfig
        if let cfgData = UserDefaults.standard.data(forKey: Keys.fontConfig),
           let decoded = try? JSONDecoder().decode(AppFontConfig.self, from: cfgData) {
            loadedFontConfig = decoded
        } else {
            loadedFontConfig = AppFontConfig()
        }

        let savedReminderEnabled: Bool
        if UserDefaults.standard.object(forKey: Keys.slowChargeReminderEnabled) == nil {
            savedReminderEnabled = true
        } else {
            savedReminderEnabled = UserDefaults.standard.bool(forKey: Keys.slowChargeReminderEnabled)
        }

        self.serverBaseURL = savedURL
        self.apiToken = savedToken
        self.isDemoMode = savedDemo
        self.selectedCarId = savedCarId
        self.importedFonts = loadedImported
        self.fontConfig = loadedFontConfig
        self.slowChargeReminderEnabled = savedReminderEnabled
        AppFontCatalog.registerSavedFonts(loadedImported)
        self.apiClient = APIClient(baseURL: savedURL, apiToken: savedToken, isDemoMode: savedDemo, selectedCarId: savedCarId)
    }

    var fontSummaryText: String {
        let pct = Int((fontConfig.clampedScale * 100.0).rounded())
        if fontConfig.syncLanguages {
            return "\(AppFontCatalog.shortName(for: fontConfig.chineseFontId)) · \(pct)%"
        }
        let cn = AppFontCatalog.shortName(for: fontConfig.chineseFontId)
        let en = AppFontCatalog.shortName(for: fontConfig.englishFontId)
        return "\(cn) / \(en) · \(pct)%"
    }

    func importCustomFont(from url: URL) async throws -> ImportedFontRecord {
        let record = try await Task.detached(priority: .userInitiated) {
            try AppFontCatalog.importFontFile(from: url)
        }.value
        importedFonts.append(record)
        var next = fontConfig
        next.revision += 1
        fontConfig = next
        return record
    }

    func deleteImportedFont(_ record: ImportedFontRecord) {
        AppFontCatalog.removeFontFile(record)
        importedFonts.removeAll { $0.id == record.id }
        var next = fontConfig
        if next.chineseFontId == record.id {
            next.chineseFontId = AppFontCatalog.systemId
        }
        if next.englishFontId == record.id {
            next.englishFontId = AppFontCatalog.systemId
        }
        next.revision += 1
        fontConfig = next
    }

    func resetFontConfig() {
        var next = AppFontConfig()
        next.revision = fontConfig.revision + 1
        fontConfig = next
    }

    var isConfigured: Bool {
        isDemoMode || !serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var selectedCarName: String {
        if let cid = selectedCarId, let car = cars.first(where: { $0.id == cid }) {
            return car.name
        }
        return cars.first?.name ?? (isDemoMode ? "MyTesla Model Y" : "未连接车辆")
    }

    func notifyStatsChanged() {
        statsRevision += 1
    }

    func notifyRecordsChanged() {
        recordsRevision += 1
    }

    private func snoozeKey(for carId: Int?) -> String {
        "\(Keys.slowChargeSnoozePrefix)\(carId ?? 0)"
    }

    func isSlowChargeReminderSnoozed(carId: Int?) -> Bool {
        let _ = slowChargeSnoozeVersion
        let untilTs = UserDefaults.standard.double(forKey: snoozeKey(for: carId))
        guard untilTs > 0 else { return false }
        return Date().timeIntervalSince1970 < untilTs
    }

    func snoozeSlowChargeReminder(carId: Int?, days: Int = 3) {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let wakeDate = cal.date(byAdding: .day, value: days + 1, to: todayStart)
            ?? Date().addingTimeInterval(Double(days) * 86400)
        UserDefaults.standard.set(wakeDate.timeIntervalSince1970, forKey: snoozeKey(for: carId))
        slowChargeSnoozeVersion += 1
    }

    func clearSlowChargeReminderSnooze(carId: Int?) {
        let key = snoozeKey(for: carId)
        guard UserDefaults.standard.object(forKey: key) != nil else { return }
        UserDefaults.standard.removeObject(forKey: key)
        slowChargeSnoozeVersion += 1
    }

    func setLegacyTabBarHidden(_ hidden: Bool) {
        if #unavailable(iOS 26.0) {
            hideTabBar = hidden
        }
    }

    func applyLiveConnection(baseURL: String, token: String, health: HealthResponse) {
        self.isDemoMode = false
        self.serverBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.health = health
        self.lastMetadataRefreshAt = nil
        self.sessionVersion += 1
    }

    func enterDemoMode() {
        self.isDemoMode = true
        self.health = MockDataProvider.shared.health()
        self.cars = MockDataProvider.shared.cars
        self.selectedCarId = cars.first?.id
        self.lastMetadataRefreshAt = nil
        self.sessionVersion += 1
    }

    func refreshSystemMetadata(force: Bool = false) async {
        guard isConfigured, !isRefreshingMetadata else { return }
        if !force, let last = lastMetadataRefreshAt, Date().timeIntervalSince(last) < 3.0 {
            return
        }
        isRefreshingMetadata = true
        defer { isRefreshingMetadata = false }

        if let h = try? await apiClient.healthCheck() {
            self.health = h
        }
        if let list = try? await apiClient.fetchCars() {
            self.cars = list
            if selectedCarId == nil || !list.contains(where: { $0.id == selectedCarId }) {
                selectedCarId = list.first?.id
            }
        }
        self.lastMetadataRefreshAt = Date()
    }
}
