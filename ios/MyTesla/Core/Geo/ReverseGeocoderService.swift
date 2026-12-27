import Foundation
import CoreLocation

/// Dual-path Chinese reverse geocoding fallback: resolves WGS-84 coordinates via Apple CLGeocoder
/// and persists concise Chinese POI names back to FastAPI `/api/v1/addresses/cache`.
actor ReverseGeocoderService {
    static let shared = ReverseGeocoderService()

    private var inFlightKeys: Set<String> = []
    private var resolvedCache: [String: String] = [:]

    static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
    }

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
                preferredLocale: Locale(identifier: "zh-Hans-CN")
            )
            guard let pm = placemarks.first else { return nil }

            let aoi = pm.areasOfInterest?.first?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawName = pm.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let street = [pm.thoroughfare, pm.subThoroughfare]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined()
            let adminArea = pm.administrativeArea?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let locality = pm.locality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let subLocality = pm.subLocality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var poi: String
            if let aoi, !aoi.isEmpty {
                poi = aoi
            } else if let rawName, !rawName.isEmpty {
                let looksVerboseAdmin = rawName.count > 10 && (
                    (!adminArea.isEmpty && rawName.hasPrefix(adminArea)) ||
                    (!locality.isEmpty && rawName.hasPrefix(locality))
                )
                if looksVerboseAdmin && !street.isEmpty {
                    poi = street
                } else {
                    poi = rawName
                    for prefix in [adminArea, locality, subLocality] where !prefix.isEmpty && poi.hasPrefix(prefix) {
                        let rest = String(poi.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if rest.count >= 2 { poi = rest }
                    }
                }
            } else if !street.isEmpty {
                poi = street
            } else {
                poi = subLocality.isEmpty ? "未知地点" : subLocality
            }

            let city = locality.isEmpty ? adminArea : locality
            var shortName = city.isEmpty || poi.contains(city) ? poi : "\(poi), \(city)"

            // Prevent non-Chinese responses (e.g. proxy/VPN海外路由) from poisoning China address cache
            let inChina = !CoordTransform.outOfChina(lat: lat, lon: lon)
            if inChina && !Self.containsChinese(shortName) {
                let cjkCandidates = [pm.name, pm.thoroughfare, pm.subLocality, pm.locality, pm.administrativeArea]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { Self.containsChinese($0) }
                guard let bestPoi = cjkCandidates.first else {
                    return nil
                }
                let bestCity = [pm.locality, pm.administrativeArea]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first(where: { Self.containsChinese($0) }) ?? ""
                shortName = bestCity.isEmpty || bestPoi.contains(bestCity) ? bestPoi : "\(bestPoi), \(bestCity)"
            }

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
