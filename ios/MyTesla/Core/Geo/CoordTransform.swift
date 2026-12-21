import Foundation
import CoreLocation

/// Exact WGS-84 <-> GCJ-02 bidirectional coordinate conversion (matches backend geo.py).
enum CoordTransform {
    private static let a: Double = 6378245.0
    private static let ee: Double = 0.00669342162296594323
    private static let earthRadiusM: Double = 6371000.0

    static func outOfChina(lat: Double, lon: Double) -> Bool {
        lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271
    }

    private static func transformLat(x: Double, y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLon(x: Double, y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }

    private static func delta(lat: Double, lon: Double) -> (Double, Double) {
        let dLatRaw = transformLat(x: lon - 105.0, y: lat - 35.0)
        let dLonRaw = transformLon(x: lon - 105.0, y: lat - 35.0)
        let radLat = lat / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1.0 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        let dLat = (dLatRaw * 180.0) / ((a * (1.0 - ee)) / (magic * sqrtMagic) * .pi)
        let dLon = (dLonRaw * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return (dLat, dLon)
    }

    static func wgs84ToGcj02(lat: Double, lon: Double) -> (lat: Double, lon: Double) {
        if outOfChina(lat: lat, lon: lon) {
            return (lat, lon)
        }
        let (dLat, dLon) = delta(lat: lat, lon: lon)
        return (lat + dLat, lon + dLon)
    }

    static func wgs84ToGcj02(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let out = wgs84ToGcj02(lat: coord.latitude, lon: coord.longitude)
        return CLLocationCoordinate2D(latitude: out.lat, longitude: out.lon)
    }

    /// Iterative inverse transform from GCJ-02 (Apple Maps China) back to WGS-84 (<0.1m error).
    static func gcj02ToWgs84(lat: Double, lon: Double, iterations: Int = 4) -> (lat: Double, lon: Double) {
        if outOfChina(lat: lat, lon: lon) {
            return (lat, lon)
        }
        var curLat = lat
        var curLon = lon
        for _ in 0..<iterations {
            let g = wgs84ToGcj02(lat: curLat, lon: curLon)
            curLat += lat - g.lat
            curLon += lon - g.lon
        }
        return (curLat, curLon)
    }

    static func gcj02ToWgs84(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let out = gcj02ToWgs84(lat: coord.latitude, lon: coord.longitude)
        return CLLocationCoordinate2D(latitude: out.lat, longitude: out.lon)
    }

    static func haversineMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let phi1 = lat1 * .pi / 180.0
        let phi2 = lat2 * .pi / 180.0
        let dPhi = (lat2 - lat1) * .pi / 180.0
        let dLambda = (lon2 - lon1) * .pi / 180.0
        let sa = sin(dPhi / 2.0)
        let sl = sin(dLambda / 2.0)
        let h = sa * sa + cos(phi1) * cos(phi2) * sl * sl
        return 2.0 * earthRadiusM * atan2(sqrt(h), sqrt(max(0.0, 1.0 - h)))
    }
}
