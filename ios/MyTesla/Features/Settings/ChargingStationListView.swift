import SwiftUI
import UIKit

struct ChargingStationListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = SettingsViewModel()

    @State private var actionSheetRule: ChargingStationRule? = nil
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
                            subtitle: "在任意充电记录详情页点击右上角「设分时电价」，即可添加充电站并自动按时段计费。"
                        )
                    }
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.bottom, AppTheme.scrollBottomInset)
                }
                .contentMargins(.top, 54, for: .scrollContent)
                .contentMargins(.top, 54, for: .scrollIndicators)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(vm.chargingStations) { station in
                            stationCard(station)
                        }
                    }
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.bottom, AppTheme.scrollBottomInset)
                }
                .contentMargins(.top, 54, for: .scrollContent)
                .contentMargins(.top, 54, for: .scrollIndicators)
            }

            FloatingStickyHeader(fadeColor: AppTheme.pageBackground) {
                HStack {
                    LiquidGlassCircleButton(systemName: "chevron.left") { dismiss() }
                    Spacer()
                    Text("充电站")
                        .appFont(size: 17, weight: .semibold)
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Color.clear.frame(width: 40, height: 40)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $actionSheetRule) { rule in
            StationActionBottomSheet(
                station: rule,
                onEdit: {
                    actionSheetRule = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                        editingRule = rule
                    }
                },
                onDelete: {
                    actionSheetRule = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                        pendingDeleteRule = rule
                    }
                },
                onCancel: {
                    actionSheetRule = nil
                }
            )
            .presentationDetents([.height(274)])
            .presentationCornerRadius(24)
            .presentationBackground(.clear)
            .presentationDragIndicator(.hidden)
        }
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

    private func stationCard(_ station: ChargingStationRule) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(station.name)
                .appFont(size: 15.5, weight: .bold)
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            TariffScrollChartView(slots: station.slots)
        }
        .appCard(padding: 14)
        .contentShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.38).onEnded { _ in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                actionSheetRule = station
            }
        )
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

// MARK: - Adaptive Horizontal Scrollable 24h Tariff Bar Chart

private struct TariffScrollChartView: View {
    let slots: [ChargingTariffSlot]

    private let maxBarH: CGFloat = 58
    private let plotHeight: CGFloat = 92
    private let axisHeight: CGFloat = 16
    private let barSpacing: CGFloat = 6

    private var nowMinutes: Double {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return Double((comps.hour ?? 0) * 60 + (comps.minute ?? 0))
    }

    var body: some View {
        GeometryReader { geo in
            let availW = max(120, geo.size.width)
            let layout = computeLayout(availableWidth: availW)

            if layout.isScrollable {
                ZStack {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            chartContent(layout: layout, includeScrollIds: true)
                                .padding(.trailing, 4)
                        }
                        .onAppear {
                            if let activeId = layout.activeSlotId {
                                DispatchQueue.main.async {
                                    proxy.scrollTo(activeId.uuidString, anchor: .center)
                                }
                            }
                        }
                    }

                    // Subtle fade edge masks indicating horizontal overflow
                    HStack {
                        LinearGradient(
                            colors: [Color.white.opacity(0.88), Color.white.opacity(0)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 14)
                        Spacer()
                        LinearGradient(
                            colors: [Color.white.opacity(0), Color.white.opacity(0.92)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 20)
                    }
                    .allowsHitTesting(false)
                }
            } else {
                chartContent(layout: layout, includeScrollIds: false)
            }
        }
        .frame(height: plotHeight + 4 + axisHeight)
    }

    private struct SlotBarLayout: Identifiable {
        let id: UUID
        let slot: ChargingTariffSlot
        let width: CGFloat
        let startX: CGFloat
        let barHeight: CGFloat
        let label: String
        let tier: (topColor: Color, bottomColor: Color, textColor: Color)
    }

    private struct ChartLayout {
        let bars: [SlotBarLayout]
        let totalWidth: CGFloat
        let isScrollable: Bool
        let nowX: CGFloat
        let activeSlotId: UUID?
    }

