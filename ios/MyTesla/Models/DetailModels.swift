import Foundation

struct SpeedDistribution: Codable, Equatable {
    let s0_20: Int
    let s20_40: Int
    let s40_80: Int
    let s80Plus: Int

    enum CodingKeys: String, CodingKey {
        case s0_20 = "s0_20"
        case s20_40 = "s20_40"
        case s40_80 = "s40_80"
        case s80Plus = "s80_plus"
    }
}

struct DriveSeriesPoint: Codable, Identifiable, Equatable {
    var id: Int { t }
    let t: Int
    let ts: String?
    let v: Double
}

struct DriveSeries: Codable, Equatable {
    let speed: [DriveSeriesPoint]
    let power: [DriveSeriesPoint]
    let elevation: [DriveSeriesPoint]
    let battery: [DriveSeriesPoint]
}

struct RoutePoint: Codable, Equatable {
    let lat: Double
    let lon: Double
    let speed: Double
}

struct DriveDetail: Codable {
    let driveId: Int
    let carName: String
    let carModel: String?
    let carTrim: String?
    let startDate: String
    let endDate: String?
    let durationMin: Double
    let distanceKm: Double
    var category: String?
    let startAddress: String
    let startFullAddress: String?
    let endAddress: String
    let endFullAddress: String?
    let startLat: Double?
    let startLon: Double?
    let endLat: Double?
    let endLon: Double?
    let needsGeocode: Bool?
    let startBatteryLevel: Int?
    let endBatteryLevel: Int?
    let startRangeKm: Double?
    let endRangeKm: Double?
    let rangeUsedKm: Double?
    let outsideTempAvg: Double?
    let insideTempAvg: Double?
    let efficiencySource: String?
    let avgElectricityPrice: Double?

    // Analytics fields
    let energyConsumedKwh: Double
    let avgEfficiencyWhKm: Int?
    let avgEfficiencyKwh100km: Double?
    let rangeAchievementPct: Int?

    var displayAvgEfficiencyKwh100km: Double? {
        avgEfficiencyKwh100km ?? avgEfficiencyWhKm.map { Double($0) / 10.0 }
    }
    let regenKwh: Double
    let driveCost: Double?
    let avgSpeedKmh: Double
    let maxSpeedKmh: Int
    let maxPowerKw: Int
    let maxRegenKw: Int
    let speedDistribution: SpeedDistribution
    let congestionMin: Int
    let harshBrakeCount: Int
    let elevationGainM: Int?
    let elevationLossM: Int?
    let elevationMinM: Int?
    let elevationMaxM: Int?
    let hasElevation: Bool
    let series: DriveSeries
    let routePoints: [RoutePoint]

    enum CodingKeys: String, CodingKey {
        case driveId = "drive_id"
        case carName = "car_name"
        case carModel = "car_model"
        case carTrim = "car_trim"
        case startDate = "start_date"
        case endDate = "end_date"
        case durationMin = "duration_min"
        case distanceKm = "distance_km"
        case category
        case startAddress = "start_address"
        case startFullAddress = "start_full_address"
        case endAddress = "end_address"
        case endFullAddress = "end_full_address"
        case startLat = "start_lat"
        case startLon = "start_lon"
        case endLat = "end_lat"
        case endLon = "end_lon"
        case needsGeocode = "needs_geocode"
        case startBatteryLevel = "start_battery_level"
        case endBatteryLevel = "end_battery_level"
        case startRangeKm = "start_range_km"
        case endRangeKm = "end_range_km"
        case rangeUsedKm = "range_used_km"
        case outsideTempAvg = "outside_temp_avg"
        case insideTempAvg = "inside_temp_avg"
        case efficiencySource = "efficiency_source"
        case avgElectricityPrice = "avg_electricity_price"
        case energyConsumedKwh = "energy_consumed_kwh"
        case avgEfficiencyWhKm = "avg_efficiency_wh_km"
        case avgEfficiencyKwh100km = "avg_efficiency_kwh_100km"
        case rangeAchievementPct = "range_achievement_pct"
        case regenKwh = "regen_kwh"
        case driveCost = "drive_cost"
        case avgSpeedKmh = "avg_speed_kmh"
        case maxSpeedKmh = "max_speed_kmh"
        case maxPowerKw = "max_power_kw"
        case maxRegenKw = "max_regen_kw"
        case speedDistribution = "speed_distribution"
        case congestionMin = "congestion_min"
        case harshBrakeCount = "harsh_brake_count"
        case elevationGainM = "elevation_gain_m"
        case elevationLossM = "elevation_loss_m"
        case elevationMinM = "elevation_min_m"
        case elevationMaxM = "elevation_max_m"
        case hasElevation = "has_elevation"
        case series
        case routePoints = "route_points"
    }
}

struct SleepSegment: Codable, Identifiable, Equatable {
    var id: String { "\(lane)_\(startRatio)_\(endRatio)" }
    let lane: String // "wake" | "asleep" | "offline"
    let startRatio: Double
    let endRatio: Double
    let startIso: String
    let endIso: String

    enum CodingKeys: String, CodingKey {
        case lane
        case startRatio = "start_ratio"
        case endRatio = "end_ratio"
        case startIso = "start_iso"
        case endIso = "end_iso"
    }
}

struct SleepGantt: Codable, Equatable {
    let sleepRatePct: Int
    let offlineRatePct: Int
    let timeToSleepMin: Int?
    let wakeCount: Int
    let wakePattern: String
    let segments: [SleepSegment]

