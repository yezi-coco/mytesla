import Foundation

struct CoordPoint: Codable, Equatable {
    let lat: Double
    let lon: Double
    let speed: Double?

    init(lat: Double, lon: Double, speed: Double? = nil) {
        self.lat = lat
        self.lon = lon
        self.speed = speed
    }
}

struct RecentChargeSummary: Codable, Equatable {
    let chargeId: Int
    let startDate: String
    let endDate: String?
    let isOngoing: Bool
    let durationMin: Double
    let startSoc: Int?
    let endSoc: Int?
    let startRangeKm: Int?
    let endRangeKm: Int?
    let maxPowerKw: Int?
    let energyAddedKwh: Double
    let address: String
    let lat: Double?
    let lon: Double?
    let needsGeocode: Bool?
    let powerPoints: [Double]

    init(
        chargeId: Int,
        startDate: String,
        endDate: String?,
        isOngoing: Bool,
        durationMin: Double,
        startSoc: Int?,
        endSoc: Int?,
        startRangeKm: Int?,
        endRangeKm: Int?,
        maxPowerKw: Int?,
        energyAddedKwh: Double,
        address: String,
        lat: Double? = nil,
        lon: Double? = nil,
        needsGeocode: Bool? = nil,
        powerPoints: [Double]
    ) {
        self.chargeId = chargeId
        self.startDate = startDate
        self.endDate = endDate
        self.isOngoing = isOngoing
        self.durationMin = durationMin
        self.startSoc = startSoc
        self.endSoc = endSoc
        self.startRangeKm = startRangeKm
        self.endRangeKm = endRangeKm
        self.maxPowerKw = maxPowerKw
        self.energyAddedKwh = energyAddedKwh
        self.address = address
        self.lat = lat
        self.lon = lon
        self.needsGeocode = needsGeocode
        self.powerPoints = powerPoints
    }

    enum CodingKeys: String, CodingKey {
        case chargeId = "charge_id"
        case startDate = "start_date"
        case endDate = "end_date"
        case isOngoing = "is_ongoing"
        case durationMin = "duration_min"
        case startSoc = "start_soc"
        case endSoc = "end_soc"
        case startRangeKm = "start_range_km"
        case endRangeKm = "end_range_km"
        case maxPowerKw = "max_power_kw"
        case energyAddedKwh = "energy_added_kwh"
        case address
        case lat
        case lon
        case needsGeocode = "needs_geocode"
        case powerPoints = "power_points"
    }
}

struct SlowChargeReminder: Codable, Equatable {
    let shouldRemind: Bool
    let thresholdDays: Int
    let daysSinceLastAc: Int?
    let lastAcChargeDate: String?
    let hasAcHistory: Bool

    enum CodingKeys: String, CodingKey {
        case shouldRemind = "should_remind"
        case thresholdDays = "threshold_days"
        case daysSinceLastAc = "days_since_last_ac"
        case lastAcChargeDate = "last_ac_charge_date"
        case hasAcHistory = "has_ac_history"
    }
}

struct RecentDriveResponse: Codable {
    let drive: RecentDriveSummary?
    let charge: RecentChargeSummary?
    let slowChargeReminder: SlowChargeReminder?

    init(drive: RecentDriveSummary?, charge: RecentChargeSummary?, slowChargeReminder: SlowChargeReminder? = nil) {
        self.drive = drive
        self.charge = charge
        self.slowChargeReminder = slowChargeReminder
    }

    enum CodingKeys: String, CodingKey {
        case drive
        case charge
        case slowChargeReminder = "slow_charge_reminder"
    }
}

struct RecentDriveSummary: Codable, Equatable {
    let driveId: Int
    let startDate: String
    let endDate: String
    let durationMin: Double
    let distanceKm: Double
    let efficiencyWhKm: Int?
    let efficiencyKwh100km: Double?
    let startAddress: String
    let endAddress: String
    let startLat: Double?
    let startLon: Double?
    let endLat: Double?
    let endLon: Double?
    let needsGeocode: Bool
    let routePoints: [CoordPoint]

