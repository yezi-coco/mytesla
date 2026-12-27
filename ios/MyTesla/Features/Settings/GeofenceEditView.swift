import SwiftUI
import MapKit

struct GeofenceEditView: View {
    let existing: GeofenceItem?
    let onChanged: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var locationHelper = GeofenceLocationHelper()

    @State private var name: String = ""
    @State private var centerGCJ02: CLLocationCoordinate2D = CoordTransform.wgs84ToGcj02(CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737))
    @State private var radiusM: Double = 300
    @State private var recenterTrigger: Int = 0

    private enum BillingMode: String, CaseIterable, Identifiable {
        case perSession = "按次计费"
        case daily = "按天定额"
        case monthly = "包月计费"
        var id: String { rawValue }
    }

    // Parking fee rules (NO notifications, NO charging price history!)
    @State private var billingMode: BillingMode = .perSession
    @State private var freeMinutes: String = "0"
    @State private var unitMinutes: String = "60"
    @State private var ratePerUnit: String = "5"
    @State private var fixedFee: String = "0"
    @State private var capFee: String = "0"
    @State private var dailyFee: String = "15"
    @State private var monthlyFee: String = "200"

    @State private var searchText: String = ""
    @State private var isSaving = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Interactive map picker
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.textSecondary)
                            TextField("搜索地点（如：公司 / 小区名称）", text: $searchText)
                                .submitLabel(.search)
                                .onSubmit { Task { await searchPlace() } }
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
                        .buttonStyle(.plain)
                    }

                    ZStack {
                        GeofenceMapPicker(
                            centerGCJ02: $centerGCJ02,
                            radiusMeters: radiusM,
                            recenterTrigger: recenterTrigger
                        )
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Image(systemName: "mappin")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(AppTheme.red)
                            .offset(y: -12)
                            .shadow(color: Color.black.opacity(0.2), radius: 2, y: 2)
                            .allowsHitTesting(false)
                    }

                    VStack(spacing: 4) {
                        HStack {
                            Text("围栏半径")
                                .appFont(size: 13.5, weight: .medium)
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer()
                            Text("\(Int(radiusM.rounded())) 米")
                                .appFont(size: 13.5, weight: .bold, design: .rounded)
                                .foregroundStyle(AppTheme.blue)
                        }
                        Slider(value: $radiusM, in: 50...1000, step: 10)
                            .tint(AppTheme.blue)
                    }
                }
                .appCard(padding: 14)

                // Basic info
                VStack(alignment: .leading, spacing: 8) {
                    Text("围栏名称")
                        .appFont(size: 13, weight: .semibold)
                        .foregroundStyle(AppTheme.textSecondary)
                    TextField("例如：家、公司", text: $name)
                        .padding(12)
                        .background(AppTheme.metricBoxBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .appCard(padding: 14)

                // 3-mode Parking fee rules
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("停车费规则")
                            .appFont(size: 15, weight: .bold)
                            .foregroundStyle(AppTheme.textPrimary)
                        Spacer()
                        Text("仅用于停车费")
                            .appFont(size: 11, weight: .medium)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Picker("计费方式", selection: $billingMode) {
                        ForEach(BillingMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch billingMode {
                    case .perSession:
                        ruleField(label: "免费时长", unit: "分钟", text: $freeMinutes, keyboard: .numberPad)
                        Divider()
                        ruleField(label: "计费周期", unit: "分钟", text: $unitMinutes, keyboard: .numberPad)
                        Divider()
                        ruleField(label: "每周期费用", unit: "元", text: $ratePerUnit, keyboard: .decimalPad)
                        Divider()
                        ruleField(label: "固定费用", unit: "元", text: $fixedFee, keyboard: .decimalPad)
                        Divider()
                        ruleField(label: "单次封顶费用", unit: "元", text: $capFee, keyboard: .decimalPad)
                        Text("说明：超过免费时长后按 固定费用 + ceil(时长/周期) × 每周期费用 计算，并受封顶限制。")
                            .appFont(size: 11.5)
                            .foregroundStyle(AppTheme.textTertiary)
                            .padding(.top, 2)

                    case .daily:
                        ruleField(label: "每日费用", unit: "元/天", text: $dailyFee, keyboard: .decimalPad)
                        Divider()
                        ruleField(label: "免费时长（可选）", unit: "分钟", text: $freeMinutes, keyboard: .numberPad)
                        Text("说明：同一自然日内（00:00–23:59）不限进出次数与时长，仅首次超过免费时长的驻车计费，当日后续进出自动显示「当日已计」。免费时长填 0 表示只要当天有进出即收费。")
                            .appFont(size: 11.5)
                            .foregroundStyle(AppTheme.textTertiary)
                            .padding(.top, 2)

                    case .monthly:
                        ruleField(label: "包月费用", unit: "元/月", text: $monthlyFee, keyboard: .decimalPad)
                        Text("说明：记录时间轴显示「包月」；统计页按实际覆盖天数自动日摊销，避免刚建库或短周期单公里成本虚高。")
                            .appFont(size: 11.5)
                            .foregroundStyle(AppTheme.textTertiary)
                            .padding(.top, 2)
                    }
                }
                .appCard(padding: 14)

                if let errorMessage {
                    Text(errorMessage)
                        .appFont(size: 13)
                        .foregroundStyle(AppTheme.red)
                }

                if existing != nil {
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Text("删除围栏")
                            .appFont(size: 15, weight: .semibold)
                            .foregroundStyle(AppTheme.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(AppTheme.pagePadding)
            .padding(.bottom, 30)
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .navigationTitle(existing == nil ? "新建围栏" : "编辑围栏")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    Task { await save() }
                }
                .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .fontWeight(.semibold)
            }
        }
        .confirmationDialog("删除此围栏？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("确认删除", role: .destructive) {
                Task { await delete() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后仅影响未来新驻车记录，历史已结算停车费保留不变。")
        }
        .onAppear {
            if let g = existing {
                name = g.name
                centerGCJ02 = CoordTransform.wgs84ToGcj02(CLLocationCoordinate2D(latitude: g.latitude, longitude: g.longitude))
                radiusM = Double(g.radiusM)
                freeMinutes = "\(g.freeMinutes)"
                unitMinutes = "\(g.unitMinutes)"
                ratePerUnit = String(format: "%.2f", g.ratePerUnit)
                fixedFee = String(format: "%.2f", g.fixedFee)
                capFee = String(format: "%.2f", g.capFee)
                dailyFee = g.dailyFee > 0 ? String(format: "%.2f", g.dailyFee) : "15"
                monthlyFee = g.monthlyFee > 0 ? String(format: "%.2f", g.monthlyFee) : "200"
                if g.monthlyFee > 0 {
                    billingMode = .monthly
                } else if g.dailyFee > 0 {
                    billingMode = .daily
                } else {
                    billingMode = .perSession
                }
                recenterTrigger += 1
            }
        }
        .onChange(of: locationHelper.lastLocation?.latitude) { _, _ in
            if let loc = locationHelper.lastLocation {
                centerGCJ02 = loc
                recenterTrigger += 1
            }
        }
    }

    private func ruleField(label: String, unit: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        HStack {
            Text(label)
                .appFont(size: 14, weight: .medium)
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            TextField("0", text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .appFont(size: 14.5, weight: .semibold, design: .rounded)
                .monospacedDigit()
                .frame(width: 90)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppTheme.metricBoxBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(unit)
                .appFont(size: 12.5)
                .foregroundStyle(AppTheme.textSecondary)
                .frame(width: 42, alignment: .leading)
        }
    }

    private func searchPlace() async {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        req.region = MKCoordinateRegion(center: centerGCJ02, latitudinalMeters: 30000, longitudinalMeters: 30000)
        let search = MKLocalSearch(request: req)
        if let resp = try? await search.start(), let first = resp.mapItems.first {
            centerGCJ02 = first.placemark.coordinate
            recenterTrigger += 1
        }
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        let cleanFree = freeMinutes.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUnit = unitMinutes.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRate = ratePerUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanFixed = fixedFee.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCap = capFee.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDaily = dailyFee.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMonthly = monthlyFee.trimmingCharacters(in: .whitespacesAndNewlines)

        // CRITICAL: Convert Apple Maps GCJ-02 pin back to WGS-84 before submitting to backend!
        let wgs = CoordTransform.gcj02ToWgs84(centerGCJ02)
        let payload = GeofencePayload(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: wgs.latitude,
            longitude: wgs.longitude,
            radiusM: max(50, min(1000, Int(radiusM.rounded()))),
            freeMinutes: billingMode == .monthly ? 0 : max(0, Int(cleanFree) ?? 0),
            unitMinutes: max(1, Int(cleanUnit) ?? 60),
            ratePerUnit: billingMode == .perSession ? max(0, Double(cleanRate) ?? 0) : 0,
            fixedFee: billingMode == .perSession ? max(0, Double(cleanFixed) ?? 0) : 0,
            capFee: billingMode == .perSession ? max(0, Double(cleanCap) ?? 0) : 0,
            dailyFee: billingMode == .daily ? max(0, Double(cleanDaily) ?? 0) : 0,
            monthlyFee: billingMode == .monthly ? max(0, Double(cleanMonthly) ?? 0) : 0
        )
        do {
            let saved: GeofenceItem
            if let g = existing {
                saved = try await appState.apiClient.updateGeofence(id: g.id, payload: payload)
            } else {
                saved = try await appState.apiClient.createGeofence(payload)
            }
            if billingMode == .daily && payload.dailyFee > 0 && saved.dailyFee <= 0 {
                errorMessage = "当前服务端版本尚未支持「按天定额」，请先在服务器执行更新并重启 mytesla-api 后再保存。"
                isSaving = false
                return
            }
            appState.notifyRecordsChanged()
            appState.notifyStatsChanged()
            onChanged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    private func delete() async {
        guard let g = existing else { return }
        do {
            try await appState.apiClient.deleteGeofence(id: g.id)
            onChanged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
