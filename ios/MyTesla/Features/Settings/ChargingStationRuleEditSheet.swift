import SwiftUI

struct ChargingStationRuleEditSheet: View {
    let existing: ChargingStationRule?
    let prefillName: String?
    let prefillLatitude: Double? // WGS-84
    let prefillLongitude: Double? // WGS-84
    let sampleEnergyKwh: Double?
    let onSaved: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var radiusM: Double = 200
    @State private var slots: [ChargingTariffSlot] = []
    @State private var recalculateHistory: Bool = true
    @State private var isSaving: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var errorMessage: String?

    private let paletteColors: [Color] = [
        AppTheme.teal,
        Color(hex: 0x0EA5E9),
        AppTheme.orange,
        Color(hex: 0xEF4444),
        AppTheme.purple
    ]

    init(
        existing: ChargingStationRule? = nil,
        prefillName: String? = nil,
        prefillLatitude: Double? = nil,
        prefillLongitude: Double? = nil,
        sampleEnergyKwh: Double? = nil,
        onSaved: @escaping () -> Void
    ) {
        self.existing = existing
        self.prefillName = prefillName
        self.prefillLatitude = prefillLatitude
        self.prefillLongitude = prefillLongitude
        self.sampleEnergyKwh = sampleEnergyKwh
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Station info card
                    VStack(alignment: .leading, spacing: 12) {
                        Text("充电站信息")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.textSecondary)

                        TextField("输入充电站名称", text: $name)
                            .font(.system(size: 15, weight: .medium))
                            .padding(12)
                            .background(AppTheme.metricBoxBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(spacing: 4) {
                            HStack {
                                Text("匹配半径")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(AppTheme.textSecondary)
                                Spacer()
                                Text("\(Int(radiusM.rounded())) 米")
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.teal)
                            }
                            Slider(value: $radiusM, in: 50...500, step: 10)
                                .tint(AppTheme.teal)
                        }
                    }
                    .appCard(padding: 14)

