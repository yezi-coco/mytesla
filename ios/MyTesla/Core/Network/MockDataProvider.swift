import Foundation

/// Thread-safe in-memory anonymized Shanghai public-landmark dataset,
/// enabling full interactive testing of every screen & mutation before backend deployment.
@MainActor
final class MockDataProvider {
    static let shared = MockDataProvider()

    private let now = Date()
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    var cars: [CarItem] = [
        CarItem(id: 1, name: "MyTesla Model Y", model: "Y", trimBadging: "RWD", efficiencyKwhPerKm: 0.135, efficiencySource: "default")
    ]

    var timelineItems: [TimelineItem] = []
    var geofences: [GeofenceItem] = []
    var chargingStations: [ChargingStationRule] = []
    var savedPlaces: [SavedPlaceItem] = []
    private var nextGeofenceId: Int = 3
    private var nextStationId: Int = 1

    private init() {
        seedData()
    }

    private func dateAgo(days: Int = 0, hour: Int, minute: Int) -> Date {
        let cal = Calendar.current
        let base = cal.date(byAdding: .day, value: -days, to: now) ?? now
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: base) ?? base
    }

    private func seedData() {
        let d0End = dateAgo(days: 0, hour: 18, minute: 21)
        let d0Start = dateAgo(days: 0, hour: 17, minute: 30)
        let p0Start = dateAgo(days: 0, hour: 8, minute: 42)
        let d1Start = dateAgo(days: 0, hour: 7, minute: 55)
        let d1End = dateAgo(days: 0, hour: 8, minute: 42)

        let cStart = dateAgo(days: 1, hour: 21, minute: 10)
        let cEnd = dateAgo(days: 1, hour: 21, minute: 58)

        let d2Start = dateAgo(days: 1, hour: 17, minute: 20)
        let d2End = dateAgo(days: 1, hour: 18, minute: 12)
        let p1Start = dateAgo(days: 1, hour: 8, minute: 50)
        let d3Start = dateAgo(days: 1, hour: 8, minute: 0)
        let d3End = dateAgo(days: 1, hour: 8, minute: 50)

        let pOngoingKey = "1_\(Int(d0End.timeIntervalSince1970))"
        let p0Key = "1_\(Int(d1End.timeIntervalSince1970))"
        let p1Key = "1_\(Int(d3End.timeIntervalSince1970))"

        timelineItems = [
            // Ongoing parking at home (monthly geofence)
            TimelineItem(
                type: "parking", id: pOngoingKey,
                startDate: iso.string(from: d0End), endDate: nil,
                durationMin: 140, isOngoing: true, needsGeocode: false,
                driveId: nil, distanceKm: nil, efficiencyWhKm: nil,
                startAddress: nil, endAddress: nil, startLat: nil, startLon: nil, endLat: nil, endLon: nil, category: nil,
                address: "家", lat: 31.2156, lon: 121.5533, socDelta: nil,
                parkingKey: pOngoingKey, rangeLossKm: nil, energyLossKwh: nil, feeAmount: 0, feeStatus: "monthly", isManualFee: false, geofenceId: 1, geofenceName: "家", monthlyFee: 300,
                chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
            ),
            // Drive sample: 陆家嘴金融城 -> 世纪公园, 33.0km, 51min, 155Wh/km, -9%
            TimelineItem(
                type: "drive", id: "101",
                startDate: iso.string(from: d0Start), endDate: iso.string(from: d0End),
                durationMin: 51, isOngoing: false, needsGeocode: false,
                driveId: 101, distanceKm: 33.0, efficiencyWhKm: 155,
                startAddress: "公司", endAddress: "家",
                startLat: 31.2397, startLon: 121.4998, endLat: 31.2156, endLon: 121.5533, category: "commute",
                address: nil, lat: nil, lon: nil, socDelta: -9,
                parkingKey: nil, rangeLossKm: nil, energyLossKwh: nil, feeAmount: nil, isManualFee: nil, geofenceId: nil,
                chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
            ),
            // Parking at work
            TimelineItem(
                type: "parking", id: p0Key,
                startDate: iso.string(from: p0Start), endDate: iso.string(from: d0Start),
                durationMin: 528, isOngoing: false, needsGeocode: false,
                driveId: nil, distanceKm: nil, efficiencyWhKm: nil,
                startAddress: nil, endAddress: nil, startLat: nil, startLon: nil, endLat: nil, endLon: nil, category: nil,
                address: "张江科技园", lat: 31.2397, lon: 121.4998, socDelta: -1,
                parkingKey: p0Key, rangeLossKm: 4.2, energyLossKwh: 0.57, feeAmount: 0, isManualFee: false, geofenceId: 2,
                chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
            ),
            // Morning commute
            TimelineItem(
                type: "drive", id: "102",
                startDate: iso.string(from: d1Start), endDate: iso.string(from: d1End),
                durationMin: 47, isOngoing: false, needsGeocode: false,
                driveId: 102, distanceKm: 32.8, efficiencyWhKm: 168,
                startAddress: "世纪公园", endAddress: "平江路, 苏州市",
                startLat: 31.2156, startLon: 121.5533, endLat: 31.2397, endLon: 121.4998, category: "commute",
                address: nil, lat: nil, lon: nil, socDelta: -10,
                parkingKey: nil, rangeLossKm: nil, energyLossKwh: nil, feeAmount: nil, isManualFee: nil, geofenceId: nil,
                chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
            ),
            // Sample charging record
            TimelineItem(
                type: "charge", id: "201",
                startDate: iso.string(from: cStart), endDate: iso.string(from: cEnd),
                durationMin: 48, isOngoing: false, needsGeocode: false,
                driveId: nil, distanceKm: nil, efficiencyWhKm: nil,
                startAddress: nil, endAddress: nil, startLat: nil, startLon: nil, endLat: nil, endLon: nil, category: nil,
                address: "陆家嘴超级充电站, 上海市", lat: 31.2360, lon: 121.5030, socDelta: 54,
                parkingKey: nil, rangeLossKm: nil, energyLossKwh: nil, feeAmount: nil, isManualFee: nil, geofenceId: nil,
                chargeId: 201, energyAddedKwh: 42.6, rangeAddedKm: 286, cost: 25.56
            ),
            // Yesterday evening
            TimelineItem(
                type: "drive", id: "103",
                startDate: iso.string(from: d2Start), endDate: iso.string(from: d2End),
                durationMin: 52, isOngoing: false, needsGeocode: false,
                driveId: 103, distanceKm: 33.4, efficiencyWhKm: 161,
                startAddress: "陆家嘴金融城, 上海市", endAddress: "世纪公园, 上海市",
                startLat: 31.2397, startLon: 121.4998, endLat: 31.2156, endLon: 121.5533, category: "personal",
                address: nil, lat: nil, lon: nil, socDelta: -9,
                parkingKey: nil, rangeLossKm: nil, energyLossKwh: nil, feeAmount: nil, isManualFee: nil, geofenceId: nil,
                chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
            ),
            // Yesterday work parking with manual fee
            TimelineItem(
                type: "parking", id: p1Key,
                startDate: iso.string(from: p1Start), endDate: iso.string(from: d2Start),
                durationMin: 510, isOngoing: false, needsGeocode: false,
                driveId: nil, distanceKm: nil, efficiencyWhKm: nil,
                startAddress: nil, endAddress: nil, startLat: nil, startLon: nil, endLat: nil, endLon: nil, category: nil,
                address: "人民广场地下车库, 上海市", lat: 31.2304, lon: 121.4737, socDelta: -1,
                parkingKey: p1Key, rangeLossKm: 3.1, energyLossKwh: 0.42, feeAmount: 15.0, isManualFee: true, geofenceId: nil,
                chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
            ),
            // Yesterday morning
            TimelineItem(
                type: "drive", id: "104",
                startDate: iso.string(from: d3Start), endDate: iso.string(from: d3End),
                durationMin: 50, isOngoing: false, needsGeocode: false,
                driveId: 104, distanceKm: 33.1, efficiencyWhKm: 165,
                startAddress: "世纪公园", endAddress: "平江路, 苏州市",
                startLat: 31.2156, startLon: 121.5533, endLat: 31.2397, endLon: 121.4998, category: "personal",
                address: nil, lat: nil, lon: nil, socDelta: -10,
                parkingKey: nil, rangeLossKm: nil, energyLossKwh: nil, feeAmount: nil, isManualFee: nil, geofenceId: nil,
                chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
            )
        ]

        // Seed extra realistic days (2..7 days ago) so 前天 / M月d日 周X headers and scroll pagination work immediately
        for dOffset in 2...7 {
            let evS = dateAgo(days: dOffset, hour: 17, minute: 35)
            let evE = dateAgo(days: dOffset, hour: 18, minute: 22)
            let pkS = dateAgo(days: dOffset, hour: 8, minute: 45)
            let moS = dateAgo(days: dOffset, hour: 7, minute: 52)
            let moE = dateAgo(days: dOffset, hour: 8, minute: 45)
            let pkKey = "1_\(Int(moE.timeIntervalSince1970))"
            let didEv = 100 + dOffset * 10 + 1
            let didMo = 100 + dOffset * 10 + 2
            let distEv = 32.0 + Double(dOffset % 3) * 1.2
            let distMo = 31.8 + Double(dOffset % 4) * 0.9

            timelineItems.append(
                TimelineItem(
                    type: "drive", id: "\(didEv)",
                    startDate: iso.string(from: evS), endDate: iso.string(from: evE),
                    durationMin: Double(46 + dOffset % 6), isOngoing: false, needsGeocode: false,
                    driveId: didEv, distanceKm: distEv, efficiencyWhKm: 152 + dOffset * 2,
                    startAddress: "陆家嘴金融城, 上海市", endAddress: "世纪公园, 上海市",
                    startLat: 31.2397, startLon: 121.4998, endLat: 31.2156, endLon: 121.5533,
                    category: dOffset % 3 == 0 ? "travel" : (dOffset % 2 == 0 ? "commute" : "personal"),
                    address: nil, lat: nil, lon: nil, socDelta: -9,
                    parkingKey: nil, rangeLossKm: nil, energyLossKwh: nil, feeAmount: nil, isManualFee: nil, geofenceId: nil,
                    chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
                )
            )
            timelineItems.append(
                TimelineItem(
                    type: "parking", id: pkKey,
                    startDate: iso.string(from: pkS), endDate: iso.string(from: evS),
                    durationMin: 530, isOngoing: false, needsGeocode: false,
                    driveId: nil, distanceKm: nil, efficiencyWhKm: nil,
                    startAddress: nil, endAddress: nil, startLat: nil, startLon: nil, endLat: nil, endLon: nil, category: nil,
                    address: "张江科技园", lat: 31.2397, lon: 121.4998, socDelta: -1,
                    parkingKey: pkKey, rangeLossKm: 2.8, energyLossKwh: 0.38, feeAmount: dOffset == 3 ? 10.0 : 0.0,
                    isManualFee: dOffset == 3, geofenceId: 2,
                    chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
                )
            )
            timelineItems.append(
                TimelineItem(
                    type: "drive", id: "\(didMo)",
                    startDate: iso.string(from: moS), endDate: iso.string(from: moE),
                    durationMin: Double(49 + dOffset % 5), isOngoing: false, needsGeocode: false,
                    driveId: didMo, distanceKm: distMo, efficiencyWhKm: 158 + dOffset,
                    startAddress: "世纪公园", endAddress: "平江路, 苏州市",
                    startLat: 31.2156, startLon: 121.5533, endLat: 31.2397, endLon: 121.4998,
                    category: dOffset % 2 == 1 ? "personal" : "commute",
                    address: nil, lat: nil, lon: nil, socDelta: -9,
                    parkingKey: nil, rangeLossKm: nil, energyLossKwh: nil, feeAmount: nil, isManualFee: nil, geofenceId: nil,
                    chargeId: nil, energyAddedKwh: nil, rangeAddedKm: nil, cost: nil
                )
            )
        }

        geofences = [
            GeofenceItem(
                id: 1, name: "家", latitude: 31.2156, longitude: 121.5533, radiusM: 250,
                freeMinutes: 0, unitMinutes: 60, ratePerUnit: 0, fixedFee: 0, capFee: 0, dailyFee: 0, monthlyFee: 200,
                createdAt: iso.string(from: now), updatedAt: iso.string(from: now)
            ),
            GeofenceItem(
                id: 2, name: "公司", latitude: 31.2397, longitude: 121.4998, radiusM: 300,
                freeMinutes: 0, unitMinutes: 60, ratePerUnit: 0, fixedFee: 0, capFee: 0, dailyFee: 15, monthlyFee: 0,
                createdAt: iso.string(from: now), updatedAt: iso.string(from: now)
            )
        ]

        savedPlaces = [
            SavedPlaceItem(
                placeKey: "home", name: "家", address: "世纪公园, 上海市",
                latitude: 31.2156, longitude: 121.5533, radiusM: 300,
                updatedAt: iso.string(from: now)
            ),
            SavedPlaceItem(
                placeKey: "work", name: "公司", address: "陆家嘴金融城, 上海市",
                latitude: 31.2397, longitude: 121.4998, radiusM: 300,
                updatedAt: iso.string(from: now)
            )
        ]
    }

    // Anonymized WGS-84 Shanghai route from Lujiazui to Century Park
    private func sampleRoute(reverse: Bool = false) -> [RoutePoint] {
        let base: [(Double, Double, Double)] = [
            (31.2397, 121.4998, 18), (31.2382, 121.5045, 38), (31.2354, 121.5112, 56),
            (31.2321, 121.5180, 68), (31.2295, 121.5250, 74), (31.2268, 121.5315, 82),
            (31.2242, 121.5368, 70), (31.2215, 121.5422, 58), (31.2190, 121.5470, 42),
            (31.2171, 121.5504, 28), (31.2156, 121.5533, 12)
        ]
        let ordered = reverse ? base.reversed() : base
        return ordered.map { RoutePoint(lat: $0.0, lon: $0.1, speed: $0.2) }
    }

    func health() -> HealthResponse {
        HealthResponse(
            status: "ok",
            databaseConnected: true,
            teslamateTablesReady: true,
            latestPositionAt: iso.string(from: now),
            cityIndexSource: "china_cities_sample.geojson (演示)",
            cityIndexCount: 17
        )
    }

    func recentDrive() -> RecentDriveResponse {
        guard let d = timelineItems.first(where: { $0.type == "drive" }) else {
            return RecentDriveResponse(drive: nil, charge: nil)
        }
        let pts = sampleRoute(reverse: false).map { CoordPoint(lat: $0.lat, lon: $0.lon, speed: $0.speed) }
        let samplePower: [Double] = [
            8, 12, 18, 26, 38, 52, 59, 61, 60, 58, 56, 55, 52, 49, 44, 39,
            34, 41, 48, 55, 58, 54, 46, 38, 32, 28, 24, 21, 18, 15, 11, 7
        ]
        let mockCharge = RecentChargeSummary(
            chargeId: 901,
            startDate: iso.string(from: dateAgo(days: 0, hour: 10, minute: 34)),
            endDate: iso.string(from: dateAgo(days: 0, hour: 11, minute: 58)),
            isOngoing: false,
            durationMin: 84,
            startSoc: 7,
            endSoc: 99,
            startRangeKm: 28,
            endRangeKm: 396,
            maxPowerKw: 61,
            energyAddedKwh: 50.8,
            address: "张江科技园超充站, 上海市",
            powerPoints: samplePower
        )
        return RecentDriveResponse(
            drive: RecentDriveSummary(
                driveId: d.driveId ?? 101,
                startDate: d.startDate,
                endDate: d.endDate ?? d.startDate,
                durationMin: d.durationMin,
                distanceKm: d.distanceKm ?? 33.0,
                efficiencyWhKm: d.efficiencyWhKm ?? 155,
                efficiencyKwh100km: ((Double(d.efficiencyWhKm ?? 155)) / 10.0),
                startAddress: d.startAddress ?? "陆家嘴金融城, 上海市",
                endAddress: d.endAddress ?? "家",
                startLat: d.startLat, startLon: d.startLon,
                endLat: d.endLat, endLon: d.endLon,
                needsGeocode: false,
                routePoints: pts
            ),
            charge: mockCharge,
            slowChargeReminder: SlowChargeReminder(
                shouldRemind: true,
                thresholdDays: 30,
                daysSinceLastAc: 36,
                lastAcChargeDate: nil,
                hasAcHistory: true
            )
        )
    }

    func timeline(type: String, category: String?, page: Int = 1, pageSize: Int = 10) -> TimelineResponse {
        var filtered = timelineItems
        if let category, !category.isEmpty {
            if category == "uncategorized" {
                filtered = filtered.filter { $0.type == "drive" && $0.category == nil }
            } else {
                filtered = filtered.filter { $0.type == "drive" && $0.category == category }
            }
        } else if type != "all" {
            filtered = filtered.filter { $0.type == type }
        }
        let safePage = max(1, page)
        let safeSize = max(1, pageSize)
        let start = (safePage - 1) * safeSize
        guard start < filtered.count else {
            return TimelineResponse(page: safePage, pageSize: safeSize, total: filtered.count, hasMore: false, items: [])
        }
        let end = min(start + safeSize, filtered.count)
        let slice = Array(filtered[start..<end])
        return TimelineResponse(
            page: safePage,
            pageSize: safeSize,
            total: filtered.count,
            hasMore: end < filtered.count,
            items: slice
        )
    }

    func avgPrice() -> Double? {
        let charges = timelineItems.filter { $0.type == "charge" && $0.cost != nil && ($0.energyAddedKwh ?? 0) > 0 }
        guard !charges.isEmpty else { return nil }
        let totalCost = charges.compactMap(\.cost).reduce(0, +)
        let totalKwh = charges.compactMap(\.energyAddedKwh).reduce(0, +)
        guard totalCost > 0, totalKwh > 0 else { return nil }
        return totalCost / totalKwh
    }

    func driveDetail(id: Int) -> DriveDetail {
        let item = timelineItems.first(where: { $0.driveId == id })
        let reverse = (id == 102 || id == 104)
        let route = sampleRoute(reverse: reverse)
        let startTs = Formatters.parseISO(item?.startDate) ?? dateAgo(hour: 17, minute: 30)

        var speedSeries: [DriveSeriesPoint] = []
        var powerSeries: [DriveSeriesPoint] = []
        var elevSeries: [DriveSeriesPoint] = []
        var battSeries: [DriveSeriesPoint] = []
        let count = 48
        for i in 0..<count {
            let t = i * 64
            let ts = iso.string(from: startTs.addingTimeInterval(Double(t)))
            let ratio = Double(i) / Double(count - 1)
            let wave = sin(ratio * .pi)
            let spd = max(0, min(109, 8 + wave * 82 + sin(Double(i) * 0.7) * 19))
            let pwr = sin(Double(i) * 0.55) * 48 + (wave - 0.35) * 28
            let elev = 18 + sin(ratio * .pi * 2.2) * 32 + ratio * 22
            let batt = max(36, 45 - Int((ratio * 9.0).rounded()))
            speedSeries.append(DriveSeriesPoint(t: t, ts: ts, v: (spd * 10).rounded() / 10))
            powerSeries.append(DriveSeriesPoint(t: t, ts: ts, v: (pwr * 10).rounded() / 10))
            elevSeries.append(DriveSeriesPoint(t: t, ts: ts, v: (elev * 10).rounded() / 10))
            battSeries.append(DriveSeriesPoint(t: t, ts: ts, v: Double(batt)))
        }

        let price = avgPrice()
        let cost = price.map { (($0 * 5.1) * 100).rounded() / 100 }
        return DriveDetail(
            driveId: id,
            carName: "MyTesla Model Y",
            carModel: "Y",
            carTrim: "RWD",
            startDate: item?.startDate ?? iso.string(from: dateAgo(hour: 17, minute: 30)),
            endDate: item?.endDate ?? iso.string(from: dateAgo(hour: 18, minute: 21)),
            durationMin: item?.durationMin ?? 51,
            distanceKm: item?.distanceKm ?? 33.0,
            category: item?.category,
            startAddress: item?.startAddress ?? "陆家嘴金融城, 上海市",
            startFullAddress: "上海市浦东新区陆家嘴金融城",
            endAddress: item?.endAddress ?? "世纪公园, 上海市",
            endFullAddress: "上海市浦东新区世纪公园",
            startLat: route.first?.lat, startLon: route.first?.lon,
            endLat: route.last?.lat, endLon: route.last?.lon,
            needsGeocode: false,
            startBatteryLevel: 45, endBatteryLevel: 36,
            startRangeKm: 182, endRangeKm: 145,
            rangeUsedKm: 37.0,
            outsideTempAvg: 9.0, insideTempAvg: 20.0,
            efficiencySource: "default",
            avgElectricityPrice: price,
            energyConsumedKwh: 5.1,
            avgEfficiencyWhKm: item?.efficiencyWhKm ?? 155,
            avgEfficiencyKwh100km: Double(item?.efficiencyWhKm ?? 155) / 10.0,
            rangeAchievementPct: 89,
            regenKwh: 2.10,
            driveCost: cost,
            avgSpeedKmh: 39.0,
            maxSpeedKmh: 109,
            maxPowerKw: 92,
            maxRegenKw: 44,
            speedDistribution: SpeedDistribution(s0_20: 30, s20_40: 21, s40_80: 38, s80Plus: 11),
            congestionMin: 15,
            harshBrakeCount: 0,
            elevationGainM: 136,
            elevationLossM: 134,
            elevationMinM: 9,
            elevationMaxM: 68,
            hasElevation: true,
            series: DriveSeries(speed: speedSeries, power: powerSeries, elevation: elevSeries, battery: battSeries),
            routePoints: route
        )
    }

    func parkingDetail(key: String) -> ParkingDetail {
        let item = timelineItems.first(where: { $0.parkingKey == key })
        let start = Formatters.parseISO(item?.startDate) ?? dateAgo(hour: 8, minute: 42)
        let end = Formatters.parseISO(item?.endDate)
        let dur = item?.durationMin ?? 528
        let segs: [SleepSegment] = [
            SleepSegment(lane: "wake", startRatio: 0.0, endRatio: 0.06, startIso: iso.string(from: start), endIso: iso.string(from: start.addingTimeInterval(1800))),
            SleepSegment(lane: "asleep", startRatio: 0.06, endRatio: 0.42, startIso: iso.string(from: start.addingTimeInterval(1800)), endIso: iso.string(from: start.addingTimeInterval(12600))),
            SleepSegment(lane: "wake", startRatio: 0.42, endRatio: 0.46, startIso: iso.string(from: start.addingTimeInterval(12600)), endIso: iso.string(from: start.addingTimeInterval(13800))),
            SleepSegment(lane: "asleep", startRatio: 0.46, endRatio: 0.80, startIso: iso.string(from: start.addingTimeInterval(13800)), endIso: iso.string(from: start.addingTimeInterval(24000))),
            SleepSegment(lane: "offline", startRatio: 0.80, endRatio: 0.94, startIso: iso.string(from: start.addingTimeInterval(24000)), endIso: iso.string(from: start.addingTimeInterval(28200))),
            SleepSegment(lane: "wake", startRatio: 0.94, endRatio: 1.0, startIso: iso.string(from: start.addingTimeInterval(28200)), endIso: iso.string(from: end ?? now))
        ]
        return ParkingDetail(
            parkingKey: key, carId: 1,
            startDate: item?.startDate ?? iso.string(from: start),
            endDate: item?.endDate,
            isOngoing: item?.isOngoing ?? false,
            durationMin: dur,
            address: item?.address ?? "陆家嘴金融城, 上海市",
            fullAddress: "上海市浦东新区陆家嘴金融城",
            lat: item?.lat ?? 31.2397, lon: item?.lon ?? 121.4998,
            needsGeocode: false,
            feeAmount: item?.feeAmount ?? 0,
            feeStatus: item?.feeStatus,
            isManualFee: item?.isManualFee ?? false,
            geofenceId: item?.geofenceId,
            geofenceName: item?.geofenceName,
            monthlyFee: item?.monthlyFee,
            rangeLossKm: item?.rangeLossKm ?? 4.2,
            socLossPct: item?.socDelta.map { abs($0) } ?? 1,
            tempStartC: 9.5, tempEndC: 7.2,
            climateMinutes: 12,
            sleepGantt: SleepGantt(
                sleepRatePct: 84,
                offlineRatePct: 14,
                timeToSleepMin: 18,
                wakeCount: 2,
                wakePattern: "周期性",
                segments: segs
            )
        )
    }

    func chargeDetail(id: Int) -> ChargeDetail {
        let item = timelineItems.first(where: { $0.chargeId == id })
        let start = Formatters.parseISO(item?.startDate) ?? dateAgo(days: 1, hour: 21, minute: 10)
        var powerSeries: [ChargeSeriesPoint] = []
        var battSeries: [ChargeSeriesPoint] = []
        for i in 0..<25 {
            let offsetSec = i * 120
            let ts = iso.string(from: start.addingTimeInterval(Double(offsetSec)))
            let soc = 36 + Int((Double(i) / 24.0 * 54.0).rounded())
            let kw: Double
            if i < 6 {
                kw = 28.0 + Double(i) * 4.0
            } else if i < 15 {
                kw = 108.0 + sin(Double(i)) * 10.0
            } else {
                kw = max(18.0, 108.0 - Double(i - 14) * 9.5)
            }
            powerSeries.append(ChargeSeriesPoint(t: offsetSec, ts: ts, v: (kw * 10).rounded() / 10))
            battSeries.append(ChargeSeriesPoint(t: offsetSec, ts: ts, v: Double(soc)))
        }
        var barPowers: [Double?] = []
        for idx in 0..<32 {
            let mid = (Double(idx) + 0.5) * (100.0 / 32.0)
            if mid < 36 || mid > 90 {
                barPowers.append(nil)
            } else {
                let norm = (mid - 36.0) / 54.0
                let kw = norm < 0.25 ? (30.0 + norm * 220.0) : (norm < 0.65 ? 115.0 : max(20.0, 115.0 - (norm - 0.65) * 260.0))
                barPowers.append((kw * 10).rounded() / 10)
            }
        }
        let heaterSegs = [
            ChargeHeaterSegment(
                startRatio: 0.0,
                endRatio: 0.62,
                startIso: iso.string(from: start),
                endIso: iso.string(from: start.addingTimeInterval(30 * 60))
            )
        ]
        let added = item?.energyAddedKwh ?? 42.6
        let used = 46.2
        let cost = item?.cost
        return ChargeDetail(
            chargeId: id,
            startDate: item?.startDate ?? iso.string(from: start),
            endDate: item?.endDate ?? iso.string(from: start.addingTimeInterval(48 * 60)),
            isOngoing: item?.isOngoing ?? false,
            durationMin: item?.durationMin ?? 48,
            chargeType: "超充 DC",
            address: item?.address ?? "陆家嘴超级充电站, 上海市",
            fullAddress: "上海市浦东新区陆家嘴中心地下车库",
            lat: item?.lat ?? 31.2360, lon: item?.lon ?? 121.5030,
            needsGeocode: false,
            outsideTempAvg: 4.0,
            startBatteryLevel: 36, endBatteryLevel: 90,
            socDelta: item?.socDelta ?? 54,
            startRangeKm: 145, endRangeKm: 431,
            rangeAddedKm: item?.rangeAddedKm ?? 286,
            energyAddedKwh: added,
            energyUsedKwh: used,
            efficiencyPct: ((added / used * 100.0) * 10).rounded() / 10,
            cost: cost,
            parkingFee: item?.parkingFee ?? 0,
            isManualCost: item?.isManualCost ?? false,
            stationRuleId: item?.stationRuleId,
            matchedStationRuleId: nil,
            avgPrice: cost.map { (($0 / used) * 100).rounded() / 100 },
            avgPowerKw: 53.3,
            maxPowerKw: 118.0,
            avgVoltageV: 396,
            avgCurrentA: 135,
            batteryHeaterMin: 30.0,
            heaterSegments: heaterSegs,
            batteryBarPowers: barPowers,
            series: ChargeSeries(power: powerSeries, battery: battSeries)
        )
    }

    func statsSummary(period: String) -> StatsSummaryResponse {
        let chargeItems = timelineItems.filter { $0.type == "charge" }
        let chargeCost = chargeItems.compactMap(\.cost).reduce(0, +)
        let hasChargeCost = chargeItems.contains { ($0.cost ?? 0) > 0 }
        let chargeKwh = chargeItems.compactMap(\.energyAddedKwh).reduce(0, +)
        let parkFeeTotal = timelineItems.filter { $0.type == "parking" }.compactMap(\.feeAmount).reduce(0, +)
        let hasParkFee = parkFeeTotal > 0.001
        let price = avgPrice()
        let dist = 180.0
        let totalEnergyKwh = dist * 0.162
        let energyCost = price.map { totalEnergyKwh * $0 }
        let estCost: Double? = (energyCost != nil || hasParkFee) ? ((energyCost ?? 0) + (hasParkFee ? parkFeeTotal : 0)) : nil
        let estCostRounded = estCost.map { ($0 * 100).rounded() / 100 }
        let actualSpend = (hasChargeCost ? chargeCost : 0) + (hasParkFee ? parkFeeTotal : 0)
        let costPer100 = (hasChargeCost || hasParkFee) ? ((actualSpend / dist * 100) * 100).rounded() / 100 : nil
        let costPerKm = (hasChargeCost || hasParkFee) ? ((actualSpend / dist) * 100).rounded() / 100 : nil

        return StatsSummaryResponse(
            period: period,
            overview: StatsOverview(
                distanceKm: 180.0,
                efficiencyWhKm: 162,
                efficiencyKwh100km: 16.2,
                tripCount: 5,
                durationHours: 5.7,
                estimatedCost: estCostRounded,
                categoryBreakdown: [
                    CategoryBreakdownItem(category: "commute", label: "通勤", distanceKm: 130.0, trips: 3, pct: 72),
                    CategoryBreakdownItem(category: "personal", label: "个人", distanceKm: 32.0, trips: 1, pct: 18),
                    CategoryBreakdownItem(category: "travel", label: "旅游", distanceKm: 18.0, trips: 1, pct: 10)
                ]
            ),
            usageAndEfficiency: StatsUsageAndEfficiency(
                rangeAchievementPct: 86,
                avgSpeedKmh: 31.8,
                totalEnergyKwh: (totalEnergyKwh * 10).rounded() / 10,
                maxSpeedKmh: 112,
                avgTripDistanceKm: 36.0,
                elevationClimbM: 0,
                outsideTempAvg: nil,
                regenKwhPer100km: 6.3,
                harshBrakePer100km: 0.0,
                parkingRangeLossKm: 24.4,
                dailyParkingLossKm: 13.6
            ),
            costAndCharging: StatsCostAndCharging(
                chargingCost: hasChargeCost ? (chargeCost * 100).rounded() / 100 : nil,
                avgPrice: price.map { ($0 * 100).rounded() / 100 },
                chargeCount: chargeItems.isEmpty ? nil : chargeItems.count,
                chargeEnergyKwh: chargeItems.isEmpty ? nil : (chargeKwh * 10).rounded() / 10,
                chargeDurationMin: chargeItems.isEmpty ? nil : chargeItems.map(\.durationMin).reduce(0, +),
                dcChargeCount: chargeItems.isEmpty ? nil : chargeItems.count,
                acChargeCount: chargeItems.isEmpty ? nil : 0,
                dcChargePct: chargeItems.isEmpty ? nil : 100,
                parkingFee: hasParkFee ? (parkFeeTotal * 100).rounded() / 100 : nil,
                costPer100km: costPer100,
                costPerKm: costPerKm
            )
        )
    }

    func calendarMonth(year: Int, month: Int) -> CalendarMonthResponse {
        let cal = Calendar.current
        let curY = cal.component(.year, from: now)
        let curM = cal.component(.month, from: now)
        var days: [CalendarDayItem] = []
        if year == curY && month == curM {
            let today = cal.component(.day, from: now)
            let samples: [(Int, Double, Int)] = [
                (max(1, today - 3), 47.6, 2),
                (max(1, today - 2), 66.4, 2),
                (max(1, today - 1), 66.3, 2),
                (today, 61.3, 2)
            ]
            for (day, dist, trips) in samples {
                let dStr = String(format: "%04d-%02d-%02d", year, month, day)
                if !days.contains(where: { $0.date == dStr }) {
                    days.append(CalendarDayItem(date: dStr, distanceKm: dist, trips: trips))
                }
            }
        }
        let total = days.map(\.distanceKm).reduce(0, +)
        let trips = days.map(\.trips).reduce(0, +)
        return CalendarMonthResponse(
            mode: "month", year: year, month: month,
            totalDistanceKm: (total * 10).rounded() / 10,
            avgDailyDistanceKm: days.isEmpty ? 0 : ((total / Double(days.count)) * 10).rounded() / 10,
            efficiencyWhKm: days.isEmpty ? nil : 162,
            efficiencyKwh100km: days.isEmpty ? nil : 16.2,
            tripCount: trips,
            days: days
        )
    }

    func calendarYear(year: Int) -> CalendarYearResponse {
        let curM = Calendar.current.component(.month, from: now)
        let months = (1...12).map { m -> CalendarMonthSummaryItem in
            if m == curM {
                return CalendarMonthSummaryItem(month: m, distanceKm: 180.5, trips: 6)
            }
            if m < curM && m >= max(1, curM - 2) {
                return CalendarMonthSummaryItem(month: m, distanceKm: Double(240 + m * 12), trips: 14)
            }
            return CalendarMonthSummaryItem(month: m, distanceKm: 0, trips: 0)
        }
        let total = months.map(\.distanceKm).reduce(0, +)
        return CalendarYearResponse(
            mode: "year", year: year,
            totalDistanceKm: (total * 10).rounded() / 10,
            efficiencyWhKm: 158,
            efficiencyKwh100km: 15.8,
            tripCount: months.map(\.trips).reduce(0, +),
            months: months
        )
    }

    func dayRecords(date: String) -> DayRecordsResponse {
        let items = timelineItems.filter { Formatters.dayKey(from: $0.startDate) == date }
        let dist = items.compactMap(\.distanceKm).reduce(0, +)
        return DayRecordsResponse(date: date, totalDistanceKm: (dist * 10).rounded() / 10, items: items)
    }

    func recentParkings() -> RecentParkingsResponse {
        let completed = timelineItems.filter { $0.type == "parking" && $0.isOngoing != true }
        return RecentParkingsResponse(items: completed)
    }

    func footprint(year: Int?) -> FootprintResponse {
        // Simplified Shanghai polygon (WGS-84)
        let shanghaiRing: [[Double]] = [
            [121.02, 31.12], [121.22, 30.92], [121.58, 30.88], [121.92, 31.02],
            [121.96, 31.32], [121.72, 31.52], [121.35, 31.58], [121.08, 31.42],
            [121.02, 31.12]
        ]
        return FootprintResponse(
            year: year,
            litCityCount: 1,
            litCornerCount: 9,
            activeDays: 3,
            totalDistanceKm: 180.0,
            cities: [LitCity(name: "上海市", adcode: "310000", polygons: [[shanghaiRing]])]
        )
    }

    func categoriesSummary() -> [CategorySummaryItem] {
        let commute = timelineItems.filter { $0.type == "drive" && $0.category == "commute" }.count
        let personal = timelineItems.filter { $0.type == "drive" && $0.category == "personal" }.count
        let travel = timelineItems.filter { $0.type == "drive" && $0.category == "travel" }.count
        return [
            CategorySummaryItem(category: "commute", label: "通勤", count: commute),
            CategorySummaryItem(category: "personal", label: "个人", count: personal),
            CategorySummaryItem(category: "travel", label: "旅游", count: travel)
        ]
    }

    func batchTag(driveIds: [Int], category: String?) {
        let idSet = Set(driveIds)
        for idx in timelineItems.indices {
            if let did = timelineItems[idx].driveId, idSet.contains(did) {
                timelineItems[idx].category = category
            }
        }
    }

    func updateParkingFee(key: String, fee: Double) {
        for idx in timelineItems.indices {
            if timelineItems[idx].parkingKey == key {
                timelineItems[idx].feeAmount = fee
                timelineItems[idx].isManualFee = true
            }
        }
    }

    func updateChargeCost(id: Int, cost: Double) {
        for idx in timelineItems.indices {
            if timelineItems[idx].chargeId == id {
                timelineItems[idx].cost = cost
                timelineItems[idx].isManualCost = true
            }
        }
    }

    func updateChargeParkingFee(id: Int, fee: Double) {
        for idx in timelineItems.indices {
            if timelineItems[idx].chargeId == id {
                timelineItems[idx].parkingFee = fee
            }
        }
    }

    func createChargingStation(_ payload: ChargingStationRulePayload) -> ChargingStationRule {
        let item = ChargingStationRule(
            id: nextStationId,
            name: payload.name,
            latitude: payload.latitude,
            longitude: payload.longitude,
            radiusM: payload.radiusM,
            slots: payload.slots,
            createdAt: iso.string(from: now),
            updatedAt: iso.string(from: now)
        )
        nextStationId += 1
        chargingStations.append(item)
        return item
    }

    func updateChargingStation(id: Int, payload: ChargingStationRulePayload) -> ChargingStationRule? {
        guard let idx = chargingStations.firstIndex(where: { $0.id == id }) else { return nil }
        let updated = ChargingStationRule(
            id: id,
            name: payload.name,
            latitude: payload.latitude,
            longitude: payload.longitude,
            radiusM: payload.radiusM,
            slots: payload.slots,
            createdAt: chargingStations[idx].createdAt,
            updatedAt: iso.string(from: now)
        )
        chargingStations[idx] = updated
        return updated
    }

    func deleteChargingStation(id: Int) {
        chargingStations.removeAll { $0.id == id }
    }

    func createGeofence(_ payload: GeofencePayload) -> GeofenceItem {
        let item = GeofenceItem(
            id: nextGeofenceId,
            name: payload.name,
            latitude: payload.latitude,
            longitude: payload.longitude,
            radiusM: payload.radiusM,
            freeMinutes: payload.freeMinutes,
            unitMinutes: payload.unitMinutes,
            ratePerUnit: payload.ratePerUnit,
            fixedFee: payload.fixedFee,
            capFee: payload.capFee,
            dailyFee: payload.dailyFee,
            monthlyFee: payload.monthlyFee,
            createdAt: iso.string(from: now),
            updatedAt: iso.string(from: now)
        )
        nextGeofenceId += 1
        geofences.append(item)
        return item
    }

    func updateGeofence(id: Int, payload: GeofencePayload) -> GeofenceItem? {
        guard let idx = geofences.firstIndex(where: { $0.id == id }) else { return nil }
        let updated = GeofenceItem(
            id: id,
            name: payload.name,
            latitude: payload.latitude,
            longitude: payload.longitude,
            radiusM: payload.radiusM,
            freeMinutes: payload.freeMinutes,
            unitMinutes: payload.unitMinutes,
            ratePerUnit: payload.ratePerUnit,
            fixedFee: payload.fixedFee,
            capFee: payload.capFee,
            dailyFee: payload.dailyFee,
            monthlyFee: payload.monthlyFee,
            createdAt: geofences[idx].createdAt,
            updatedAt: iso.string(from: now)
        )
        geofences[idx] = updated
        return updated
    }

    func deleteGeofence(id: Int) {
        geofences.removeAll { $0.id == id }
    }

    func upsertSavedPlace(placeKey: String, payload: SavedPlacePayload) -> SavedPlaceItem {
        let defaultName = placeKey == "home" ? "家" : "公司"
        let trimmedName = (payload.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let item = SavedPlaceItem(
            placeKey: placeKey,
            name: trimmedName.isEmpty ? defaultName : trimmedName,
            address: payload.address.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: payload.latitude,
            longitude: payload.longitude,
            radiusM: payload.radiusM,
            updatedAt: iso.string(from: now)
        )
        if let idx = savedPlaces.firstIndex(where: { $0.placeKey == placeKey }) {
            savedPlaces[idx] = item
        } else {
            savedPlaces.append(item)
        }
        return item
    }

    func deleteSavedPlace(placeKey: String) {
        savedPlaces.removeAll { $0.placeKey == placeKey }
    }
}