    private func computeLayout(availableWidth: CGFloat) -> ChartLayout {
        let prices = slots.map(\.unitPrice)
        let minP = prices.min() ?? 0
        let maxP = prices.max() ?? 0
        let chartCeil = max(maxP * 1.05, 0.5)

        let totalGap = barSpacing * CGFloat(max(0, slots.count - 1))
        let naturalWidths: [CGFloat] = slots.map { slot in
            let s = formatCompactEdge(slot.startMin)
            let e = formatCompactEdge(slot.endMin)
            let hasMin = s.contains(":") || e.contains(":")
            let minW: CGFloat = hasMin ? 72 : 52
            let spanMin = max(15, min(1440, slot.endMin) - max(0, min(1440, slot.startMin)))
            let spanHours = CGFloat(spanMin) / 60.0
            let natural = max(minW, min(92, minW + max(0, spanHours - 1.0) * 6.5))
            return natural
        }

        let naturalTotal = naturalWidths.reduce(0, +) + totalGap
        let isScrollable = naturalTotal > availableWidth + 0.5

        let finalWidths: [CGFloat]
        if isScrollable || slots.isEmpty {
            finalWidths = naturalWidths
        } else {
            let totalDuration = max(1.0, Double(slots.reduce(0) { $0 + max(15, $1.endMin - $1.startMin) }))
            let usable = max(1, availableWidth - totalGap)
            finalWidths = slots.map { slot in
                let dur = Double(max(15, slot.endMin - slot.startMin))
                return max(44, usable * CGFloat(dur / totalDuration))
            }
        }

        var bars: [SlotBarLayout] = []
        var cursorX: CGFloat = 0
        var nowX: CGFloat = 0
        var activeSlotId: UUID? = slots.last?.id
        let curMin = nowMinutes

        for (idx, slot) in slots.enumerated() {
            let w = finalWidths[idx]
            let sStr = formatCompactEdge(slot.startMin)
            let eStr = formatCompactEdge(slot.endMin)
            let tier = tariffTier(price: slot.unitPrice, minP: minP, maxP: maxP)
            let hRatio: CGFloat = (maxP - minP < 0.01)
                ? 0.58
                : CGFloat(0.36 + 0.64 * (slot.unitPrice / chartCeil))
            let barH = max(20, maxBarH * hRatio)

            bars.append(
                SlotBarLayout(
                    id: slot.id,
                    slot: slot,
                    width: w,
                    startX: cursorX,
                    barHeight: barH,
                    label: "\(sStr)-\(eStr)",
                    tier: tier
                )
            )

            let sMin = Double(max(0, min(1440, slot.startMin)))
            let eMin = max(sMin + 1.0, Double(min(1440, slot.endMin)))
            if curMin >= sMin && curMin < eMin {
                let frac = CGFloat((curMin - sMin) / (eMin - sMin))
                nowX = cursorX + w * frac
                activeSlotId = slot.id
            } else if idx == slots.count - 1 && curMin >= eMin {
                nowX = cursorX + w - 4
                activeSlotId = slot.id
            }

            cursorX += w + (idx < slots.count - 1 ? barSpacing : 0)
        }

        let totalW = isScrollable ? cursorX : max(cursorX, availableWidth)
        return ChartLayout(
            bars: bars,
            totalWidth: totalW,
            isScrollable: isScrollable,
            nowX: max(2, min(totalW - 2, nowX)),
            activeSlotId: activeSlotId
        )
    }

