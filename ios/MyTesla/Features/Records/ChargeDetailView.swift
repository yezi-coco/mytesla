import SwiftUI
import Charts
import MapKit

private struct ChargeChartPoint: Identifiable {
    var id: Int { t }
    let t: Int
    let ts: String
    let v: Double
}

struct ChargeDetailView: View {
    let chargeId: Int

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: ChargeDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var mutationError: String?
    @State private var isPrivateMode = false
    @State private var showCostSheet = false
    @State private var showParkingFeeSheet = false
    @State private var showStationRuleSheet = false
    @State private var editingStationRule: ChargingStationRule?
    @State private var isLoadingStationRule = false
    @State private var selectedChartOffset: Int?

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageBackground.ignoresSafeArea()

            if isLoading && detail == nil {
                ProgressView("加载充电详情...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorMessage, detail == nil {
                VStack {
                    Spacer()
                    EmptyStateCard(icon: "exclamationmark.triangle", title: "加载失败", subtitle: err, actionTitle: "返回") {
                        dismiss()
                    }
                    .padding()
                    Spacer()
                }
            } else if let d = detail {
                ScrollView {
                    VStack(spacing: -26) {
                        headerMapSection(d)

                        VStack(spacing: 14) {
                            Capsule()
                                .fill(Color.black.opacity(0.14))
                                .frame(width: 38, height: 4.5)
                                .padding(.top, 2)

                            heroSummaryCard(d)
                            feeCard(d)
                            if hasChartData(d) {
                                analysisCard(d)
                            }
                        }
                        .padding(.horizontal, AppTheme.pagePadding)
                        .padding(.top, 10)
                        .padding(.bottom, 36)
                        .background(AppTheme.pageBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .zIndex(1)
                    }
                }
                .ignoresSafeArea(edges: .top)
            }

            // Floating top navigation overlay: left < back ONLY (clean, consistent with DriveDetailView)
            HStack {
                LiquidGlassCircleButton(systemName: "chevron.left") {
                    dismiss()
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showCostSheet) {
            if let d = detail {
                FeeEditSheet(
                    title: "录入充电费用",
                    subtitle: d.address,
                    initialAmount: d.cost ?? 0,
                    presets: [],
                    helperText: "手动保存后标记为人工金额，不再被后续规则重算覆盖。"
                ) { amount in
                    do {
                        try await appState.apiClient.updateChargeCost(chargeId: chargeId, cost: amount)
                        appState.notifyRecordsChanged()
                        appState.notifyStatsChanged()
                        await load()
                    } catch {
                        mutationError = error.localizedDescription
                    }
                }
            }
        }
        .sheet(isPresented: $showParkingFeeSheet) {
            if let d = detail {
                FeeEditSheet(
                    title: "设置充电停车费",
                    subtitle: d.address,
                    initialAmount: d.parkingFee ?? 0,
                    presets: [0, 5, 10, 20],
                    helperText: "默认免费；修改后仅计入统计页「停车费」与「估算用车成本」，不影响平均电价。"
                ) { amount in
                    do {
                        try await appState.apiClient.updateChargeParkingFee(chargeId: chargeId, parkingFee: amount)
                        appState.notifyRecordsChanged()
                        appState.notifyStatsChanged()
                        await load()
                    } catch {
                        mutationError = error.localizedDescription
                    }
                }
            }
        }
        .sheet(isPresented: $showStationRuleSheet) {
            if let d = detail {
                ChargingStationRuleEditSheet(
                    existing: editingStationRule,
                    prefillName: d.address,
                    prefillLatitude: d.lat,
                    prefillLongitude: d.lon,
                    sampleEnergyKwh: d.energyAddedKwh
                ) {
                    appState.notifyRecordsChanged()
                    appState.notifyStatsChanged()
                    Task { await load() }
                }
            }
        }
        .alert("操作失败", isPresented: Binding(
            get: { mutationError != nil },
            set: { if !$0 { mutationError = nil } }
        )) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(mutationError ?? "")
        }
        .onAppear { appState.setLegacyTabBarHidden(true) }
        .onDisappear { appState.setLegacyTabBarHidden(false) }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await appState.apiClient.fetchChargeDetail(chargeId: chargeId)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func openStationRuleEditor(for d: ChargeDetail) {
        guard !isLoadingStationRule else { return }
        let matchedId = d.matchedStationRuleId ?? d.stationRuleId
        guard let matchedId else {
            editingStationRule = nil
            showStationRuleSheet = true
            return
        }
        isLoadingStationRule = true
        Task {
            do {
                let rules = try await appState.apiClient.fetchChargingStations()
                editingStationRule = rules.first(where: { $0.id == matchedId })
                showStationRuleSheet = true
            } catch {
                mutationError = error.localizedDescription
            }
            isLoadingStationRule = false
        }
    }

    // MARK: - Top Map Header
    @ViewBuilder
    private func headerMapSection(_ d: ChargeDetail) -> some View {
        if let lat = d.lat, let lon = d.lon {
            let gcj = CoordTransform.wgs84ToGcj02(lat: lat, lon: lon)
            let coord = CLLocationCoordinate2D(latitude: gcj.lat, longitude: gcj.lon)
            let region = MKCoordinateRegion(
                center: coord,
                span: MKCoordinateSpan(latitudeDelta: 0.0085, longitudeDelta: 0.0085)
            )
            Map(initialPosition: .region(region), interactionModes: [.pan, .zoom]) {
                if !isPrivateMode {
                    Annotation("", coordinate: coord, anchor: .center) {
                        ZStack {
                            Circle()
                                .fill(AppTheme.green.opacity(0.24))
                                .frame(width: 54, height: 54)
                            Circle()
                                .fill(AppTheme.green)
                                .frame(width: 36, height: 36)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: 2)
                                )
                                .shadow(color: AppTheme.green.opacity(0.4), radius: 8, x: 0, y: 4)
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted))
            .blur(radius: isPrivateMode ? 14 : 0)
            .frame(height: 275)
            .clipped()
        } else {
            ZStack {
                Color(hex: 0xECEAE2)
                Image(systemName: "bolt.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(AppTheme.green.opacity(0.45))
            }
            .frame(height: 210)
        }
    }

    // MARK: - Hero Summary Card
    private func heroSummaryCard(_ d: ChargeDetail) -> some View {
        let isOngoing = d.isOngoing ?? (d.endDate == nil)
        let subtitleParts: [String] = {
            var parts = [
                Formatters.formatSectionDate(d.startDate),
                Formatters.formatTimeRange(startISO: d.startDate, endISO: d.endDate, isOngoing: isOngoing)
            ]
            if let temp = d.outsideTempAvg {
                parts.append(String(format: "%.1f°C", temp))
            }
            return parts
        }()

        return VStack(alignment: .leading, spacing: 13) {
            // Row 1: Title + privacy toggle
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isPrivateMode ? "充电地点已隐藏" : d.address)
                        .appFont(size: 17, weight: .bold)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)

                    Text(subtitleParts.joined(separator: " · "))
                        .appFont(size: 12.5)
                        .foregroundStyle(AppTheme.textSecondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 4)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        isPrivateMode.toggle()
                    }
                } label: {
                    Image(systemName: isPrivateMode ? "eye.fill" : "eye.slash")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.04))
                        .clipShape(Circle())
                }
                .buttonStyle(TactilePillButtonStyle())
            }

            // Row 2: Energy anchor on left; stacked duration/type/heater pills on right
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("已充电量")
                            .appFont(size: 11.5, weight: .semibold)
                    }
                    .foregroundStyle(AppTheme.darkGreen)

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(format: "+%.1f", d.energyAddedKwh))
                            .numericFont(size: 31)
                            .foregroundStyle(AppTheme.darkGreen)
                        Text("kWh")
                            .appFont(size: 13, weight: .medium)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 6) {
                        if isOngoing {
                            HStack(spacing: 4) {
                                BreathingDot(color: AppTheme.green)
                                Text("充电中")
                                    .appFont(size: 11, weight: .semibold)
                                    .foregroundStyle(AppTheme.darkGreen)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(AppTheme.green.opacity(0.13))
                            .clipShape(Capsule())
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(Formatters.formatDuration(minutes: d.durationMin))
                                .appFont(size: 11, weight: .semibold, design: .rounded)
                                .monospacedDigit()
                        }
                        .foregroundStyle(Color(hex: 0x636366))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(AppTheme.metricBoxBackground)
                        .clipShape(Capsule())

                        HStack(spacing: 3.5) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(d.chargeType == "超充 DC" ? "直流快充" : d.chargeType)
                                .appFont(size: 11, weight: .semibold)
                        }
                        .foregroundStyle(AppTheme.darkGreen)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(AppTheme.green.opacity(0.12))
                        .clipShape(Capsule())
                    }

                    if let heaterMin = d.batteryHeaterMin, heaterMin >= 0.5 {
                        HStack(spacing: 4) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("电池加热 \(Formatters.formatDuration(minutes: heaterMin))")
                                .appFont(size: 11, weight: .semibold, design: .rounded)
                                .monospacedDigit()
                        }
                        .foregroundStyle(Color(hex: 0xEA580C))
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background(Color(hex: 0xFFF1E6))
                        .clipShape(Capsule())
                    }
                }
            }

            // Row 3: Unified SoC & Range progress bar box (matching DriveDetailView Option B)
            unifiedSocRangeBar(d)
        }
        .appCard(padding: 16)
    }

    private func unifiedSocRangeBar(_ d: ChargeDetail) -> some View {
        let sStr = d.startBatteryLevel.map { "\($0)%" } ?? "--"
        let eStr = d.endBatteryLevel.map { "\($0)%" } ?? "--"
        let sR = d.startRangeKm.map { String(format: "%.1f", $0) } ?? "--"
        let eR = d.endRangeKm.map { String(format: "%.1f", $0) } ?? "--"

        let startSoc = Double(min(max(d.startBatteryLevel ?? 0, 0), 100))
        let endSoc = Double(min(max(d.endBatteryLevel ?? 0, 0), 100))
        let startFrac = CGFloat(startSoc / 100.0)
        let endFrac = CGFloat(endSoc / 100.0)
        let gradientStops = chargedPowerGradientStops(d, startSoc: startSoc, endSoc: endSoc)

        return VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("电量 \(sStr) → \(eStr)")
                    .appFont(size: 12, weight: .bold, design: .rounded)
                    .foregroundStyle(AppTheme.textPrimary)
                    .monospacedDigit()
                if let delta = d.socDelta {
                    Text("(\(Formatters.formatSignedPercent(delta)))")
                        .appFont(size: 11.5, weight: .bold, design: .rounded)
                        .foregroundStyle(AppTheme.darkGreen)
                        .monospacedDigit()
                }
                Spacer(minLength: 4)
                Text("续航 \(sR) → \(eR) km")
                    .appFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(AppTheme.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.black.opacity(0.08))

                    if startFrac > 0 {
                        Rectangle()
                            .fill(Color(hex: 0xCBD5E1))
                            .frame(width: geo.size.width * min(startFrac, endFrac > 0 ? max(startFrac, endFrac) : startFrac))
                    }

                    if endFrac > startFrac {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    stops: gradientStops,
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(4, geo.size.width * (endFrac - startFrac)))
                            .offset(x: geo.size.width * startFrac)
                    } else if endFrac > 0 && endSoc == startSoc {
                        Rectangle()
                            .fill(AppTheme.green)
                            .frame(width: max(4, geo.size.width * endFrac))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(AppTheme.metricBoxBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func chargedPowerGradientStops(_ d: ChargeDetail, startSoc: Double, endSoc: Double) -> [Gradient.Stop] {
        let span = endSoc - startSoc
        guard span > 0 else {
            return [
                .init(color: Color(hex: 0x6EE7B7), location: 0.0),
                .init(color: AppTheme.green, location: 1.0)
            ]
        }
        let barCount = 32
        let resolvedPowers = resolveBatteryBarPowers(d, barCount: barCount)
        let bandWidth = 100.0 / Double(barCount)

        let activeSamples: [(soc: Double, power: Double)] = (0..<barCount).compactMap { idx in
            let midSoc = (Double(idx) + 0.5) * bandWidth
            guard midSoc >= startSoc, midSoc <= endSoc, let p = resolvedPowers[idx] else { return nil }
            return (midSoc, p)
        }

        guard !activeSamples.isEmpty else {
            return [
                .init(color: Color(hex: 0x6EE7B7), location: 0.0),
                .init(color: AppTheme.green, location: 1.0)
            ]
        }

        let minP = activeSamples.map(\.power).min() ?? 0
        let maxP = activeSamples.map(\.power).max() ?? 0
        var stops: [Gradient.Stop] = activeSamples.map { sample in
            let t: Double
            if maxP - minP >= 5.0 {
                let floor = minP * 0.6
                t = min(1.0, max(0.0, (sample.power - floor) / max(maxP - floor, 1.0)))
            } else {
                t = min(0.85, max(0.25, sample.power / 120.0))
            }
            let loc = min(1.0, max(0.0, (sample.soc - startSoc) / span))
            return Gradient.Stop(color: interpolatePowerGreen(t: t), location: loc)
        }

        if let first = stops.first, first.location > 0.0 {
            stops.insert(.init(color: first.color, location: 0.0), at: 0)
        }
        if let last = stops.last, last.location < 1.0 {
            stops.append(.init(color: last.color, location: 1.0))
        }
        return stops
    }

    /// Interpolates mint (#6EE7B7) -> emerald (#10B981) -> deep forest green (#047857)
    private func interpolatePowerGreen(t: Double) -> Color {
        let clamped = min(1.0, max(0.0, t))
        if clamped <= 0.5 {
            let u = clamped / 0.5
            let r = (110.0 + (16.0 - 110.0) * u) / 255.0
            let g = (231.0 + (185.0 - 231.0) * u) / 255.0
            let b = (183.0 + (129.0 - 183.0) * u) / 255.0
            return Color(red: r, green: g, blue: b)
        } else {
            let u = (clamped - 0.5) / 0.5
            let r = (16.0 + (4.0 - 16.0) * u) / 255.0
            let g = (185.0 + (120.0 - 185.0) * u) / 255.0
            let b = (129.0 + (87.0 - 129.0) * u) / 255.0
            return Color(red: r, green: g, blue: b)
        }
    }

    /// Uses backend `battery_bar_powers` when present, else falls back to interpolating `series.power` by `series.battery`.
    private func resolveBatteryBarPowers(_ d: ChargeDetail, barCount: Int) -> [Double?] {
        if let serverBars = d.batteryBarPowers, serverBars.count == barCount, serverBars.contains(where: { $0 != nil }) {
            return serverBars
        }
        guard let startSoc = d.startBatteryLevel, let endSoc = d.endBatteryLevel, endSoc > startSoc else {
            return Array(repeating: nil, count: barCount)
        }
        let battByTs = Dictionary(d.series.battery.map { ($0.ts, $0.v) }, uniquingKeysWith: { first, _ in first })
        let paired: [(soc: Double, kw: Double)] = d.series.power.compactMap { pt in
            guard let soc = battByTs[pt.ts] else { return nil }
            return (soc, max(0, pt.v))
        }.sorted(by: { $0.soc < $1.soc })

        guard !paired.isEmpty else {
            return Array(repeating: d.avgPowerKw, count: barCount)
        }
        let bandWidth = 100.0 / Double(barCount)
        return (0..<barCount).map { idx in
            let mid = (Double(idx) + 0.5) * bandWidth
            guard mid >= Double(startSoc), mid <= Double(endSoc) else { return nil }
            let inBand = paired.filter { abs($0.soc - mid) <= bandWidth * 0.75 }.map(\.kw)
            if !inBand.isEmpty {
                return inBand.reduce(0, +) / Double(inBand.count)
            }
            if let lower = paired.last(where: { $0.soc <= mid }),
               let upper = paired.first(where: { $0.soc >= mid }),
               upper.soc > lower.soc {
                let u = (mid - lower.soc) / (upper.soc - lower.soc)
                return lower.kw + (upper.kw - lower.kw) * u
            }
            return paired.min(by: { abs($0.soc - mid) < abs($1.soc - mid) })?.kw
        }
    }

    // MARK: - Full-Width Fee Card (NO redundant status pills, NO bottom 3 metrics)
    private func feeCard(_ d: ChargeDetail) -> some View {
        let isOngoing = d.isOngoing ?? (d.endDate == nil)
        let hasMatchedRule = (d.matchedStationRuleId ?? d.stationRuleId) != nil
        let pf = d.parkingFee ?? 0

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(hex: 0xFEF3C7))
                        .frame(width: 24, height: 24)
                    Image(systemName: "banknote.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xD97706))
                }
                Text("费用")
                    .appFont(size: 15.5, weight: .bold)
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer()

                Button {
                    openStationRuleEditor(for: d)
                } label: {
                    HStack(spacing: 4) {
                        if isLoadingStationRule {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10.5, weight: .bold))
                        }
                        Text(hasMatchedRule ? "编辑分时电价" : "设分时电价")
                            .appFont(size: 11.5, weight: .semibold)
                    }
                    .foregroundStyle(hasMatchedRule ? AppTheme.darkGreen : AppTheme.teal)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(hasMatchedRule ? AppTheme.green.opacity(0.13) : AppTheme.teal.opacity(0.12))
                    .clipShape(Capsule())
                }
                .buttonStyle(TactilePillButtonStyle())
                .disabled(isLoadingStationRule)
            }

            HStack(alignment: .top, spacing: 0) {
                // Left: 充电费用
                VStack(alignment: .leading, spacing: 10) {
                    Text("充电费用")
                        .appFont(size: 12.5, weight: .medium)
                        .foregroundStyle(AppTheme.textSecondary)

                    Text(d.cost.map { Formatters.formatCurrency($0) } ?? "--")
                        .appFont(size: 24, weight: .bold, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(d.cost != nil ? AppTheme.darkGreen : AppTheme.textPrimary)

                    if d.cost != nil {
                        FeeBadgeButton(
                            text: "修改电费",
                            icon: "bolt.fill",
                            tint: AppTheme.darkGreen,
                            backgroundColor: AppTheme.green.opacity(0.11)
                        ) {
                            showCostSheet = true
                        }
                    } else {
                        FeeBadgeButton(
                            text: "记录电费",
                            icon: "bolt.fill",
                            tint: AppTheme.orange,
                            backgroundColor: AppTheme.orange.opacity(0.12)
                        ) {
                            showCostSheet = true
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 14)

                Rectangle()
                    .fill(Color.black.opacity(0.06))
                    .frame(width: 0.7)
                    .padding(.vertical, 2)

                // Right: 停车费用
                VStack(alignment: .leading, spacing: 10) {
                    Text("停车费用")
                        .appFont(size: 12.5, weight: .medium)
                        .foregroundStyle(AppTheme.textSecondary)

                    Text(pf > 0 ? Formatters.formatCurrency(pf) : "免费")
                        .appFont(size: 24, weight: .bold, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(pf > 0 ? AppTheme.blue : AppTheme.textPrimary)

                    FeeBadgeButton(
                        text: pf > 0 ? "修改停车费" : "记录停车费",
                        icon: "p.circle.fill",
                        tint: pf > 0 ? AppTheme.blue : AppTheme.textSecondary,
                        backgroundColor: pf > 0 ? AppTheme.blue.opacity(0.11) : AppTheme.metricBoxBackground
                    ) {
                        showParkingFeeSheet = true
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
            }

            if isOngoing {
                HStack(spacing: 6) {
                    Image(systemName: hasMatchedRule ? "checkmark.circle.fill" : "info.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(hasMatchedRule ? AppTheme.teal : AppTheme.textSecondary)
                    Text(hasMatchedRule ? "已匹配此充电站分时规则，充电结束后约 2 分钟将自动计算电费" : "现在即可点击右上角「设分时电价」，充电结束后将自动按时段计费")
                        .appFont(size: 11.5)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(hasMatchedRule ? AppTheme.teal.opacity(0.08) : AppTheme.metricBoxBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .appCard(padding: 16)
    }

    // MARK: - Analysis Card (Scheme A: Power + SoC/Heating, NO axis toggle)
    private func hasChartData(_ d: ChargeDetail) -> Bool {
        !d.series.power.isEmpty || !d.series.battery.isEmpty
    }

    private func normalizedPoints(_ points: [ChargeSeriesPoint], startISO: String) -> [ChargeChartPoint] {
        let startDate = Formatters.parseISO(startISO)
        var result: [ChargeChartPoint] = []
        result.reserveCapacity(points.count)
        for (idx, pt) in points.enumerated() {
            let offset: Int
            if let t = pt.t {
                offset = max(0, t)
            } else if let s = startDate, let cur = Formatters.parseISO(pt.ts) {
                offset = max(0, Int(cur.timeIntervalSince(s)))
            } else {
                offset = idx * 60
            }
            result.append(ChargeChartPoint(t: offset, ts: pt.ts, v: pt.v))
        }
        return result.sorted(by: { $0.t < $1.t })
    }

    private func analysisCard(_ d: ChargeDetail) -> some View {
        let powerPts = normalizedPoints(d.series.power, startISO: d.startDate)
        let battPts = normalizedPoints(d.series.battery, startISO: d.startDate)
        let minOffset = min(powerPts.first?.t ?? 0, battPts.first?.t ?? 0)
        let maxOffsetFromPts = max(powerPts.last?.t ?? 0, battPts.last?.t ?? 0)
        let durationSec = Int(max(0, d.durationMin * 60.0).rounded())
        let totalSpan = max(1, max(maxOffsetFromPts - minOffset, durationSec))

        return VStack(alignment: .leading, spacing: 14) {
            Text("分析")
                .appFont(size: 16, weight: .bold)
                .foregroundStyle(AppTheme.textPrimary)

            if !powerPts.isEmpty {
                powerChartSection(d, points: powerPts, xDomain: minOffset...(minOffset + totalSpan))
            }

            if !powerPts.isEmpty && !battPts.isEmpty {
                Divider()
            }

            if !battPts.isEmpty {
                batteryChartSection(d, points: battPts, minOffset: minOffset, totalSpan: totalSpan)
            }

            // Shared 3-point bottom time axis
            sharedTimeAxis(d)
        }
        .appCard(padding: 16)
    }

    private func powerChartSection(_ d: ChargeDetail, points: [ChargeChartPoint], xDomain: ClosedRange<Int>) -> some View {
        let sel = nearestPoint(in: points, to: selectedChartOffset)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(AppTheme.green)
                        .frame(width: 3, height: 13)
                    Text("功率")
                        .appFont(size: 13.5, weight: .semibold)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                Spacer()
                HStack(spacing: 10) {
                    if let avg = d.avgPowerKw {
                        HStack(spacing: 2) {
                            Text("平均")
                                .foregroundStyle(AppTheme.textSecondary)
                            Text(String(format: "%.1f", avg))
                                .fontWeight(.bold)
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("kW")
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    if let maxP = d.maxPowerKw {
                        HStack(spacing: 2) {
                            Text("峰值")
                                .foregroundStyle(AppTheme.textSecondary)
                            Text(String(format: "%.1f", maxP))
                                .fontWeight(.bold)
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("kW")
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }
                .appFont(size: 11.5, design: .rounded)
                .monospacedDigit()
            }

            Chart {
                ForEach(points) { pt in
                    AreaMark(x: .value("时间", pt.t), y: .value("功率", pt.v))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [AppTheme.green.opacity(0.28), AppTheme.green.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    LineMark(x: .value("时间", pt.t), y: .value("功率", pt.v))
                        .foregroundStyle(AppTheme.green)
                        .lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                }
                if let sel {
                    RuleMark(x: .value("选中", sel.t))
                        .foregroundStyle(AppTheme.green.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            tooltipPill(
                                time: formattedPointTime(sel, startISO: d.startDate),
                                value: String(format: "%.1f kW", sel.v),
                                accent: AppTheme.darkGreen
                            )
                        }
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(AppTheme.green)
                        .symbolSize(55)
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(.white)
                        .symbolSize(16)
                }
            }
            .chartXScale(domain: xDomain)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartXSelection(value: $selectedChartOffset)
            .frame(height: 118)
        }
    }

    private func batteryChartSection(_ d: ChargeDetail, points: [ChargeChartPoint], minOffset: Int, totalSpan: Int) -> some View {
        let sel = nearestPoint(in: points, to: selectedChartOffset)
        let sSoc = d.startBatteryLevel.map { "\($0)%" } ?? "--"
        let eSoc = d.endBatteryLevel.map { "\($0)%" } ?? "--"
        let minV = points.map(\.v).min() ?? 0
        let maxV = points.map(\.v).max() ?? 100
        let yFloor = max(0.0, minV - 5.0)
        let yCeil = min(100.0, maxV + 5.0)
        let segments = d.heaterSegments ?? []

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(AppTheme.teal)
                        .frame(width: 3, height: 13)
                    Text("电量")
                        .appFont(size: 13.5, weight: .semibold)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                Spacer()
                Text("\(sSoc) → \(eSoc)")
                    .appFont(size: 12, weight: .bold, design: .rounded)
                    .foregroundStyle(AppTheme.textPrimary)
                    .monospacedDigit()
            }

            Chart {
                // Subtle warm orange heating spans inside the plot area
                ForEach(segments) { seg in
                    let sx = minOffset + Int((seg.startRatio * Double(totalSpan)).rounded())
                    let ex = minOffset + Int((seg.endRatio * Double(totalSpan)).rounded())
                    if ex > sx {
                        RectangleMark(
                            xStart: .value("加热开始", sx),
                            xEnd: .value("加热结束", ex),
                            yStart: .value("下限", yFloor),
                            yEnd: .value("上限", yFloor + (yCeil - yFloor) * 0.38)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: 0xF97316).opacity(0.0), Color(hex: 0xF97316).opacity(0.16)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }

                ForEach(points) { pt in
                    AreaMark(x: .value("时间", pt.t), yStart: .value("下限", yFloor), yEnd: .value("电量", pt.v))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [AppTheme.teal.opacity(0.22), AppTheme.teal.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    LineMark(x: .value("时间", pt.t), y: .value("电量", pt.v))
                        .foregroundStyle(AppTheme.teal)
                        .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round))
                }

                if let sel {
                    RuleMark(x: .value("选中", sel.t))
                        .foregroundStyle(AppTheme.teal.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            tooltipPill(
                                time: formattedPointTime(sel, startISO: d.startDate),
                                value: "\(Int(sel.v.rounded()))%",
                                accent: AppTheme.teal
                            )
                        }
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(AppTheme.teal)
                        .symbolSize(55)
                    PointMark(x: .value("选中", sel.t), y: .value("选中值", sel.v))
                        .foregroundStyle(.white)
                        .symbolSize(16)
                }
            }
            .chartXScale(domain: minOffset...(minOffset + totalSpan))
            .chartYScale(domain: yFloor...max(yFloor + 1.0, yCeil))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartXSelection(value: $selectedChartOffset)
            .frame(height: 118)

            // Horizontal battery heating interval bar directly under plot baseline
            if !segments.isEmpty {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color(hex: 0xE5E7EB))
                            .frame(height: 6)
                        ForEach(segments) { seg in
                            let startX = max(0, min(1, seg.startRatio)) * geo.size.width
                            let width = max(4, (max(0, min(1, seg.endRatio)) - max(0, min(1, seg.startRatio))) * geo.size.width)
                            Capsule()
                                .fill(Color(hex: 0xF97316))
                                .frame(width: width, height: 6)
                                .offset(x: startX)
                        }
                    }
                }
                .frame(height: 6)
            }

            if let heaterMin = d.batteryHeaterMin, heaterMin >= 0.5 {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("电池加热 \(Formatters.formatDuration(minutes: heaterMin))")
                        .appFont(size: 11.5, weight: .semibold, design: .rounded)
                        .monospacedDigit()
                }
                .foregroundStyle(Color(hex: 0xEA580C))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(hex: 0xFFF1E6))
                .clipShape(Capsule())
            }
        }
    }

    private func sharedTimeAxis(_ d: ChargeDetail) -> some View {
        let startDate = Formatters.parseISO(d.startDate)
        let endDate = d.endDate.flatMap { Formatters.parseISO($0) }
            ?? startDate?.addingTimeInterval(TimeInterval(max(0, d.durationMin * 60)))
        let midDate: Date? = {
            guard let s = startDate, let e = endDate else { return nil }
            return s.addingTimeInterval(e.timeIntervalSince(s) / 2.0)
        }()

        return HStack {
            Text(startDate.map { Formatters.formatHHMM($0) } ?? "--:--")
            Spacer()
            Text(midDate.map { Formatters.formatHHMM($0) } ?? "--:--")
            Spacer()
            Text(endDate.map { Formatters.formatHHMM($0) } ?? "--:--")
        }
        .appFont(size: 11.5, weight: .medium)
        .foregroundStyle(AppTheme.textSecondary)
        .monospacedDigit()
        .padding(.top, 4)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.black.opacity(0.05))
                .frame(height: 0.7)
        }
    }

    private func nearestPoint(in points: [ChargeChartPoint], to targetT: Int?) -> ChargeChartPoint? {
        guard let targetT, !points.isEmpty else { return nil }
        var low = 0
        var high = points.count - 1
        while low < high {
            let mid = (low + high) / 2
            if points[mid].t < targetT {
                low = mid + 1
            } else {
                high = mid
            }
        }
        if low > 0 && abs(points[low - 1].t - targetT) <= abs(points[low].t - targetT) {
            return points[low - 1]
        }
        return points[low]
    }

    private func formattedPointTime(_ pt: ChargeChartPoint, startISO: String) -> String {
        if let parsed = Formatters.parseISO(pt.ts) {
            return Formatters.formatHHMM(parsed)
        }
        if let start = Formatters.parseISO(startISO) {
            return Formatters.formatHHMM(start.addingTimeInterval(TimeInterval(pt.t)))
        }
        return "\(pt.t / 60)min"
    }

    private func tooltipPill(time: String, value: String, accent: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(accent)
                .frame(width: 6, height: 6)
            Text(time)
                .appFont(size: 10.5, weight: .medium, design: .rounded)
                .foregroundStyle(AppTheme.textSecondary)
            Text(value)
                .appFont(size: 11, weight: .bold, design: .rounded)
                .foregroundStyle(AppTheme.textPrimary)
        }
        .monospacedDigit()
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.white)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(accent.opacity(0.32), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.10), radius: 6, x: 0, y: 2)
    }
}
