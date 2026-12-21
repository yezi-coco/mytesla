import Foundation
import CoreLocation

/// Dual-path Chinese reverse geocoding fallback: resolves WGS-84 coordinates via Apple CLGeocoder
/// and persists concise Chinese POI names back to FastAPI `/api/v1/addresses/cache`.
actor ReverseGeocoderService {
    static let shared = ReverseGeocoderService()

    private var inFlightKeys: Set<String> = []
    private var resolvedCache: [String: String] = [:]

    private func cacheKey(lat: Double, lon: Double) -> String {
        String(format: "%.4f,%.4f", lat, lon)
    }

    func resolveAndCache(
        lat: Double,
        lon: Double,
        apiClient: APIClient
    ) async -> String? {
        let key = cacheKey(lat: lat, lon: lon)
        if let hit = resolvedCache[key] {
            return hit
        }
        if inFlightKeys.contains(key) {
            return nil
        }
        inFlightKeys.insert(key)
        defer { inFlightKeys.remove(key) }

        do {
            // Respect Apple's CLGeocoder rate limit gently
            try await Task.sleep(nanoseconds: 250_000_000)
            let geocoder = CLGeocoder()
            let location = CLLocation(latitude: lat, longitude: lon)
            let placemarks = try await geocoder.reverseGeocodeLocation(
                location,
                preferredLocale: Locale(identifier: "zh_CN")
            )
            guard let pm = placemarks.first else { return nil }

            let poi = pm.name ?? pm.thoroughfare ?? pm.subLocality ?? "未知地点"
            let city = pm.locality ?? pm.administrativeArea ?? ""
            let shortName = city.isEmpty || poi.contains(city) ? poi : "\(poi), \(city)"
            let fullParts = [pm.administrativeArea, pm.locality, pm.subLocality, pm.thoroughfare, pm.subThoroughfare, pm.name]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            let fullAddress = fullParts.isEmpty ? shortName : fullParts.joined(separator: "")

            resolvedCache[key] = shortName
            try? await apiClient.saveAddressCache(
                AddressCacheRequest(
                    latitude: lat,
                    longitude: lon,
                    shortName: String(shortName.prefix(128)),
                    fullAddress: String(fullAddress.prefix(256)),
                    source: "apple"
                )
            )
            return shortName
        } catch {
            return nil
        }
    }
}