    enum CodingKeys: String, CodingKey {
        case sleepRatePct = "sleep_rate_pct"
        case offlineRatePct = "offline_rate_pct"
        case timeToSleepMin = "time_to_sleep_min"
        case wakeCount = "wake_count"
        case wakePattern = "wake_pattern"
        case segments
    }
}

struct ParkingDetail: Codable {
    let parkingKey: String
    let carId: Int
    let startDate: String
    let endDate: String?
    let isOngoing: Bool
    let durationMin: Double
    let address: String
    let fullAddress: String?
    let lat: Double?
    let lon: Double?
    let needsGeocode: Bool?
    var feeAmount: Double
    var feeStatus: String?
    var isManualFee: Bool
    let geofenceId: Int?
    let geofenceName: String?
    let monthlyFee: Double?
    let rangeLossKm: Double?
    let socLossPct: Int?
    let tempStartC: Double?
    let tempEndC: Double?
    let climateMinutes: Int
    let sleepGantt: SleepGantt

    enum CodingKeys: String, CodingKey {
        case parkingKey = "parking_key"
        case carId = "car_id"
        case startDate = "start_date"
        case endDate = "end_date"
        case isOngoing = "is_ongoing"
        case durationMin = "duration_min"
        case address
        case fullAddress = "full_address"
        case lat
        case lon
        case needsGeocode = "needs_geocode"
        case feeAmount = "fee_amount"
        case feeStatus = "fee_status"
        case isManualFee = "is_manual_fee"
        case geofenceId = "geofence_id"
        case geofenceName = "geofence_name"
        case monthlyFee = "monthly_fee"
        case rangeLossKm = "range_loss_km"
        case socLossPct = "soc_loss_pct"
        case tempStartC = "temp_start_c"
        case tempEndC = "temp_end_c"
        case climateMinutes = "climate_minutes"
        case sleepGantt = "sleep_gantt"
    }
}

struct ChargeSeriesPoint: Codable, Identifiable, Equatable {
    var id: String { ts }
    let t: Int?
    let ts: String
    let v: Double
}

struct ChargeHeaterSegment: Codable, Identifiable, Equatable {
    var id: String { "\(startRatio)_\(endRatio)" }
    let startRatio: Double
    let endRatio: Double
    let startIso: String
    let endIso: String

    enum CodingKeys: String, CodingKey {
        case startRatio = "start_ratio"
        case endRatio = "end_ratio"
        case startIso = "start_iso"
        case endIso = "end_iso"
    }
}

struct ChargeSeries: Codable, Equatable {
    let power: [ChargeSeriesPoint]
    let battery: [ChargeSeriesPoint]
}

struct ChargeDetail: Codable {
    let chargeId: Int
    let startDate: String
    let endDate: String?
    let isOngoing: Bool?
    let durationMin: Double
    let chargeType: String
    let address: String
    let fullAddress: String?
    let lat: Double?
    let lon: Double?
    let needsGeocode: Bool?
    let outsideTempAvg: Double?
    let startBatteryLevel: Int?
    let endBatteryLevel: Int?
    let socDelta: Int?
    let startRangeKm: Double?
    let endRangeKm: Double?
    let rangeAddedKm: Int?
    let energyAddedKwh: Double
    let energyUsedKwh: Double?
    let efficiencyPct: Double?
    var cost: Double?
    var parkingFee: Double?
    var isManualCost: Bool?
    var stationRuleId: Int?
    var matchedStationRuleId: Int?
    var avgPrice: Double?
    let avgPowerKw: Double?
    let maxPowerKw: Double?
    let avgVoltageV: Int?
    let avgCurrentA: Int?
    let batteryHeaterMin: Double?
    let heaterSegments: [ChargeHeaterSegment]?
    let batteryBarPowers: [Double?]?
    let series: ChargeSeries

    enum CodingKeys: String, CodingKey {
        case chargeId = "charge_id"
        case startDate = "start_date"
        case endDate = "end_date"
        case isOngoing = "is_ongoing"
        case durationMin = "duration_min"
        case chargeType = "charge_type"
        case address
        case fullAddress = "full_address"
        case lat
        case lon
        case needsGeocode = "needs_geocode"
        case outsideTempAvg = "outside_temp_avg"
        case startBatteryLevel = "start_battery_level"
        case endBatteryLevel = "end_battery_level"
        case socDelta = "soc_delta"
        case startRangeKm = "start_range_km"
        case endRangeKm = "end_range_km"
        case rangeAddedKm = "range_added_km"
        case energyAddedKwh = "energy_added_kwh"
        case energyUsedKwh = "energy_used_kwh"
        case efficiencyPct = "efficiency_pct"
        case cost
        case parkingFee = "parking_fee"
        case isManualCost = "is_manual_cost"
        case stationRuleId = "station_rule_id"
        case matchedStationRuleId = "matched_station_rule_id"
        case avgPrice = "avg_price"
        case avgPowerKw = "avg_power_kw"
        case maxPowerKw = "max_power_kw"
        case avgVoltageV = "avg_voltage_v"
        case avgCurrentA = "avg_current_a"
        case batteryHeaterMin = "battery_heater_min"
        case heaterSegments = "heater_segments"
        case batteryBarPowers = "battery_bar_powers"
        case series
    }
}
