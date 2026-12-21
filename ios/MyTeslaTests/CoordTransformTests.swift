import XCTest
import CoreLocation

final class CoordTransformTests: XCTestCase {
    func testHangzhouRoundTrip() {
        let wgsLat = 31.2304
        let wgsLon = 121.4737
        let gcj = CoordTransform.wgs84ToGcj02(lat: wgsLat, lon: wgsLon)
        XCTAssertNotEqual(gcj.lat, wgsLat)
        XCTAssertNotEqual(gcj.lon, wgsLon)

        let back = CoordTransform.gcj02ToWgs84(lat: gcj.lat, lon: gcj.lon)
        let errM = CoordTransform.haversineMeters(lat1: wgsLat, lon1: wgsLon, lat2: back.lat, lon2: back.lon)
        XCTAssertLessThan(errM, 1.0, "Round-trip error should be under 1 meter")
    }

    func testOutsideChinaUnchanged() {
        let lat = 37.7749
        let lon = -122.4194
        let gcj = CoordTransform.wgs84ToGcj02(lat: lat, lon: lon)
        XCTAssertEqual(gcj.lat, lat, accuracy: 1e-9)
        XCTAssertEqual(gcj.lon, lon, accuracy: 1e-9)
    }

    func testHaversineKnownDistance() {
        // ~1 degree latitude ~= 111.19 km
        let d = CoordTransform.haversineMeters(lat1: 30.0, lon1: 120.0, lat2: 31.0, lon2: 120.0)
        XCTAssertEqual(d, 111194.9, accuracy: 500.0)
    }
}