    private func chartContent(layout: ChartLayout, includeScrollIds: Bool) -> some View {
        let pillCenterX = min(max(20, layout.nowX), max(20, layout.totalWidth - 20))
        return VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .bottomLeading) {
                // Subtle dashed guide line
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 24))
                    p.addLine(to: CGPoint(x: layout.totalWidth, y: 24))
                }
                .stroke(Color.black.opacity(0.055), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

                // Bars with full un-truncated price labels
                HStack(alignment: .bottom, spacing: barSpacing) {
                    ForEach(layout.bars) { bar in
                        VStack(spacing: 3) {
                            Text(String(format: "¥%.2f", bar.slot.unitPrice))
                                .appFont(size: 10.5, weight: .bold, design: .rounded)
                                .monospacedDigit()
                                .foregroundStyle(bar.tier.textColor)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)

                            UnevenRoundedRectangle(
                                topLeadingRadius: 6,
                                bottomLeadingRadius: 2.5,
                                bottomTrailingRadius: 2.5,
                                topTrailingRadius: 6,
                                style: .continuous
                            )
                            .fill(
                                LinearGradient(
                                    colors: [bar.tier.topColor, bar.tier.bottomColor],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: bar.width, height: bar.barHeight)
                        }
                        .frame(width: bar.width)
                        .id(includeScrollIds ? bar.id.uuidString : "\(bar.id.uuidString)_fit")
                    }
                }

                // Bottom baseline
                Rectangle()
                    .fill(Color.black.opacity(0.08))
                    .frame(width: layout.totalWidth, height: 1)

                // Current time dashed teal pointer ("现在")
                Path { p in
                    p.move(to: CGPoint(x: layout.nowX, y: 14))
                    p.addLine(to: CGPoint(x: layout.nowX, y: plotHeight))
                }
                .stroke(AppTheme.teal, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))

                Text("现在")
                    .appFont(size: 8.5, weight: .bold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(AppTheme.teal)
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.teal.opacity(0.32), radius: 3, x: 0, y: 1)
                    .position(x: pillCenterX, y: 7.5)
            }
            .frame(width: layout.totalWidth, height: plotHeight)

            // Centered single-line interval labels
            HStack(spacing: barSpacing) {
                ForEach(layout.bars) { bar in
                    Text(bar.label)
                        .appFont(size: 9.5, weight: .medium, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(width: bar.width)
                }
            }
            .frame(width: layout.totalWidth, height: axisHeight)
        }
        .frame(width: layout.totalWidth)
    }

    /// Formats whole hours without `:00` (e.g. `0`, `6`, `24`), and includes `:mm` only when non-zero (e.g. `10:30`).
    private func formatCompactEdge(_ minutes: Int) -> String {
        let clamped = max(0, min(1440, minutes))
        let h = clamped / 60
        let m = clamped % 60
        return m == 0 ? "\(h)" : String(format: "%d:%02d", h, m)
    }

    private func tariffTier(price: Double, minP: Double, maxP: Double) -> (topColor: Color, bottomColor: Color, textColor: Color) {
        let span = maxP - minP
        let level: Int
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
}

// MARK: - Long-Press Bottom Action Sheet

private struct StationActionBottomSheet: View {
    let station: ChargingStationRule
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                Capsule()
                    .fill(Color.black.opacity(0.14))
                    .frame(width: 36, height: 4)
                    .padding(.top, 9)
                    .padding(.bottom, 6)

                VStack(spacing: 2) {
                    Text(station.name)
                        .appFont(size: 14.5, weight: .bold)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Text("半径 \(station.radiusM)m · \(station.slots.count) 个分时时段")
                        .appFont(size: 11.5)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

                Divider()

                Button(action: onEdit) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(AppTheme.teal.opacity(0.14))
                                .frame(width: 34, height: 34)
                            Image(systemName: "pencil")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color(hex: 0x0D9488))
                        }
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("编辑")
                                .appFont(size: 15.5, weight: .semibold)
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("修改站点名称、半径或 24 小时分段电价")
                                .appFont(size: 11.5)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactileRowButtonStyle())

                Divider()

                Button(action: onDelete) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(AppTheme.red.opacity(0.12))
                                .frame(width: 34, height: 34)
                            Image(systemName: "trash")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.red)
                        }
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("删除")
                                .appFont(size: 15.5, weight: .semibold)
                                .foregroundStyle(AppTheme.red)
                            Text("删除后历史已记录的充电费用会完整保留")
                                .appFont(size: 11.5)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactileRowButtonStyle())
            }
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: Color.black.opacity(0.14), radius: 20, x: 0, y: 6)

            Button(action: onCancel) {
                Text("取消")
                    .appFont(size: 16, weight: .semibold)
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 3)
            }
            .buttonStyle(TactileCardButtonStyle())
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}