    var displayEfficiencyKwh100km: Double? {
        efficiencyKwh100km ?? efficiencyWhKm.map { Double($0) / 10.0 }
    }

    enum CodingKeys: String, CodingKey {
        case driveId = "drive_id"
        case startDate = "start_date"
        case endDate = "end_date"
        case durationMin = "duration_min"
        case distanceKm = "distance_km"
        case efficiencyWhKm = "efficiency_wh_km"
        case efficiencyKwh100km = "efficiency_kwh_100km"
        case startAddress = "start_address"
        case endAddress = "end_address"
        case startLat = "start_lat"
        case startLon = "start_lon"
        case endLat = "end_lat"
        case endLon = "end_lon"
        case needsGeocode = "needs_geocode"
        case routePoints = "route_points"
    }
}

struct TimelineResponse: Codable {
    let page: Int
    let pageSize: Int
    let total: Int
    let hasMore: Bool
    let items: [TimelineItem]

    enum CodingKeys: String, CodingKey {
        case page
        case pageSize = "page_size"
        case total
        case hasMore = "has_more"
        case items
    }
}

struct TimelineItem: Codable, Identifiable, Equatable {
    let type: String // "drive" | "parking" | "charge"
    let rawId: String
    /// Guaranteed unique SwiftUI identity even against older backends without prefixed IDs.
    var id: String { rawId.hasPrefix("\(type)_") ? rawId : "\(type)_\(rawId)" }
    let startDate: String
    let endDate: String?
    let durationMin: Double
    let isOngoing: Bool?
    let needsGeocode: Bool?

    // Drive fields
    let driveId: Int?
    let distanceKm: Double?
    let efficiencyWhKm: Int?
    let efficiencyKwh100km: Double?
    let startAddress: String?

    var displayEfficiencyKwh100km: Double? {
        efficiencyKwh100km ?? efficiencyWhKm.map { Double($0) / 10.0 }
    }
    let endAddress: String?
    let startLat: Double?
    let startLon: Double?
    let endLat: Double?
    let endLon: Double?
    var category: String?

    // Shared parking/charge fields
    let address: String?
    let lat: Double?
    let lon: Double?
    let socDelta: Int?

    // Parking fields
    let parkingKey: String?
    let rangeLossKm: Double?
    let energyLossKwh: Double?
    var feeAmount: Double?
    var feeStatus: String? // manual | monthly | geofence_ongoing | geofence_settled | free_short | pending
    var isManualFee: Bool?
    let geofenceId: Int?
    let geofenceName: String?
    let monthlyFee: Double?

    // Charge fields
    let chargeId: Int?
    let energyAddedKwh: Double?
    let rangeAddedKm: Int?
    var cost: Double?
    var parkingFee: Double?
    var isManualCost: Bool?
    var stationRuleId: Int?
    var matchedStationRuleId: Int?

    enum CodingKeys: String, CodingKey {
        case type
        case rawId = "id"
        case startDate = "start_date"
        case endDate = "end_date"
        case durationMin = "duration_min"
        case isOngoing = "is_ongoing"
        case needsGeocode = "needs_geocode"
        case driveId = "drive_id"
        case distanceKm = "distance_km"
        case efficiencyWhKm = "efficiency_wh_km"
        case efficiencyKwh100km = "efficiency_kwh_100km"
        case startAddress = "start_address"
        case endAddress = "end_address"
        case startLat = "start_lat"
        case startLon = "start_lon"
        case endLat = "end_lat"
        case endLon = "end_lon"
        case category
        case address
        case lat
        case lon
        case socDelta = "soc_delta"
        case parkingKey = "parking_key"
        case rangeLossKm = "range_loss_km"
        case energyLossKwh = "energy_loss_kwh"
        case feeAmount = "fee_amount"
        case feeStatus = "fee_status"
        case isManualFee = "is_manual_fee"
        case geofenceId = "geofence_id"
        case geofenceName = "geofence_name"
        case monthlyFee = "monthly_fee"
        case chargeId = "charge_id"
        case energyAddedKwh = "energy_added_kwh"
        case rangeAddedKm = "range_added_km"
        case cost
        case parkingFee = "parking_fee"
        case isManualCost = "is_manual_cost"
        case stationRuleId = "station_rule_id"
        case matchedStationRuleId = "matched_station_rule_id"
    }

