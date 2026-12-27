import Foundation
import os

enum APIError: LocalizedError {
    case invalidURL
    case unauthorized
    case serverError(statusCode: Int, message: String)
    case decodingError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "后端地址格式无效，请检查是否包含 http:// 或 https://"
        case .unauthorized:
            return "访问令牌无效或未授权，请检查 API Token"
        case .serverError(let code, let msg):
            return "服务返回错误 (\(code))：\(msg)"
        case .decodingError(let detail):
            return "数据解析失败：\(detail)"
        case .networkError(let detail):
            return "网络连接失败：\(detail)"
        }
    }
}

final class APIClient: @unchecked Sendable {
    private struct Config {
        var baseURL: String
        var apiToken: String
        var isDemoMode: Bool
        var selectedCarId: Int?
    }

    private let configLock: OSAllocatedUnfairLock<Config>
    private let session: URLSession

    var baseURL: String {
        get { configLock.withLock { $0.baseURL } }
        set { configLock.withLock { $0.baseURL = newValue } }
    }

    var apiToken: String {
        get { configLock.withLock { $0.apiToken } }
        set { configLock.withLock { $0.apiToken = newValue } }
    }

    var isDemoMode: Bool {
        get { configLock.withLock { $0.isDemoMode } }
        set { configLock.withLock { $0.isDemoMode = newValue } }
    }

    var selectedCarId: Int? {
        get { configLock.withLock { $0.selectedCarId } }
        set { configLock.withLock { $0.selectedCarId = newValue } }
    }

    init(baseURL: String = "", apiToken: String = "", isDemoMode: Bool = false, selectedCarId: Int? = nil) {
        self.configLock = OSAllocatedUnfairLock(initialState: Config(
            baseURL: baseURL,
            apiToken: apiToken,
            isDemoMode: isDemoMode,
            selectedCarId: selectedCarId
        ))

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    private func normalizedBase(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    private func request<T: Decodable>(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: Encodable? = nil,
        overrideBaseURL: String? = nil,
        overrideToken: String? = nil
    ) async throws -> T {
        let cfg = configLock.withLock { $0 }
        let cleanBase = normalizedBase(overrideBaseURL ?? cfg.baseURL)
        guard var components = URLComponents(string: "\(cleanBase)/api/v1\(path)") else {
            throw APIError.invalidURL
        }
        let nonEmpty = queryItems.filter { $0.value != nil && !($0.value?.isEmpty ?? true) }
        if !nonEmpty.isEmpty {
            components.queryItems = nonEmpty
        }
        guard let url = components.url else {
            throw APIError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        let token = (overrideToken ?? cfg.apiToken).trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(AnyEncodable(body))
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.networkError("无效响应")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw APIError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "请求失败"
            throw APIError.serverError(statusCode: http.statusCode, message: msg)
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decodingError(error.localizedDescription)
        }
    }

    // MARK: - System (3)
    func healthCheck(overrideBaseURL: String? = nil, overrideToken: String? = nil) async throws -> HealthResponse {
        if isDemoMode && overrideBaseURL == nil {
            return await MainActor.run { MockDataProvider.shared.health() }
        }
        return try await request(path: "/health", overrideBaseURL: overrideBaseURL, overrideToken: overrideToken)
    }

    func fetchCars() async throws -> [CarItem] {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.cars } }
        return try await request(path: "/cars")
    }

    func saveAddressCache(_ payload: AddressCacheRequest) async throws {
        if isDemoMode { return }
        let _: GenericOkResponse = try await request(path: "/addresses/cache", method: "POST", body: payload)
    }

