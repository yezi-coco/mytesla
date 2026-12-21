import Foundation
import SwiftUI

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var categories: [CategorySummaryItem] = []
    @Published var geofences: [GeofenceItem] = []
    @Published var chargingStations: [ChargingStationRule] = []
    @Published var footprint: FootprintResponse?
    @Published var isLoading = false
    @Published var errorMessage: String?

    func loadCategories(api: APIClient) async {
        categories = (try? await api.fetchCategoriesSummary()) ?? []
    }

    func loadGeofences(api: APIClient) async {
        isLoading = true
        do {
            geofences = try await api.fetchGeofences()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func loadFootprint(year: Int?, api: APIClient) async {
        isLoading = true
        footprint = try? await api.fetchFootprint(year: year)
        isLoading = false
    }

    func loadChargingStations(api: APIClient) async {
        isLoading = true
        do {
            chargingStations = try await api.fetchChargingStations()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func saveGeofence(id: Int?, payload: GeofencePayload, api: APIClient) async -> Bool {
        do {
            if let id {
                _ = try await api.updateGeofence(id: id, payload: payload)
            } else {
                _ = try await api.createGeofence(payload)
            }
            await loadGeofences(api: api)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteGeofence(id: Int, api: APIClient) async -> Bool {
        do {
            try await api.deleteGeofence(id: id)
            geofences.removeAll { $0.id == id }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
