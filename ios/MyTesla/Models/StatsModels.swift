import Foundation

struct CategoryBreakdownItem: Codable, Identifiable, Equatable {
    var id: String { category }
    let category: String
    let label: String
    let distanceKm: Double
    let trips: Int
    let pct: Int

    enum CodingKeys: String, CodingKey {
        case category
        case label
        case distanceKm = "distance_km"
        case trips
        case pct
    }
}

struct StatsOverview: Codable, Equatable {
    let distanceKm: Double
    let efficiencyWhKm: Int?
    let efficiencyKwh100km: Double?
    let tripCount: Int
    let durationHours: Double
    let estimatedCost: Double?
    let categoryBreakdown: [CategoryBreakdownItem]?

    var displayEfficiencyKwh100km: Double? {
        efficiencyKwh100km ?? efficiencyWhKm.map { Double($0) / 10.0 }
    }

    enum CodingKeys: String, CodingKey {
        case distanceKm = "distance_km"
        case efficiencyWhKm = "efficiency_wh_km"
        case efficiencyKwh100km = "efficiency_kwh_100km"
        case tripCount = "trip_count"
        case durationHours = "duration_hours"
        case estimatedCost = "estimated_cost"
        case categoryBreakdown = "category_breakdown"
    }
}

struct StatsUsageAndEfficiency: Codable, Equatable {
    let rangeAchievementPct: Int?
    let avgSpeedKmh: Double?
    let totalEnergyKwh: Double?
    let maxSpeedKmh: Int?
    let avgTripDistanceKm: Double?
    let elevationClimbM: Int?
    let outsideTempAvg: Double?
    let regenKwhPer100km: Double
    let harshBrakePer100km: Double?
    let parkingRangeLossKm: Double
    let dailyParkingLossKm: Double?

    enum CodingKeys: String, CodingKey {
        case rangeAchievementPct = "range_achievement_pct"
        case avgSpeedKmh = "avg_speed_kmh"
        case totalEnergyKwh = "total_energy_kwh"
        case maxSpeedKmh = "max_speed_kmh"
        case avgTripDistanceKm = "avg_trip_distance_km"
        case elevationClimbM = "elevation_climb_m"
        case outsideTempAvg = "outside_temp_avg"
        case regenKwhPer100km = "regen_kwh_per_100km"
        case harshBrakePer100km = "harsh_brake_per_100km"
        case parkingRangeLossKm = "parking_range_loss_km"
        case dailyParkingLossKm = "daily_parking_loss_km"
    }
}

struct StatsCostAndCharging: Codable, Equatable {
    let chargingCost: Double?
    let avgPrice: Double?
    let chargeCount: Int?
    let chargeEnergyKwh: Double?
    let chargeDurationMin: Double?
    let dcChargeCount: Int?
    let acChargeCount: Int?
    let dcChargePct: Int?
    let parkingFee: Double?
    let costPer100km: Double?
    let costPerKm: Double?

    enum CodingKeys: String, CodingKey {
        case chargingCost = "charging_cost"
        case avgPrice = "avg_price"
        case chargeCount = "charge_count"
        case chargeEnergyKwh = "charge_energy_kwh"
        case chargeDurationMin = "charge_duration_min"
        case dcChargeCount = "dc_charge_count"
        case acChargeCount = "ac_charge_count"
        case dcChargePct = "dc_charge_pct"
        case parkingFee = "parking_fee"
        case costPer100km = "cost_per_100km"
        case costPerKm = "cost_per_km"
    }
}

struct StatsSummaryResponse: Codable, Equatable {
    let period: String
    let overview: StatsOverview
    let usageAndEfficiency: StatsUsageAndEfficiency
    let costAndCharging: StatsCostAndCharging

    enum CodingKeys: String, CodingKey {
        case period
        case overview
        case usageAndEfficiency = "usage_and_efficiency"
        case costAndCharging = "cost_and_charging"
    }
}

struct CalendarDayItem: Codable, Identifiable, Equatable {
    var id: String { date }
    let date: String // YYYY-MM-DD
    let distanceKm: Double
    let trips: Int

    enum CodingKeys: String, CodingKey {
        case date
        case distanceKm = "distance_km"
        case trips
    }
}

struct CalendarMonthResponse: Codable, Equatable {
    let mode: String
    let year: Int
    let month: Int
    let totalDistanceKm: Double
    let avgDailyDistanceKm: Double
    let efficiencyWhKm: Int?
    let efficiencyKwh100km: Double?
    let tripCount: Int
    let days: [CalendarDayItem]

    var displayEfficiencyKwh100km: Double? {
        efficiencyKwh100km ?? efficiencyWhKm.map { Double($0) / 10.0 }
    }

    enum CodingKeys: String, CodingKey {
        case mode
        case year
        case month
        case totalDistanceKm = "total_distance_km"
        case avgDailyDistanceKm = "avg_daily_distance_km"
        case efficiencyWhKm = "efficiency_wh_km"
        case efficiencyKwh100km = "efficiency_kwh_100km"
        case tripCount = "trip_count"
        case days
    }
}

struct CalendarMonthSummaryItem: Codable, Identifiable, Equatable {
    var id: Int { month }
    let month: Int
    let distanceKm: Double
    let trips: Int

    enum CodingKeys: String, CodingKey {
        case month
        case distanceKm = "distance_km"
        case trips
    }
}

struct CalendarYearResponse: Codable, Equatable {
    let mode: String
    let year: Int
    let totalDistanceKm: Double
    let efficiencyWhKm: Int?
    let efficiencyKwh100km: Double?
    let tripCount: Int
    let months: [CalendarMonthSummaryItem]

    var displayEfficiencyKwh100km: Double? {
        efficiencyKwh100km ?? efficiencyWhKm.map { Double($0) / 10.0 }
    }

    enum CodingKeys: String, CodingKey {
        case mode
        case year
        case totalDistanceKm = "total_distance_km"
        case efficiencyWhKm = "efficiency_wh_km"
        case efficiencyKwh100km = "efficiency_kwh_100km"
        case tripCount = "trip_count"
        case months
    }
}