                    // 24h visual tariff bar + presets
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("24 小时分时电价")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            if let est = estimatedSampleCost {
                                Text(String(format: "试算 %.1f度 ≈ ¥%.2f", sampleEnergyKwh ?? 0, est))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(AppTheme.teal)
                                    .monospacedDigit()
                            }
                        }

                        // Color-coded 24h bar
                        timelineBar24h

                        // Quick templates
                        HStack(spacing: 8) {
                            templateChip("统一电价") {
                                slots = [
                                    ChargingTariffSlot(startMin: 0, endMin: 1440, energyPrice: 0.65, serviceFee: 0.25, label: "全天")
                                ]
                            }
                            templateChip("峰谷两段") {
                                slots = [
                                    ChargingTariffSlot(startMin: 0, endMin: 480, energyPrice: 0.32, serviceFee: 0.15, label: "谷"),
                                    ChargingTariffSlot(startMin: 480, endMin: 1320, energyPrice: 0.85, serviceFee: 0.20, label: "峰"),
                                    ChargingTariffSlot(startMin: 1320, endMin: 1440, energyPrice: 0.32, serviceFee: 0.15, label: "谷")
                                ]
                            }
                            templateChip("多时多段") {
                                slots = [
                                    ChargingTariffSlot(startMin: 0, endMin: 360, energyPrice: 0.35, serviceFee: 0.15, label: "时段 1"),
                                    ChargingTariffSlot(startMin: 360, endMin: 720, energyPrice: 0.68, serviceFee: 0.20, label: "时段 2"),
                                    ChargingTariffSlot(startMin: 720, endMin: 1080, energyPrice: 0.92, serviceFee: 0.20, label: "时段 3"),
                                    ChargingTariffSlot(startMin: 1080, endMin: 1440, energyPrice: 0.68, serviceFee: 0.15, label: "时段 4")
                                ]
                            }
                        }
                    }
                    .appCard(padding: 14)

                    // Editable slot cards
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("时段明细")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer()
                            Button {
                                addSlot()
                            } label: {
                                Label("添加时段", systemImage: "plus.circle.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(AppTheme.teal)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 4)

                        ForEach(Array(slots.enumerated()), id: \.element.id) { idx, _ in
                            slotEditorRow(index: idx)
                        }
                    }

                    // Recalculate history toggle
                    Toggle(isOn: $recalculateHistory) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("回算该站历史充电费用")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("仅自动填充未手动修改过的历史记录")
                                .font(.system(size: 11.5))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .tint(AppTheme.teal)
                    .appCard(padding: 14)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12.5))
                            .foregroundStyle(AppTheme.red)
                            .padding(.horizontal, 4)
                    }

                    if existing != nil {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Text("删除此充电站规则")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
                .padding(AppTheme.pagePadding)
                .padding(.bottom, 30)
            }
            .background(AppTheme.pageBackground.ignoresSafeArea())
            .navigationTitle(existing == nil ? "设置充电站电价" : "编辑充电站电价")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task { await save() }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty || slots.isEmpty)
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog("删除该充电站规则？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("确认删除", role: .destructive) {
                    Task { await deleteRule() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后历史已算好的电费会保留，后续在此站点充电不再自动计费。")
            }
        }
        .onAppear {
            if let existing {
                name = existing.name
                radiusM = Double(existing.radiusM)
                slots = existing.slots
            } else {
                name = prefillName ?? ""
                radiusM = 200
                slots = [
                    ChargingTariffSlot(startMin: 0, endMin: 480, energyPrice: 0.32, serviceFee: 0.15, label: "谷"),
                    ChargingTariffSlot(startMin: 480, endMin: 1320, energyPrice: 0.85, serviceFee: 0.20, label: "峰"),
                    ChargingTariffSlot(startMin: 1320, endMin: 1440, energyPrice: 0.32, serviceFee: 0.15, label: "谷")
                ]
            }
        }
    }

    private var timelineBar24h: some View {
        VStack(spacing: 5) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(hex: 0xE2E8F0))
                    ForEach(Array(slots.enumerated()), id: \.element.id) { idx, slot in
                        let startFrac = CGFloat(max(0, min(1440, slot.startMin))) / 1440.0
                        let endFrac = CGFloat(max(0, min(1440, slot.endMin))) / 1440.0
                        let widthFrac = endFrac > startFrac ? (endFrac - startFrac) : 0.05
                        RoundedRectangle(cornerRadius: 5)
                            .fill(colorForSlot(index: idx, price: slot.unitPrice))
                            .frame(width: max(6, geo.size.width * widthFrac - 2))
                            .offset(x: geo.size.width * startFrac + 1)
                    }
                }
            }
            .frame(height: 22)

            HStack {
                Text("00:00")
                Spacer()
                Text("06:00")
                Spacer()
                Text("12:00")
                Spacer()
                Text("18:00")
                Spacer()
                Text("24:00")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(AppTheme.textTertiary)
            .monospacedDigit()
        }
    }

    private func colorForSlot(index: Int, price: Double) -> Color {
        if price < 0.55 { return AppTheme.teal }
        if price < 0.85 { return Color(hex: 0x38BDF8) }
        if price < 1.15 { return AppTheme.orange }
        return paletteColors[index % paletteColors.count]
    }

    private func templateChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(AppTheme.teal)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(AppTheme.teal.opacity(0.11))
                .clipShape(Capsule())
        }
        .buttonStyle(TactilePillButtonStyle())
    }

    private func slotEditorRow(index: Int) -> some View {
        let slot = slots[index]
        return VStack(spacing: 10) {
            HStack {
                Circle()
                    .fill(colorForSlot(index: index, price: slot.unitPrice))
                    .frame(width: 9, height: 9)
                TextField("时段标签", text: $slots[index].label)
                    .font(.system(size: 13.5, weight: .semibold))
                    .frame(maxWidth: 88)
                Spacer()
                Text(String(format: "合计 ¥%.2f/度", slot.unitPrice))
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.teal)
                    .monospacedDigit()
                if slots.count > 1 {
                    Button {
                        slots.remove(at: index)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.red.opacity(0.8))
                            .padding(.leading, 8)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                Menu {
                    ForEach(Array(stride(from: 0, through: 1380, by: 30)), id: \.self) { m in
                        Button(ChargingTariffSlot.formatMinutes(m)) { slots[index].startMin = m }
                    }
                } label: {
                    timeBadge(title: "开始", value: ChargingTariffSlot.formatMinutes(slot.startMin))
                }

                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)

                Menu {
                    ForEach(Array(stride(from: 30, through: 1440, by: 30)), id: \.self) { m in
                        Button(ChargingTariffSlot.formatMinutes(m)) { slots[index].endMin = m }
                    }
                } label: {
                    timeBadge(title: "结束", value: ChargingTariffSlot.formatMinutes(slot.endMin))
                }
            }

            HStack(spacing: 10) {
                priceField(label: "电费", value: $slots[index].energyPrice)
                priceField(label: "服务费", value: $slots[index].serviceFee)
            }
        }
        .appCard(padding: 13)
    }

    private func timeBadge(title: String, value: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.textSecondary)
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(AppTheme.metricBoxBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func priceField(label: String, value: Binding<Double>) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.textSecondary)
            Spacer()
            Text("¥")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)
            TextField("0.00", value: value, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .frame(width: 58)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(AppTheme.metricBoxBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var estimatedSampleCost: Double? {
        guard let kwh = sampleEnergyKwh, kwh > 0, !slots.isEmpty else { return nil }
        let avg = slots.map(\.unitPrice).reduce(0, +) / Double(slots.count)
        return (kwh * avg * 100).rounded() / 100
    }

    private func addSlot() {
        let lastEnd = slots.last?.endMin ?? 0
        let newStart = min(1380, lastEnd == 1440 ? 0 : lastEnd)
        let newEnd = min(1440, newStart + 120)
        slots.append(ChargingTariffSlot(startMin: newStart, endMin: newEnd, energyPrice: 0.65, serviceFee: 0.15, label: "时段 \(slots.count + 1)"))
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        let lat = existing?.latitude ?? prefillLatitude ?? 31.2304
        let lon = existing?.longitude ?? prefillLongitude ?? 121.4737
        let payload = ChargingStationRulePayload(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: lat,
            longitude: lon,
            radiusM: max(50, min(1000, Int(radiusM.rounded()))),
            slots: slots,
            recalculateHistory: recalculateHistory
        )
        do {
            if let existing {
                _ = try await appState.apiClient.updateChargingStation(id: existing.id, payload: payload)
            } else {
                _ = try await appState.apiClient.createChargingStation(payload)
            }
            appState.notifyRecordsChanged()
            appState.notifyStatsChanged()
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    private func deleteRule() async {
        guard let existing else { return }
        do {
            try await appState.apiClient.deleteChargingStation(id: existing.id)
            appState.notifyRecordsChanged()
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
