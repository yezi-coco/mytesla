import SwiftUI
import MapKit
import CoreLocation

final class PlaceSearchCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var completions: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(query: String, region: MKCoordinateRegion) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completions = []
            completer.queryFragment = ""
            return
        }
        completer.region = region
        completer.queryFragment = trimmed
    }

    func clear() {
        completions = []
        completer.queryFragment = ""
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        DispatchQueue.main.async {
            self.completions = Array(completer.results.prefix(5))
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.completions = []
        }
    }
}

struct SavedPlaceEditView: View {
    let placeKey: String // "home" | "work"
    let existing: SavedPlaceItem?
    let onChanged: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var locationHelper = GeofenceLocationHelper()
    @StateObject private var searchCompleter = PlaceSearchCompleter()

    @State private var address: String = ""
    @State private var searchText: String = ""
    @State private var centerGCJ02: CLLocationCoordinate2D = CoordTransform.wgs84ToGcj02(
        CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
    )
    @State private var radiusM: Double = 300
    @State private var recenterTrigger: Int = 0
    @State private var isSaving: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var errorMessage: String?

    @State private var isInitialLoad: Bool = true
    @State private var skipNextReverseGeocode: Bool = false
    @State private var geocodeTask: Task<Void, Never>? = nil
    @FocusState private var searchFocused: Bool

    private var isHome: Bool { placeKey == "home" }
    private var placeLabel: String { isHome ? "家" : "公司" }
    private var pinColor: Color { isHome ? AppTheme.green : AppTheme.blue }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Interactive search & map picker card
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                            TextField(isHome ? "搜索小区或地址" : "搜索公司或园区", text: $searchText)
                                .appFont(size: 14.5)
                                .focused($searchFocused)
                                .submitLabel(.search)
                                .onSubmit { Task { await searchByKeyword() } }
                                .onChange(of: searchText) { _, newValue in
                                    let region = MKCoordinateRegion(
                                        center: centerGCJ02,
                                        latitudinalMeters: 40000,
                                        longitudinalMeters: 40000
                                    )
                                    searchCompleter.update(query: newValue, region: region)
                                }
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                    searchCompleter.clear()
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(AppTheme.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(AppTheme.metricBoxBackground)
                        .clipShape(Capsule())

                        Button {
                            locationHelper.requestOnce()
                        } label: {
                            Image(systemName: "location.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.blue)
                                .frame(width: 38, height: 38)
                                .background(AppTheme.blue.opacity(0.1))
                                .clipShape(Circle())
                        }
                        .buttonStyle(TactilePillButtonStyle())
                    }

                    // Live MKLocalSearchCompleter dropdown suggestions
                    if !searchCompleter.completions.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(searchCompleter.completions.enumerated()), id: \.offset) { idx, item in
                                Button {
                                    Task { await selectCompletion(item) }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "mappin.circle.fill")
                                            .font(.system(size: 17))
                                            .foregroundStyle(pinColor)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .appFont(size: 14, weight: .medium)
                                                .foregroundStyle(AppTheme.textPrimary)
                                                .lineLimit(1)
                                            if !item.subtitle.isEmpty {
                                                Text(item.subtitle)
                                                    .appFont(size: 11.5)
                                                    .foregroundStyle(AppTheme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(TactileRowButtonStyle())

                                if idx < searchCompleter.completions.count - 1 {
                                    Divider().padding(.leading, 39)
                                }
                            }
                        }
                        .background(AppTheme.metricBoxBackground.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    ZStack {
                        GeofenceMapPicker(
                            centerGCJ02: $centerGCJ02,
                            radiusMeters: radiusM,
                            recenterTrigger: recenterTrigger
                        )
                        .frame(height: 245)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Image(systemName: "mappin")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(pinColor)
                            .offset(y: -12)
                            .shadow(color: Color.black.opacity(0.22), radius: 2, y: 2)
                            .allowsHitTesting(false)
                    }

                    VStack(spacing: 4) {
                        HStack {
                            Text("识别半径")
                                .appFont(size: 13.5, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer()
                            Text("\(Int(radiusM.rounded())) 米")
                                .appFont(size: 13.5, weight: .bold, design: .rounded)
                                .foregroundStyle(pinColor)
                        }
                        Slider(value: $radiusM, in: 50...1000, step: 10)
                            .tint(pinColor)
                    }
                }
                .appCard(padding: 14)

                // Editable address description shown in Settings row
                VStack(alignment: .leading, spacing: 8) {
                    Text("显示地址")
                        .appFont(size: 13, weight: .semibold)
                        .foregroundStyle(AppTheme.textSecondary)
                    TextField(isHome ? "例如：XX小区 / XX花园" : "例如：XX科技园 / XX大厦", text: $address)
                        .appFont(size: 15)
                        .padding(12)
                        .background(AppTheme.metricBoxBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .appCard(padding: 14)

                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AppTheme.textTertiary)
                        .padding(.top, 1)
                    Text("同时设置「家」和「公司」后，往返两地的行程将自动归类为「通勤」（不会覆盖已手动设置的分类）。")
                        .appFont(size: 12)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)

                if let errorMessage {
                    Text(errorMessage)
                        .appFont(size: 13)
                        .foregroundStyle(AppTheme.red)
                }

                if existing != nil {
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Text("清除\(placeLabel)地址")
                            .appFont(size: 15, weight: .semibold)
                            .foregroundStyle(AppTheme.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(TactileCardButtonStyle())
                }
            }
            .padding(AppTheme.pagePadding)
            .padding(.bottom, 30)
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .navigationTitle(isHome ? "设置家的位置" : "设置公司位置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    Task { await save() }
                }
                .disabled(isSaving)
                .fontWeight(.semibold)
            }
        }
        .confirmationDialog("清除「\(placeLabel)」地址？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("确认清除", role: .destructive) {
                Task { await clearPlace() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清除后将移除自动生成的通勤标签，已手动设置的行程分类不受影响。")
        }
        .onAppear {
            if let existing {
                address = existing.address
                centerGCJ02 = CoordTransform.wgs84ToGcj02(
                    CLLocationCoordinate2D(latitude: existing.latitude, longitude: existing.longitude)
                )
                radiusM = Double(existing.radiusM)
                skipNextReverseGeocode = true
                recenterTrigger += 1
            } else {
                locationHelper.requestOnce()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                isInitialLoad = false
            }
        }
        .onDisappear {
            geocodeTask?.cancel()
        }
        .onChange(of: locationHelper.lastLocation?.latitude) { _, _ in
            if let loc = locationHelper.lastLocation {
                skipNextReverseGeocode = false
                centerGCJ02 = loc
                recenterTrigger += 1
            }
        }
        .onChange(of: centerGCJ02.latitude) { _, _ in
            scheduleReverseGeocode()
        }
        .onChange(of: centerGCJ02.longitude) { _, _ in
            scheduleReverseGeocode()
        }
    }

