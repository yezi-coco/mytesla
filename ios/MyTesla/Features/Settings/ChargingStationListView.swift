import SwiftUI

struct ChargingStationListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = SettingsViewModel()

    @State private var editingRule: ChargingStationRule? = nil
    @State private var pendingDeleteRule: ChargingStationRule? = nil
    @State private var mutationError: String? = nil

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageBackground.ignoresSafeArea()

            if vm.isLoading && vm.chargingStations.isEmpty {
                ProgressView("加载充电站...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vm.chargingStations.isEmpty {
                ScrollView {
                    VStack(spacing: 14) {
                        EmptyStateCard(
                            icon: "bolt.circle",
                            title: "暂无已配置的充电站",
                            subtitle: "当你在同一充电站充电 ≥ 2 次时，「记录」页顶部会自动提醒你设置分时电价。"
                        )
                        footerNote
                    }
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.bottom, AppTheme.scrollBottomInset)
                }
                .contentMargins(.top, 54, for: .scrollContent)
                .contentMargins(.top, 54, for: .scrollIndicators)
            } else {
                List {
                    ForEach(vm.chargingStations) { station in
                        stationCard(station)
                            .listRowInsets(EdgeInsets(top: 6, leading: AppTheme.pagePadding, bottom: 6, trailing: AppTheme.pagePadding))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button {
                                    pendingDeleteRule = station
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                .tint(AppTheme.red)

                                Button {
                                    editingRule = station
                                } label: {
                                    Label("编辑", systemImage: "pencil")
                                }
                                .tint(AppTheme.teal)
                            }
                    }

                    footerNote
                        .listRowInsets(EdgeInsets(top: 10, leading: AppTheme.pagePadding, bottom: AppTheme.scrollBottomInset, trailing: AppTheme.pagePadding))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(AppTheme.pageBackground)
                .contentMargins(.top, 54, for: .scrollContent)
                .contentMargins(.top, 54, for: .scrollIndicators)
            }

            FloatingStickyHeader(fadeColor: AppTheme.pageBackground) {
                HStack {
                    LiquidGlassCircleButton(systemName: "chevron.left") { dismiss() }
                    Spacer()
                    Text("充电站")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Color.clear.frame(width: 40, height: 40)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $editingRule) { rule in
            ChargingStationRuleEditSheet(existing: rule) {
                Task { await vm.loadChargingStations(api: appState.apiClient) }
            }
        }
        .confirmationDialog(
            "删除该充电站规则？",
            isPresented: Binding(
                get: { pendingDeleteRule != nil },
                set: { if !$0 { pendingDeleteRule = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("确认删除", role: .destructive) {
                if let rule = pendingDeleteRule {
                    Task { await deleteStation(rule) }
                }
            }
            Button("取消", role: .cancel) {
                pendingDeleteRule = nil
            }
        } message: {
            Text("删除后历史已记录的充电费用会完整保留，后续在此站点充电不再自动计费。")
        }
        .alert(
            "操作失败",
            isPresented: Binding(
                get: { mutationError != nil },
                set: { if !$0 { mutationError = nil } }
            )
        ) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(mutationError ?? "")
        }
        .task { await vm.loadChargingStations(api: appState.apiClient) }
    }

    private var footerNote: some View {
        Text("说明：左滑卡片可编辑分时规则或删除（删除不影响历史充电费用记录）。")
            .font(.system(size: 12))
            .foregroundStyle(AppTheme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
    }

    private func stationCard(_ station: ChargingStationRule) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(station.name)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Text("半径 \(station.radiusM)m")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppTheme.metricBoxBackground)
                    .clipShape(Capsule())
                Spacer(minLength: 0)
            }

            Divider()

            tariffChart24h(slots: station.slots)
        }
        .appCard(padding: 14)
    }

    private func tariffChart24h(slots: [ChargingTariffSlot]) -> some View {
        let prices = slots.map(\.unitPrice)
        let minP = prices.min() ?? 0
        let maxP = prices.max() ?? 0
        let chartCeil = max(maxP * 1.05, 0.5)
        let maxBarH: CGFloat = 56
        let plotHeight: CGFloat = maxBarH + 26
        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let nowMin = CGFloat((comps.hour ?? 0) * 60 + (comps.minute ?? 0))

        let needsTwoLineAxis = slots.contains { slot in
            let spanFrac = Double(max(0, min(1440, slot.endMin)) - max(0, min(1440, slot.startMin))) / 1440.0
            let s = formatCompactEdge(slot.startMin)
            let e = formatCompactEdge(slot.endMin)
            return (s.contains(":") || e.contains(":")) && spanFrac < 0.19
        }
        let axisHeight: CGFloat = needsTwoLineAxis ? 24 : 14

        return VStack(spacing: 4) {
            GeometryReader { geo in
                let totalW = geo.size.width
                let nowX = max(0, min(totalW, (nowMin / 1440.0) * totalW))
                let pillCenterX = min(max(18, nowX), max(18, totalW - 18))

                ZStack(alignment: .bottomLeading) {
                    // Subtle dashed grid line
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 18))
                        p.addLine(to: CGPoint(x: totalW, y: 18))
                    }
                    .stroke(Color.black.opacity(0.055), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

                    // Stepped colored tariff bars
                    ForEach(slots) { slot in
                        let startFrac = CGFloat(max(0, min(1440, slot.startMin))) / 1440.0
                        let endFrac = CGFloat(max(0, min(1440, slot.endMin))) / 1440.0
                        let spanFrac = max(0.02, endFrac - startFrac)
                        let rawW = spanFrac * totalW
                        let barW = max(6, rawW - 3)
                        let leftX = startFrac * totalW + 1.5
                        let tier = tariffTier(price: slot.unitPrice, minP: minP, maxP: maxP)
                        let hRatio: CGFloat = (maxP - minP < 0.01)
                            ? 0.58
                            : CGFloat(0.34 + 0.66 * (slot.unitPrice / chartCeil))
                        let barH = max(16, maxBarH * hRatio)

                        VStack(spacing: 2.5) {
                            Text(String(format: "¥%.2f", slot.unitPrice))
                                .font(.system(size: spanFrac < 0.12 ? 9 : 10, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(tier.textColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            UnevenRoundedRectangle(
                                topLeadingRadius: 6,
                                bottomLeadingRadius: 2.5,
                                bottomTrailingRadius: 2.5,
                                topTrailingRadius: 6,
                                style: .continuous
                            )
                            .fill(
                                LinearGradient(
                                    colors: [tier.topColor, tier.bottomColor],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(height: barH)
                        }
                        .frame(width: barW)
                        .position(x: leftX + barW / 2, y: plotHeight - (barH + 14.5) / 2)
                    }

                    // Bottom baseline
                    Rectangle()
                        .fill(Color.black.opacity(0.08))
                        .frame(width: totalW, height: 1)

                    // Current time dashed pointer ("现在")
                    Path { p in
                        p.move(to: CGPoint(x: nowX, y: 12))
                        p.addLine(to: CGPoint(x: nowX, y: plotHeight))
                    }
                    .stroke(AppTheme.teal, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))

                    Text("现在")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(AppTheme.teal)
                        .clipShape(Capsule())
                        .shadow(color: AppTheme.teal.opacity(0.3), radius: 3, x: 0, y: 1)
                        .position(x: pillCenterX, y: 6.5)
                }
            }
            .frame(height: plotHeight)

            // Style A: Per-bar centered interval labels (hours only unless minutes are present)
            GeometryReader { geo in
                let totalW = geo.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(slots) { slot in
                        let startFrac = CGFloat(max(0, min(1440, slot.startMin))) / 1440.0
                        let endFrac = CGFloat(max(0, min(1440, slot.endMin))) / 1440.0
                        let spanFrac = max(0.02, endFrac - startFrac)
                        let width = spanFrac * totalW
                        let centerX = startFrac * totalW + width / 2
                        let startStr = formatCompactEdge(slot.startMin)
                        let endStr = formatCompactEdge(slot.endMin)
                        let hasMin = startStr.contains(":") || endStr.contains(":")
                        let wrap = hasMin && Double(spanFrac) < 0.19

                        Group {
                            if wrap {
                                Text("\(startStr)-\n\(endStr)")
                                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                                    .multilineTextAlignment(.center)
                                    .lineSpacing(0.5)
                            } else {
                                Text("\(startStr)-\(endStr)")
                                    .font(.system(size: spanFrac < 0.12 ? 8.5 : 9.5, weight: .medium, design: .rounded))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: width)
                        .position(x: centerX, y: axisHeight / 2)
                    }
                }
            }
            .frame(height: axisHeight)
        }
    }

    /// Formats whole hours without `:00` (e.g. `0`, `6`, `24`), and includes `:mm` only when non-zero (e.g. `8:30`).
    private func formatCompactEdge(_ minutes: Int) -> String {
        let clamped = max(0, min(1440, minutes))
        let h = clamped / 60
        let m = clamped % 60
        return m == 0 ? "\(h)" : String(format: "%d:%02d", h, m)
    }

    private func tariffTier(price: Double, minP: Double, maxP: Double) -> (topColor: Color, bottomColor: Color, textColor: Color) {
        let span = maxP - minP
        let level: Int // 0=cheap(green), 1=mid(orange), 2=high(red)
        if span < 0.01 {
            if price <= 0.75 {
                level = 0
            } else if price <= 1.20 {
                level = 1
            } else {
                level = 2
            }
        } else {
            let r = (price - minP) / span
            if r <= 0.33 {
                level = 0
            } else if r <= 0.67 {
                level = 1
            } else {
                level = 2
            }
        }

        switch level {
        case 0:
            return (Color(hex: 0x10B981), Color(hex: 0x6EE7B7), Color(hex: 0x047857))
        case 1:
            return (Color(hex: 0xF59E0B), Color(hex: 0xFCD34D), Color(hex: 0xB45309))
        default:
            return (Color(hex: 0xEF4444), Color(hex: 0xFCA5A5), Color(hex: 0xB91C1C))
        }
    }

    private func deleteStation(_ rule: ChargingStationRule) async {
        pendingDeleteRule = nil
        do {
            try await appState.apiClient.deleteChargingStation(id: rule.id)
            appState.notifyRecordsChanged()
            await vm.loadChargingStations(api: appState.apiClient)
        } catch {
            mutationError = error.localizedDescription
        }
    }
}
