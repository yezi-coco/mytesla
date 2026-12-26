import SwiftUI

private struct SlotScrollBounds: Equatable {
    let minY: CGFloat
    let maxY: CGFloat
}

private struct SlotScrollBoundsKey: PreferenceKey {
    static let defaultValue = SlotScrollBounds(minY: 0, maxY: 0)
    static func reduce(value: inout SlotScrollBounds, nextValue: () -> SlotScrollBounds) {
        value = nextValue()
    }
}

private struct SlotScrollEdgeState: Equatable {
    let showTop: Bool
    let showBottom: Bool
}

private struct SlotScrollBoundsReporter: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
        } else {
            content.background(
                GeometryReader { contentGeo in
                    Color.clear.preference(
                        key: SlotScrollBoundsKey.self,
                        value: SlotScrollBounds(
                            minY: contentGeo.frame(in: .named("slotScrollSpace")).minY,
                            maxY: contentGeo.frame(in: .named("slotScrollSpace")).maxY
                        )
                    )
                }
            )
        }
    }
}

private struct SlotScrollEdgeTracker: ViewModifier {
    let containerHeight: CGFloat
    @Binding var showTopFade: Bool
    @Binding var showBottomFade: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: SlotScrollEdgeState.self) { geo in
                    let showTop = geo.visibleRect.minY > 6
                    let showBottom = geo.contentSize.height > geo.visibleRect.height + 6
                        && geo.visibleRect.maxY < geo.contentSize.height - 6
                    return SlotScrollEdgeState(showTop: showTop, showBottom: showBottom)
                } action: { _, newState in
                    if newState.showTop != showTopFade { showTopFade = newState.showTop }
                    if newState.showBottom != showBottomFade { showBottomFade = newState.showBottom }
                }
        } else {
            content
                .onPreferenceChange(SlotScrollBoundsKey.self) { bounds in
                    let nextTop = bounds.minY < -4
                    let nextBottom = bounds.maxY > containerHeight + 4
                    if nextTop != showTopFade { showTopFade = nextTop }
                    if nextBottom != showBottomFade { showBottomFade = nextBottom }
                }
        }
    }
}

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
    @State private var showRadiusSlider: Bool = false
    @State private var slots: [ChargingTariffSlot] = []
    @State private var recalculateHistory: Bool = true
    @State private var isSaving: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var errorMessage: String?

    @State private var showTopFade: Bool = false
    @State private var showBottomFade: Bool = false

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
            VStack(spacing: 0) {
                // Pinned top tariff summary + clean section header
                VStack(alignment: .leading, spacing: 10) {
                    pinnedSummaryCard

                    HStack(alignment: .center) {
                        Text("时段明细")
                            .appFont(size: 13, weight: .semibold)
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Text("共 \(slots.count) 段")
                            .appFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(AppTheme.textTertiary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.top, 10)
                .padding(.bottom, 6)
                .background(AppTheme.pageBackground)
                .zIndex(2)

                // Scrollable slot cards with dynamic frosted blur edge peeks
                GeometryReader { containerGeo in
                    ZStack {
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(Array(slots.enumerated()), id: \.element.id) { idx, slot in
                                        slotEditorRow(index: idx)
                                            .id(slot.id)
                                    }

                                    addSlotDashedButton {
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                            _ = addSlot()
                                        }
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                                            withAnimation(.easeOut(duration: 0.25)) {
                                                proxy.scrollTo("add-slot-footer", anchor: .bottom)
                                            }
                                        }
                                    }
                                    .id("add-slot-footer")
                                }
                                .padding(.horizontal, AppTheme.pagePadding)
                                .padding(.top, 6)
                                .padding(.bottom, 14)
                                .modifier(SlotScrollBoundsReporter())
                            }
                            .modifier(
                                SlotScrollEdgeTracker(
                                    containerHeight: containerGeo.size.height,
                                    showTopFade: $showTopFade,
                                    showBottomFade: $showBottomFade
                                )
                            )
                        }

                        // Soft progressive frosted blur edges when overflow exists
                        VStack(spacing: 0) {
                            edgeBlurFade(isTop: true)
                                .opacity(showTopFade ? 1 : 0)
                                .animation(.easeOut(duration: 0.18), value: showTopFade)
                            Spacer(minLength: 0)
                            edgeBlurFade(isTop: false)
                                .opacity(showBottomFade ? 1 : 0)
                                .animation(.easeOut(duration: 0.18), value: showBottomFade)
                        }
                        .allowsHitTesting(false)
                    }
                    .coordinateSpace(name: "slotScrollSpace")
                }

                // Fixed bottom footer (never scrolls with time slots)
                VStack(spacing: 8) {
                    Divider()
                        .opacity(0.45)
                        .padding(.horizontal, -AppTheme.pagePadding)

                    Toggle(isOn: $recalculateHistory) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("回算该站历史充电费用")
                                .appFont(size: 14, weight: .medium)
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("仅自动填充未手动修改过的历史记录")
                                .appFont(size: 11)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .tint(AppTheme.teal)
                    .appCard(padding: 12)

                    if let errorMessage {
                        Text(errorMessage)
                            .appFont(size: 12)
                            .foregroundStyle(AppTheme.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }

                    if existing != nil {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Text("删除此充电站规则")
                                .appFont(size: 14.5, weight: .semibold)
                                .foregroundStyle(AppTheme.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(TactilePillButtonStyle())
                    }
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.top, 2)
                .padding(.bottom, 10)
                .background(AppTheme.pageBackground)
                .zIndex(2)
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
                showRadiusSlider = false
            } else {
                name = prefillName ?? ""
                radiusM = 200
                showRadiusSlider = false
                slots = [
                    ChargingTariffSlot(startMin: 0, endMin: 480, energyPrice: 0.32, serviceFee: 0.15, label: "谷"),
                    ChargingTariffSlot(startMin: 480, endMin: 1320, energyPrice: 0.85, serviceFee: 0.20, label: "峰"),
                    ChargingTariffSlot(startMin: 1320, endMin: 1440, energyPrice: 0.32, serviceFee: 0.15, label: "谷")
                ]
            }
        }
    }

    private var pinnedSummaryCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                TextField("输入充电站名称", text: $name)
                    .appFont(size: 14.5, weight: .semibold)
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(AppTheme.metricBoxBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        showRadiusSlider.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("半径 \(Int(radiusM.rounded()))m")
                            .appFont(size: 11.5, weight: .semibold, design: .rounded)
                            .monospacedDigit()
                        Image(systemName: showRadiusSlider ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(AppTheme.teal)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6.5)
                    .background(AppTheme.teal.opacity(0.11))
                    .clipShape(Capsule())
                }
                .buttonStyle(TactilePillButtonStyle())
            }

            if showRadiusSlider {
                VStack(spacing: 2) {
                    Slider(value: $radiusM, in: 50...500, step: 10)
                        .tint(AppTheme.teal)
                    HStack {
                        Text("匹配半径")
                            .appFont(size: 10.5)
                            .foregroundStyle(AppTheme.textTertiary)
                        Spacer()
                        Text("50m ~ 500m")
                            .appFont(size: 10.5)
                            .foregroundStyle(AppTheme.textTertiary)
                            .monospacedDigit()
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HStack {
                Text("24 小时分时电价")
                    .appFont(size: 12.5, weight: .semibold)
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                if let est = estimatedSampleCost {
                    Text(String(format: "试算 %.1f度 ≈ ¥%.2f", sampleEnergyKwh ?? 0, est))
                        .appFont(size: 11, weight: .semibold, design: .rounded)
                        .foregroundStyle(AppTheme.teal)
                        .monospacedDigit()
                }
            }

            timelineBar24h

            HStack(spacing: 8) {
                templateChip("统一电价") {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        slots = [
                            ChargingTariffSlot(startMin: 0, endMin: 1440, energyPrice: 0.65, serviceFee: 0.25, label: "全天")
                        ]
                    }
                }
                templateChip("峰谷两段") {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        slots = [
                            ChargingTariffSlot(startMin: 0, endMin: 480, energyPrice: 0.32, serviceFee: 0.15, label: "谷"),
                            ChargingTariffSlot(startMin: 480, endMin: 1320, energyPrice: 0.85, serviceFee: 0.20, label: "峰"),
                            ChargingTariffSlot(startMin: 1320, endMin: 1440, energyPrice: 0.32, serviceFee: 0.15, label: "谷")
                        ]
                    }
                }
                templateChip("多时多段") {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        slots = [
                            ChargingTariffSlot(startMin: 0, endMin: 360, energyPrice: 0.35, serviceFee: 0.15, label: "时段 1"),
                            ChargingTariffSlot(startMin: 360, endMin: 720, energyPrice: 0.68, serviceFee: 0.20, label: "时段 2"),
                            ChargingTariffSlot(startMin: 720, endMin: 1080, energyPrice: 0.92, serviceFee: 0.20, label: "时段 3"),
                            ChargingTariffSlot(startMin: 1080, endMin: 1440, energyPrice: 0.68, serviceFee: 0.15, label: "时段 4")
                        ]
                    }
                }
            }
        }
        .appCard(padding: 13)
    }

    private func addSlotDashedButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 15.5, weight: .semibold))
                Text("添加时段")
                    .appFont(size: 14.5, weight: .semibold)
            }
            .foregroundStyle(AppTheme.teal)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AppTheme.teal.opacity(0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        AppTheme.teal.opacity(0.46),
                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                    )
            )
        }
        .buttonStyle(TactilePillButtonStyle())
    }

    private func edgeBlurFade(isTop: Bool) -> some View {
        let height: CGFloat = 52
        return ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black.opacity(0.85), location: 0.42),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: isTop ? .top : .bottom,
                        endPoint: isTop ? .bottom : .top
                    )
                )
            LinearGradient(
                stops: [
                    .init(color: AppTheme.pageBackground, location: 0.0),
                    .init(color: AppTheme.pageBackground.opacity(0.76), location: 0.36),
                    .init(color: AppTheme.pageBackground.opacity(0.28), location: 0.72),
                    .init(color: AppTheme.pageBackground.opacity(0.0), location: 1.0)
                ],
                startPoint: isTop ? .top : .bottom,
                endPoint: isTop ? .bottom : .top
            )
        }
        .frame(height: height)
    }

    private var timelineBar24h: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color(hex: 0xE2E8F0))
                    ForEach(Array(slots.enumerated()), id: \.element.id) { idx, slot in
                        let startFrac = CGFloat(max(0, min(1440, slot.startMin))) / 1440.0
                        let endFrac = CGFloat(max(0, min(1440, slot.endMin))) / 1440.0
                        let widthFrac = endFrac > startFrac ? (endFrac - startFrac) : 0.05
                        RoundedRectangle(cornerRadius: 4.5)
                            .fill(colorForSlot(index: idx, price: slot.unitPrice))
                            .frame(width: max(6, geo.size.width * widthFrac - 2))
                            .offset(x: geo.size.width * startFrac + 1)
                    }
                }
            }
            .frame(height: 18)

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
            .appFont(size: 9.5, weight: .medium)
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
                .appFont(size: 12, weight: .semibold)
                .foregroundStyle(AppTheme.teal)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6.5)
                .background(AppTheme.teal.opacity(0.11))
                .clipShape(Capsule())
        }
        .buttonStyle(TactilePillButtonStyle())
    }

    private func slotEditorRow(index: Int) -> some View {
        let slot = slots[index]
        return VStack(spacing: 9) {
            HStack {
                Circle()
                    .fill(colorForSlot(index: index, price: slot.unitPrice))
                    .frame(width: 8.5, height: 8.5)
                TextField("时段标签", text: $slots[index].label)
                    .appFont(size: 13.5, weight: .semibold)
                    .frame(maxWidth: 88)
                Spacer()
                Text(String(format: "合计 ¥%.2f/度", slot.unitPrice))
                    .appFont(size: 12.5, weight: .bold, design: .rounded)
                    .foregroundStyle(AppTheme.teal)
                    .monospacedDigit()
                if slots.count > 1 {
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            _ = slots.remove(at: index)
                        }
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
        .appCard(padding: 12)
    }

    private func timeBadge(title: String, value: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .appFont(size: 11)
                .foregroundStyle(AppTheme.textSecondary)
            Text(value)
                .appFont(size: 13.5, weight: .semibold, design: .rounded)
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6.5)
        .background(AppTheme.metricBoxBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func priceField(label: String, value: Binding<Double>) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .appFont(size: 12)
                .foregroundStyle(AppTheme.textSecondary)
            Spacer()
            Text("¥")
                .appFont(size: 12.5, weight: .semibold)
                .foregroundStyle(AppTheme.textSecondary)
            TextField("0.00", value: value, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .appFont(size: 14, weight: .bold, design: .rounded)
                .monospacedDigit()
                .frame(width: 58)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .background(AppTheme.metricBoxBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var estimatedSampleCost: Double? {
        guard let kwh = sampleEnergyKwh, kwh > 0, !slots.isEmpty else { return nil }
        let avg = slots.map(\.unitPrice).reduce(0, +) / Double(slots.count)
        return (kwh * avg * 100).rounded() / 100
    }

    @discardableResult
    private func addSlot() -> UUID {
        let lastEnd = slots.last?.endMin ?? 0
        let newStart = min(1380, lastEnd == 1440 ? 0 : lastEnd)
        let newEnd = min(1440, newStart + 120)
        let newSlot = ChargingTariffSlot(
            startMin: newStart,
            endMin: newEnd,
            energyPrice: 0.65,
            serviceFee: 0.15,
            label: "时段 \(slots.count + 1)"
        )
        slots.append(newSlot)
        return newSlot.id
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