    private func selectCompletion(_ completion: MKLocalSearchCompletion) async {
        searchFocused = false
        let req = MKLocalSearch.Request(completion: completion)
        if let resp = try? await MKLocalSearch(request: req).start(),
           let first = resp.mapItems.first {
            skipNextReverseGeocode = true
            centerGCJ02 = first.placemark.coordinate
            address = completion.title
            searchText = ""
            searchCompleter.clear()
            recenterTrigger += 1
        }
    }

    private func searchByKeyword() async {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searchFocused = false
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        req.region = MKCoordinateRegion(center: centerGCJ02, latitudinalMeters: 30000, longitudinalMeters: 30000)
        if let resp = try? await MKLocalSearch(request: req).start(),
           let first = resp.mapItems.first {
            skipNextReverseGeocode = true
            centerGCJ02 = first.placemark.coordinate
            address = first.name ?? q
            searchCompleter.clear()
            recenterTrigger += 1
        }
    }

    private func scheduleReverseGeocode() {
        if isInitialLoad { return }
        if skipNextReverseGeocode {
            skipNextReverseGeocode = false
            return
        }
        let targetCoord = centerGCJ02
        geocodeTask?.cancel()
        geocodeTask = Task {
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled else { return }
            let wgs = CoordTransform.gcj02ToWgs84(targetCoord)
            let location = CLLocation(latitude: wgs.latitude, longitude: wgs.longitude)
            let geocoder = CLGeocoder()
            if let placemarks = try? await geocoder.reverseGeocodeLocation(
                location,
                preferredLocale: Locale(identifier: "zh-Hans-CN")
            ),
               let pm = placemarks.first,
               !Task.isCancelled {
                let candidate = [pm.name, pm.thoroughfare].compactMap { $0 }.first(where: { !$0.isEmpty })
                if let candidate {
                    await MainActor.run {
                        self.address = candidate
                    }
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        // CRITICAL: Convert Apple Maps GCJ-02 pin back to WGS-84 before submitting to backend!
        let wgs = CoordTransform.gcj02ToWgs84(centerGCJ02)
        let payload = SavedPlacePayload(
            name: placeLabel,
            address: address.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: wgs.latitude,
            longitude: wgs.longitude,
            radiusM: max(50, min(1000, Int(radiusM.rounded())))
        )
        do {
            _ = try await appState.apiClient.upsertSavedPlace(placeKey: placeKey, payload: payload)
            appState.notifyRecordsChanged()
            appState.notifyStatsChanged()
            onChanged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    private func clearPlace() async {
        isSaving = true
        errorMessage = nil
        do {
            try await appState.apiClient.deleteSavedPlace(placeKey: placeKey)
            appState.notifyRecordsChanged()
            appState.notifyStatsChanged()
            onChanged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }
}
