import Foundation

struct LitCity: Codable, Identifiable, Equatable {
    var id: String { adcode.isEmpty ? name : adcode }
    let name: String
    let adcode: String
    /// Matches backend CityFeature.polygons: [polygon][ring][point][lon, lat] (WGS-84)
    let polygons: [[[[Double]]]]
}

struct FootprintResponse: Codable, Equatable {
    let year: Int?
    let litCityCount: Int
    let litCornerCount: Int
    let activeDays: Int
    let totalDistanceKm: Double
    let cities: [LitCity]

    enum CodingKeys: String, CodingKey {
        case year
        case litCityCount = "lit_city_count"
        case litCornerCount = "lit_corner_count"
        case activeDays = "active_days"
        case totalDistanceKm = "total_distance_km"
        case cities
    }
}

struct CategorySummaryItem: Codable, Identifiable, Equatable {
    var id: String { category }
    let category: String
    let label: String
    let count: Int
}

struct GeofencePayload: Codable, Equatable {
    let name: String
    let latitude: Double  // WGS-84 (converted from GCJ-02 before sending)
    let longitude: Double
    let radiusM: Int
    let freeMinutes: Int
    let unitMinutes: Int
    let ratePerUnit: Double
    let fixedFee: Double
    let capFee: Double
    let dailyFee: Double
    let monthlyFee: Double

    init(
        name: String,
        latitude: Double,
        longitude: Double,
        radiusM: Int,
        freeMinutes: Int,
        unitMinutes: Int,
        ratePerUnit: Double,
        fixedFee: Double,
        capFee: Double,
        dailyFee: Double = 0,
        monthlyFee: Double
    ) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusM = radiusM
        self.freeMinutes = freeMinutes
        self.unitMinutes = unitMinutes
        self.ratePerUnit = ratePerUnit
        self.fixedFee = fixedFee
        self.capFee = capFee
        self.dailyFee = dailyFee
        self.monthlyFee = monthlyFee
    }

    enum CodingKeys: String, CodingKey {
        case name
        case latitude
        case longitude
        case radiusM = "radius_m"
        case freeMinutes = "free_minutes"
        case unitMinutes = "unit_minutes"
        case ratePerUnit = "rate_per_unit"
        case fixedFee = "fixed_fee"
        case capFee = "cap_fee"
        case dailyFee = "daily_fee"
        case monthlyFee = "monthly_fee"
    }
}

struct GeofenceItem: Codable, Identifiable, Equatable, Hashable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
    let radiusM: Int
    let freeMinutes: Int
    let unitMinutes: Int
    let ratePerUnit: Double
    let fixedFee: Double
    let capFee: Double
    let dailyFee: Double
    let monthlyFee: Double
    let createdAt: String?
    let updatedAt: String?

    init(
        id: Int,
        name: String,
        latitude: Double,
        longitude: Double,
        radiusM: Int,
        freeMinutes: Int,
        unitMinutes: Int,
        ratePerUnit: Double,
        fixedFee: Double,
        capFee: Double,
        dailyFee: Double = 0,
        monthlyFee: Double,
        createdAt: String?,
        updatedAt: String?
    ) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusM = radiusM
        self.freeMinutes = freeMinutes
        self.unitMinutes = unitMinutes
        self.ratePerUnit = ratePerUnit
        self.fixedFee = fixedFee
        self.capFee = capFee
        self.dailyFee = dailyFee
        self.monthlyFee = monthlyFee
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        latitude = try c.decode(Double.self, forKey: .latitude)
        longitude = try c.decode(Double.self, forKey: .longitude)
        radiusM = try c.decode(Int.self, forKey: .radiusM)
        freeMinutes = try c.decode(Int.self, forKey: .freeMinutes)
        unitMinutes = try c.decode(Int.self, forKey: .unitMinutes)
        ratePerUnit = try c.decode(Double.self, forKey: .ratePerUnit)
        fixedFee = try c.decode(Double.self, forKey: .fixedFee)
        capFee = try c.decode(Double.self, forKey: .capFee)
        dailyFee = try c.decodeIfPresent(Double.self, forKey: .dailyFee) ?? 0
        monthlyFee = try c.decode(Double.self, forKey: .monthlyFee)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case latitude
        case longitude
        case radiusM = "radius_m"
        case freeMinutes = "free_minutes"
        case unitMinutes = "unit_minutes"
        case ratePerUnit = "rate_per_unit"
        case fixedFee = "fixed_fee"
        case capFee = "cap_fee"
        case dailyFee = "daily_fee"
        case monthlyFee = "monthly_fee"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var ruleSummary: String {
        if monthlyFee > 0 {
            return String(format: "包月 ¥%.0f/月", monthlyFee)
        }
        if dailyFee > 0 {
            if freeMinutes > 0 {
                return String(format: "免费%d分钟 · 按天 ¥%.0f/天", freeMinutes, dailyFee)
            }
            return String(format: "按天 ¥%.0f/天", dailyFee)
        }
        var parts: [String] = []
        if freeMinutes > 0 {
            parts.append("免费\(freeMinutes)分钟")
        }
        if ratePerUnit > 0 {
            let unitLabel = unitMinutes == 60 ? "小时" : "\(unitMinutes)分钟"
            parts.append(String(format: "¥%.1f/%@", ratePerUnit, unitLabel))
        }
        if fixedFee > 0 {
            parts.append(String(format: "起步¥%.0f", fixedFee))
        }
        if capFee > 0 {
            parts.append(String(format: "封顶¥%.0f", capFee))
        }
        return parts.isEmpty ? "免费停车" : parts.joined(separator: " · ")
    }
}