    // MARK: - Records (4)
    func fetchRecentDrive() async throws -> RecentDriveResponse {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.recentDrive() } }
        var q: [URLQueryItem] = []
        if let cid = selectedCarId { q.append(URLQueryItem(name: "car_id", value: String(cid))) }
        return try await request(path: "/records/recent", queryItems: q)
    }

    func fetchTimeline(
        type: String = "all",
        period: String? = "30d",
        startDate: String? = nil,
        endDate: String? = nil,
        category: String? = nil,
        page: Int = 1,
        pageSize: Int = 10
    ) async throws -> TimelineResponse {
        if isDemoMode {
            if page > 1 {
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            return await MainActor.run {
                MockDataProvider.shared.timeline(type: type, category: category, page: page, pageSize: pageSize)
            }
        }
        var q: [URLQueryItem] = [
            URLQueryItem(name: "type", value: type),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "page_size", value: String(pageSize))
        ]
        if let cid = selectedCarId { q.append(URLQueryItem(name: "car_id", value: String(cid))) }
        if let startDate, let endDate {
            q.append(URLQueryItem(name: "start_date", value: startDate))
            q.append(URLQueryItem(name: "end_date", value: endDate))
        } else if let period {
            q.append(URLQueryItem(name: "period", value: period))
        }
        if let category {
            q.append(URLQueryItem(name: "category", value: category))
        }
        return try await request(path: "/records/timeline", queryItems: q)
    }

    func fetchDayRecords(date: String) async throws -> DayRecordsResponse {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.dayRecords(date: date) } }
        var q = [URLQueryItem(name: "date", value: date)]
        if let cid = selectedCarId { q.append(URLQueryItem(name: "car_id", value: String(cid))) }
        return try await request(path: "/records/day", queryItems: q)
    }

    func fetchRecentParkings(period: String = "30d", limit: Int = 20) async throws -> RecentParkingsResponse {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.recentParkings() } }
        var q = [
            URLQueryItem(name: "period", value: period),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let cid = selectedCarId { q.append(URLQueryItem(name: "car_id", value: String(cid))) }
        return try await request(path: "/parkings/recent", queryItems: q)
    }

    // MARK: - Drives (2)
    func batchTagDrives(driveIds: [Int], category: String?) async throws {
        if isDemoMode {
            await MainActor.run { MockDataProvider.shared.batchTag(driveIds: driveIds, category: category) }
            return
        }
        let _: GenericOkResponse = try await request(
            path: "/drives/tags/batch",
            method: "POST",
            body: BatchTagRequest(driveIds: driveIds, category: category)
        )
    }

    func fetchDriveDetail(driveId: Int) async throws -> DriveDetail {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.driveDetail(id: driveId) } }
        return try await request(path: "/drives/\(driveId)")
    }

    // MARK: - Parkings (2)
    func fetchParkingDetail(parkingKey: String) async throws -> ParkingDetail {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.parkingDetail(key: parkingKey) } }
        let encoded = parkingKey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? parkingKey
        return try await request(path: "/parking/\(encoded)")
    }

    func updateParkingFee(parkingKey: String, feeAmount: Double) async throws {
        if isDemoMode {
            await MainActor.run { MockDataProvider.shared.updateParkingFee(key: parkingKey, fee: feeAmount) }
            return
        }
        let encoded = parkingKey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? parkingKey
        let _: GenericOkResponse = try await request(
            path: "/parking/\(encoded)/fee",
            method: "PUT",
            body: FeeUpdateRequest(feeAmount: feeAmount)
        )
    }

    // MARK: - Charges (2)
    func fetchChargeDetail(chargeId: Int) async throws -> ChargeDetail {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.chargeDetail(id: chargeId) } }
        return try await request(path: "/charges/\(chargeId)")
    }

    func updateChargeCost(chargeId: Int, cost: Double) async throws {
        if isDemoMode {
            await MainActor.run { MockDataProvider.shared.updateChargeCost(id: chargeId, cost: cost) }
            return
        }
        let _: GenericOkResponse = try await request(
            path: "/charges/\(chargeId)/cost",
            method: "PUT",
            body: ChargeCostUpdateRequest(cost: cost)
        )
    }

    func updateChargeParkingFee(chargeId: Int, parkingFee: Double) async throws {
        if isDemoMode {
            await MainActor.run { MockDataProvider.shared.updateChargeParkingFee(id: chargeId, fee: parkingFee) }
            return
        }
        let _: GenericOkResponse = try await request(
            path: "/charges/\(chargeId)/parking_fee",
            method: "PUT",
            body: ChargeParkingFeeUpdateRequest(parkingFee: parkingFee)
        )
    }

    // MARK: - Stats (2)
    func fetchStatsSummary(period: String = "30d", startDate: String? = nil, endDate: String? = nil) async throws -> StatsSummaryResponse {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.statsSummary(period: period) } }
        var q = [URLQueryItem(name: "period", value: period)]
        if let cid = selectedCarId { q.append(URLQueryItem(name: "car_id", value: String(cid))) }
        if let startDate, let endDate {
            q.append(URLQueryItem(name: "start_date", value: startDate))
            q.append(URLQueryItem(name: "end_date", value: endDate))
        }
        return try await request(path: "/stats/summary", queryItems: q)
    }

    func fetchCalendarMonth(year: Int, month: Int) async throws -> CalendarMonthResponse {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.calendarMonth(year: year, month: month) } }
        var q = [
            URLQueryItem(name: "mode", value: "month"),
            URLQueryItem(name: "year", value: String(year)),
            URLQueryItem(name: "month", value: String(month))
        ]
        if let cid = selectedCarId { q.append(URLQueryItem(name: "car_id", value: String(cid))) }
        return try await request(path: "/stats/calendar", queryItems: q)
    }

    func fetchCalendarYear(year: Int) async throws -> CalendarYearResponse {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.calendarYear(year: year) } }
        var q = [
            URLQueryItem(name: "mode", value: "year"),
            URLQueryItem(name: "year", value: String(year))
        ]
        if let cid = selectedCarId { q.append(URLQueryItem(name: "car_id", value: String(cid))) }
        return try await request(path: "/stats/calendar", queryItems: q)
    }

    // MARK: - Settings Data (6)
    func fetchFootprint(year: Int? = nil) async throws -> FootprintResponse {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.footprint(year: year) } }
        var q: [URLQueryItem] = []
        if let year { q.append(URLQueryItem(name: "year", value: String(year))) }
        if let cid = selectedCarId { q.append(URLQueryItem(name: "car_id", value: String(cid))) }
        return try await request(path: "/footprint", queryItems: q)
    }

    func fetchCategoriesSummary() async throws -> [CategorySummaryItem] {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.categoriesSummary() } }
        return try await request(path: "/categories/summary")
    }

    func fetchGeofences() async throws -> [GeofenceItem] {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.geofences } }
        return try await request(path: "/geofences")
    }

    func createGeofence(_ payload: GeofencePayload) async throws -> GeofenceItem {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.createGeofence(payload) } }
        return try await request(path: "/geofences", method: "POST", body: payload)
    }

    func updateGeofence(id: Int, payload: GeofencePayload) async throws -> GeofenceItem {
        if isDemoMode {
            return await MainActor.run {
                MockDataProvider.shared.updateGeofence(id: id, payload: payload)
                    ?? GeofenceItem(
                        id: id, name: payload.name, latitude: payload.latitude, longitude: payload.longitude,
                        radiusM: payload.radiusM, freeMinutes: payload.freeMinutes, unitMinutes: payload.unitMinutes,
                        ratePerUnit: payload.ratePerUnit, fixedFee: payload.fixedFee, capFee: payload.capFee,
                        dailyFee: payload.dailyFee, monthlyFee: payload.monthlyFee, createdAt: nil, updatedAt: nil
                    )
            }
        }
        return try await request(path: "/geofences/\(id)", method: "PUT", body: payload)
    }

    func deleteGeofence(id: Int) async throws {
        if isDemoMode {
            await MainActor.run { MockDataProvider.shared.deleteGeofence(id: id) }
            return
        }
        let _: GenericOkResponse = try await request(path: "/geofences/\(id)", method: "DELETE")
    }

    // MARK: - Charging Station TOU Rules (5)
    func fetchChargingStations() async throws -> [ChargingStationRule] {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.chargingStations } }
        return try await request(path: "/charging-stations")
    }

    func createChargingStation(_ payload: ChargingStationRulePayload) async throws -> ChargingStationRule {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.createChargingStation(payload) } }
        return try await request(path: "/charging-stations", method: "POST", body: payload)
    }

    func updateChargingStation(id: Int, payload: ChargingStationRulePayload) async throws -> ChargingStationRule {
        if isDemoMode {
            return await MainActor.run {
                MockDataProvider.shared.updateChargingStation(id: id, payload: payload)
                    ?? ChargingStationRule(
                        id: id, name: payload.name, latitude: payload.latitude, longitude: payload.longitude,
                        radiusM: payload.radiusM, slots: payload.slots, createdAt: nil, updatedAt: nil
                    )
            }
        }
        return try await request(path: "/charging-stations/\(id)", method: "PUT", body: payload)
    }

    func deleteChargingStation(id: Int) async throws {
        if isDemoMode {
            await MainActor.run { MockDataProvider.shared.deleteChargingStation(id: id) }
            return
        }
        let _: GenericOkResponse = try await request(path: "/charging-stations/\(id)", method: "DELETE")
    }

    // MARK: - Saved Places (Home / Work)
    func fetchSavedPlaces() async throws -> [SavedPlaceItem] {
        if isDemoMode { return await MainActor.run { MockDataProvider.shared.savedPlaces } }
        return try await request(path: "/settings/saved-places")
    }

    func upsertSavedPlace(placeKey: String, payload: SavedPlacePayload) async throws -> SavedPlaceItem {
        if isDemoMode {
            return await MainActor.run { MockDataProvider.shared.upsertSavedPlace(placeKey: placeKey, payload: payload) }
        }
        return try await request(path: "/settings/saved-places/\(placeKey)", method: "PUT", body: payload)
    }

    func deleteSavedPlace(placeKey: String) async throws {
        if isDemoMode {
            await MainActor.run { MockDataProvider.shared.deleteSavedPlace(placeKey: placeKey) }
            return
        }
        let _: GenericOkResponse = try await request(path: "/settings/saved-places/\(placeKey)", method: "DELETE")
    }
}

private struct AnyEncodable: Encodable {
    private let encodeFn: (Encoder) throws -> Void

    init(_ value: Encodable) {
        self.encodeFn = value.encode
    }

    func encode(to encoder: Encoder) throws {
        try encodeFn(encoder)
    }
}
