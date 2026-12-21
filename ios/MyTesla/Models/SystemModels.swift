import Foundation

struct HealthResponse: Codable {
    let status: String
    let databaseConnected: Bool
    let teslamateTablesReady: Bool
    let latestPositionAt: String?
    let cityIndexSource: String
    let cityIndexCount: Int

    enum CodingKeys: String, CodingKey {
        case status
        case databaseConnected = "database_connected"
        case teslamateTablesReady = "teslamate_tables_ready"
        case latestPositionAt = "latest_position_at"
        case cityIndexSource = "city_index_source"
        case cityIndexCount = "city_index_count"
    }
}

struct CarItem: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let model: String?
    let trimBadging: String?
    let efficiencyKwhPerKm: Double
    let efficiencySource: String

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case model
        case trimBadging = "trim_badging"
        case efficiencyKwhPerKm = "efficiency_kwh_per_km"
        case efficiencySource = "efficiency_source"
    }
}

struct AddressCacheRequest: Codable {
    let latitude: Double
    let longitude: Double
    let shortName: String
    let fullAddress: String
    let source: String

    enum CodingKeys: String, CodingKey {
        case latitude
        case longitude
        case shortName = "short_name"
        case fullAddress = "full_address"
        case source
    }
}

struct GenericOkResponse: Codable {
    let ok: Bool
    let message: String
}