struct ChargingTariffSlot: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var startMin: Int // 0..1439
    var endMin: Int // 1..1440
    var energyPrice: Double
    var serviceFee: Double
    var label: String

    var unitPrice: Double {
        max(0, energyPrice + serviceFee)
    }

    enum CodingKeys: String, CodingKey {
        case startMin = "start_min"
        case endMin = "end_min"
        case energyPrice = "energy_price"
        case serviceFee = "service_fee"
        case label
    }

    init(
        id: UUID = UUID(),
        startMin: Int,
        endMin: Int,
        energyPrice: Double,
        serviceFee: Double = 0,
        label: String = ""
    ) {
        self.id = id
        self.startMin = startMin
        self.endMin = endMin
        self.energyPrice = energyPrice
        self.serviceFee = serviceFee
        self.label = label
    }

    static func formatMinutes(_ minutes: Int) -> String {
        let clamped = max(0, min(1440, minutes))
        if clamped == 1440 { return "24:00" }
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }
}

struct ChargingStationRulePayload: Codable, Equatable {
    let name: String
    let latitude: Double // WGS-84
    let longitude: Double
    let radiusM: Int
    let slots: [ChargingTariffSlot]
    let recalculateHistory: Bool

    enum CodingKeys: String, CodingKey {
        case name
        case latitude
        case longitude
        case radiusM = "radius_m"
        case slots
        case recalculateHistory = "recalculate_history"
    }
}

struct ChargingStationRule: Codable, Identifiable, Equatable, Hashable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
    let radiusM: Int
    let slots: [ChargingTariffSlot]
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case latitude
        case longitude
        case radiusM = "radius_m"
        case slots
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var priceRangeSummary: String {
        let prices = slots.map(\.unitPrice)
        guard let lo = prices.min(), let hi = prices.max() else { return "未配置时段" }
        if abs(hi - lo) < 0.005 {
            return String(format: "统一 ¥%.2f/度", lo)
        }
        return String(format: "¥%.2f ~ ¥%.2f/度", lo, hi)
    }
}

struct SavedPlacePayload: Codable, Equatable {
    let name: String?
    let address: String
    let latitude: Double // WGS-84
    let longitude: Double
    let radiusM: Int

    enum CodingKeys: String, CodingKey {
        case name
        case address
        case latitude
        case longitude
        case radiusM = "radius_m"
    }
}

struct SavedPlaceItem: Codable, Identifiable, Equatable, Hashable {
    var id: String { placeKey }
    let placeKey: String // "home" | "work"
    let name: String
    let address: String
    let latitude: Double // WGS-84
    let longitude: Double
    let radiusM: Int
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case placeKey = "place_key"
        case name
        case address
        case latitude
        case longitude
        case radiusM = "radius_m"
        case updatedAt = "updated_at"
    }
}
