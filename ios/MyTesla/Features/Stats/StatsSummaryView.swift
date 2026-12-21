import SwiftUI

struct StatsSummaryView: View {
    @ObservedObject var vm: StatsViewModel

    var body: some View {
        if vm.isLoading && vm.summary == nil {
            ProgressView("加载统计数据...")
                .padding(.vertical, 60)
        } else if let s = vm.summary {
            VStack(spacing: 14) {
                overviewCard(s.overview)
                usageCard(s.usageAndEfficiency)
                costCard(s.costAndCharging)
            }
        } else if let err = vm.errorMessage {
            EmptyStateCard(icon: "chart.bar.xaxis", title: "无法加载统计", subtitle: err)
        }
    }

    // Card 1: 概览 (NO map, NO car illustration, NO 新角落, NO 2026 badge, NO 节省, NO drill-down >)
    private func overviewCard(_ ov: StatsOverview) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("概览")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)

            // Horizontal 2-col: 行驶里程 + 行车能耗
            HStack(spacing: 14) {
                accentMetricColumn(
                    barColor: AppTheme.blue,
                    value: ov.distanceKm >= 100 ? String(format: "%.0f", ov.distanceKm) : String(format: "%.1f", ov.distanceKm),
                    unit: "km",
                    icon: "road.lanes",
                    iconColor: AppTheme.blue,
                    label: "行驶里程"
                )
                accentMetricColumn(
                    barColor: AppTheme.green,
                    value: ov.efficiencyWhKm.map(String.init) ?? "--",
                    unit: "Wh/km",
                    icon: "leaf.fill",
                    iconColor: AppTheme.green,
                    label: "行车能耗"
                )
            }

            Divider()

            // 3-col bottom row: 行程数 | 驾驶时长 | 估算用车成本
            HStack(spacing: 8) {
                smallMetricCell(
                    icon: "point.topleft.down.curvedto.point.bottomright.up",
                    iconColor: AppTheme.blue,
                    value: "\(ov.tripCount) 次",
                    label: "行程数"
                )
                Divider().frame(height: 32)
                smallMetricCell(
                    icon: "clock.fill",
                    iconColor: AppTheme.teal,
                    value: String(format: "%.1fh", ov.durationHours),
                    label: "驾驶时长"
                )
                Divider().frame(height: 32)
                smallMetricCell(
                    icon: "car.fill",
                    iconColor: AppTheme.orange,
                    value: Formatters.formatCurrency(ov.estimatedCost),
                    label: "估算用车成本"
                )
            }

            if let breakdown = ov.categoryBreakdown, !breakdown.isEmpty {
                Divider()
                categoryBreakdownSection(breakdown)
            }
        }
        .appCard()
    }

    private func categoryBreakdownSection(_ items: [CategoryBreakdownItem]) -> some View {
        let totalWeight = max(1, items.map { max(1, $0.pct) }.reduce(0, +))
        return VStack(alignment: .leading, spacing: 9) {
            Text("行程分类")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)

            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(items) { item in
                        let frac = CGFloat(max(1, item.pct)) / CGFloat(totalWeight)
                        Capsule()
                            .fill(categoryColor(for: item.category))
                            .frame(width: max(6, (geo.size.width - CGFloat(max(0, items.count - 1) * 2)) * frac))
                    }
                }
            }
            .frame(height: 8)

            HStack(spacing: 10) {
                ForEach(items) { item in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(categoryColor(for: item.category))
                            .frame(width: 7, height: 7)
                        Text("\(item.label) \(item.pct)%")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(item.distanceKm >= 100 ? String(format: "%.0fkm", item.distanceKm) : String(format: "%.1fkm", item.distanceKm))
                            .font(.system(size: 11, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    if item.id != items.last?.id {
                        Spacer(minLength: 2)
                    }
                }
            }
        }
    }

    private func categoryColor(for category: String) -> Color {
        switch category {
        case "commute", "business":
            return Color(hex: 0x4F46E5)
        case "travel":
            return AppTheme.orange
        default:
            return AppTheme.teal
        }
    }

    // Card 2: 用车与能耗 (pure summary, NO drill-down >)
    private func usageCard(_ u: StatsUsageAndEfficiency) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("用车与能耗")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)

            HStack(spacing: 14) {
                accentMetricColumn(
                    barColor: AppTheme.teal,
                    value: u.rangeAchievementPct.map(String.init) ?? "--",
                    unit: "%",
                    icon: "gauge.with.dots.needle.67percent",
                    iconColor: AppTheme.teal,
                    label: "续航达成率"
                )
                accentMetricColumn(
                    barColor: AppTheme.cyan,
                    value: u.avgSpeedKmh.map { String(format: "%.1f", $0) } ?? "--",
                    unit: "km/h",
                    icon: "speedometer",
                    iconColor: AppTheme.cyan,
                    label: "平均速度"
                )
            }

            Divider()

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                gridStat(icon: "bolt.fill", color: AppTheme.green, value: u.totalEnergyKwh.map { String(format: "%.1f kWh", $0) } ?? "--", label: "总行车耗电")
                gridStat(icon: "gauge.with.dots.needle.100percent", color: AppTheme.blue, value: u.maxSpeedKmh.map { "\($0) km/h" } ?? "--", label: "最高车速")
                gridStat(icon: "road.lanes", color: Color(hex: 0x4F46E5), value: u.avgTripDistanceKm.map { String(format: "%.1f km", $0) } ?? "--", label: "单次平均里程")
                gridStat(icon: "arrow.uturn.left.circle.fill", color: AppTheme.purple, value: String(format: "%.1f kWh/100km", u.regenKwhPer100km), label: "动能回收")
                gridStat(icon: "p.circle.fill", color: AppTheme.teal, value: String(format: "%.1f km", u.parkingRangeLossKm), label: "停车续航损失")
                gridStat(icon: "arrow.down.right", color: AppTheme.orange, value: String(format: "%.1f km/24h", u.dailyParkingLossKm), label: "日均停车损失")
            }
        }
        .appCard()
    }

    // Card 3: 成本与充电 (NO 静置耗电偏高 badge, 设置停车费用 > opens quick manual fee sheet!)
    private func costCard(_ c: StatsCostAndCharging) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("成本与充电")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)

            HStack(spacing: 14) {
                accentMetricColumn(
                    barColor: AppTheme.green,
                    value: c.chargingCost.map { String(format: "¥%.2f", $0) } ?? "--",
                    unit: "",
                    icon: "bolt.circle.fill",
                    iconColor: AppTheme.green,
                    label: "充电费用"
                )
                accentMetricColumn(
                    barColor: AppTheme.cyan,
                    value: c.avgPrice.map { String(format: "¥%.2f", $0) } ?? "--",
                    unit: "/kWh",
                    icon: "bolt.fill",
                    iconColor: AppTheme.cyan,
                    label: "平均电价"
                )
            }

            Divider()

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                gridStat(icon: "bolt.fill", color: AppTheme.amber, value: c.chargeCount.map { "\($0) 次" } ?? "-- 次", label: "充电次数")
                gridStat(icon: "battery.100percent.bolt", color: AppTheme.green, value: c.chargeEnergyKwh.map { String(format: "%.1f kWh", $0) } ?? "-- kWh", label: "充电电量")
                gridStat(icon: "clock.fill", color: AppTheme.teal, value: c.chargeDurationMin.map { Formatters.formatDuration(minutes: $0) } ?? "--", label: "累计充电时长")
                gridStat(icon: "bolt.horizontal.fill", color: AppTheme.blue, value: chargeTypeMixText(dcPct: c.dcChargePct), label: "快充 / 慢充")
                gridStat(icon: "p.circle.fill", color: AppTheme.blue, value: Formatters.formatCurrency(c.parkingFee), label: "停车费")
                gridStat(
                    icon: "gauge",
                    color: AppTheme.orange,
                    value: (c.costPerKm ?? c.costPer100km.map { $0 / 100.0 }).map { String(format: "¥%.2f /km", $0) } ?? "-- /km",
                    label: "单公里成本"
                )
            }
        }
        .appCard()
    }

    private func chargeTypeMixText(dcPct: Int?) -> String {
        guard let dcPct else { return "--" }
        if dcPct >= 100 { return "快充 100%" }
        if dcPct <= 0 { return "慢充 100%" }
        return "快 \(dcPct)% / 慢 \(100 - dcPct)%"
    }

    private func accentMetricColumn(barColor: Color, value: String, unit: String, icon: String, iconColor: Color, label: String) -> some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(barColor)
                .frame(width: 3.5, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .numericFont(size: 24)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                        .foregroundStyle(iconColor)
                    Text(label)
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func smallMetricCell(icon: String, iconColor: Color, value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                    .foregroundStyle(iconColor)
                Text(value)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func gridStat(icon: String, color: Color, value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(color)
                Text(value)
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