    init(
        type: String,
        id: String,
        startDate: String,
        endDate: String?,
        durationMin: Double,
        isOngoing: Bool?,
        needsGeocode: Bool?,
        driveId: Int?,
        distanceKm: Double?,
        efficiencyWhKm: Int?,
        efficiencyKwh100km: Double? = nil,
        startAddress: String?,
        endAddress: String?,
        startLat: Double?,
        startLon: Double?,
        endLat: Double?,
        endLon: Double?,
        category: String?,
        address: String?,
        lat: Double?,
        lon: Double?,
        socDelta: Int?,
        parkingKey: String?,
        rangeLossKm: Double?,
        energyLossKwh: Double?,
        feeAmount: Double?,
        feeStatus: String? = nil,
        isManualFee: Bool?,
        geofenceId: Int?,
        geofenceName: String? = nil,
        monthlyFee: Double? = nil,
        chargeId: Int?,
        energyAddedKwh: Double?,
        rangeAddedKm: Int?,
        cost: Double?,
        parkingFee: Double? = nil,
        isManualCost: Bool? = nil,
        stationRuleId: Int? = nil,
        matchedStationRuleId: Int? = nil
    ) {
        self.type = type
        self.rawId = id
        self.startDate = startDate
        self.endDate = endDate
        self.durationMin = durationMin
        self.isOngoing = isOngoing
        self.needsGeocode = needsGeocode
        self.driveId = driveId
        self.distanceKm = distanceKm
        self.efficiencyWhKm = efficiencyWhKm
        self.efficiencyKwh100km = efficiencyKwh100km
        self.startAddress = startAddress
        self.endAddress = endAddress
        self.startLat = startLat
        self.startLon = startLon
        self.endLat = endLat
        self.endLon = endLon
        self.category = category
        self.address = address
        self.lat = lat
        self.lon = lon
        self.socDelta = socDelta
        self.parkingKey = parkingKey
        self.rangeLossKm = rangeLossKm
        self.energyLossKwh = energyLossKwh
        self.feeAmount = feeAmount
        self.feeStatus = feeStatus
        self.isManualFee = isManualFee
        self.geofenceId = geofenceId
        self.geofenceName = geofenceName
        self.monthlyFee = monthlyFee
        self.chargeId = chargeId
        self.energyAddedKwh = energyAddedKwh
        self.rangeAddedKm = rangeAddedKm
        self.cost = cost
        self.parkingFee = parkingFee
        self.isManualCost = isManualCost
        self.stationRuleId = stationRuleId
        self.matchedStationRuleId = matchedStationRuleId
    }
}

struct DayRecordsResponse: Codable {
    let date: String
    let totalDistanceKm: Double
    let items: [TimelineItem]

    enum CodingKeys: String, CodingKey {
        case date
        case totalDistanceKm = "total_distance_km"
        case items
    }
}

struct RecentParkingsResponse: Codable {
    let items: [TimelineItem]
}

struct BatchTagRequest: Codable {
    let driveIds: [Int]
    let category: String?

    enum CodingKeys: String, CodingKey {
        case driveIds = "drive_ids"
        case category
    }
}

struct FeeUpdateRequest: Codable {
    let feeAmount: Double

    enum CodingKeys: String, CodingKey {
        case feeAmount = "fee_amount"
    }
}

struct ChargeCostUpdateRequest: Codable {
    let cost: Double
}

struct ChargeParkingFeeUpdateRequest: Codable {
    let parkingFee: Double

    enum CodingKeys: String, CodingKey {
        case parkingFee = "parking_fee"
    }
}
