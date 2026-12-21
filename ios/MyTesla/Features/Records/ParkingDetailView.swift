import SwiftUI
import MapKit

struct ParkingDetailView: View {
    let parkingKey: String

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: ParkingDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var mutationError: String?
    @State private var showFeeSheet = false
    @State private var isPrivateMode = false

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageBackground.ignoresSafeArea()

            if isLoading && detail == nil {
                ProgressView("加载停车复盘...")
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

                            locationCard(d)
                            sleepGanttCard(d)
                            dropAndCompanionCard(d)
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

            // Floating top navigation overlay: left < back ONLY (consistent with DriveDetailView & ChargeDetailView)
            HStack {
                LiquidGlassCircleButton(systemName: "chevron.left") { dismiss() }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showFeeSheet) {
            if let d = detail {
                FeeEditSheet(
                    title: "设置停车费用",
                    subtitle: d.address,
                    initialAmount: d.feeAmount,
                    presets: [0, 5, 10, 20],
                    helperText: "手动修改后，围栏自动计费将不再覆盖此记录。"
                ) { amount in
                    do {
                        try await appState.apiClient.updateParkingFee(parkingKey: parkingKey, feeAmount: amount)
                        detail?.feeAmount = amount
                        detail?.feeStatus = "manual"
                        detail?.isManualFee = true
                        appState.notifyRecordsChanged()
                        appState.notifyStatsChanged()
                    } catch {
                        mutationError = error.localizedDescription
                    }
                }
            }
        }
        .alert("保存失败", isPresented: Binding(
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

    @ViewBuilder
    private func headerMapSection(_ d: ParkingDetail) -> some View {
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
                                .fill(AppTheme.blue.opacity(0.24))
                                .frame(width: 54, height: 54)
                            Circle()
                                .fill(AppTheme.blue)
                                .frame(width: 36, height: 36)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: 2)
                                )
                                .shadow(color: AppTheme.blue.opacity(0.4), radius: 8, x: 0, y: 4)
                            Text("P")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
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
                Image(systemName: "p.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(AppTheme.blue.opacity(0.45))
            }
            .frame(height: 210)
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await appState.apiClient.fetchParkingDetail(parkingKey: parkingKey)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func locationCard(_ d: ParkingDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(AppTheme.blue).frame(width: 30, height: 30)
                    Text("P").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(isPrivateMode ? "停车地点已隐藏" : d.address)
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                    Text("\(Formatters.formatSectionDate(d.startDate)) · \(Formatters.formatTimeRange(startISO: d.startDate, endISO: d.endDate, isOngoing: d.isOngoing))")
                        .font(.system(size: 12))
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

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Formatters.formatDuration(minutes: d.durationMin))
                        .numericFont(size: 26)
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(d.isOngoing ? "已驻车时长（进行中）" : "总驻车时长")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                let badge = ParkingFeeBadgeStyle.resolve(
                    feeStatus: d.feeStatus,
                    feeAmount: d.feeAmount,
                    isManualFee: d.isManualFee,
                    geofenceId: d.geofenceId,
                    durationMin: d.durationMin
                )
                FeeBadgeButton(
                    text: badge.text,
                    icon: "p.circle.fill",
                    tint: badge.tint,
                    backgroundColor: badge.background,
                    showEditIcon: badge.showEditIcon
                ) {
                    showFeeSheet = true
                }
            }
        }
        .appCard()
    }

    private func sleepGanttCard(_ d: ParkingDetail) -> some View {
        let g = d.sleepGantt
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("休眠过程")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text(g.wakePattern)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.blue.opacity(0.1))
                    .clipShape(Capsule())
            }

            // 3 KPI Summary
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(g.sleepRatePct)%")
                        .numericFont(size: 22)
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("休眠率 (含离线 \(g.offlineRatePct)%)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text(g.timeToSleepMin.map { "\($0)min" } ?? "--")
                        .numericFont(size: 22)
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("入睡耗时")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(g.wakeCount) 次")
                        .numericFont(size: 22)
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("唤醒次数")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Compact 3-lane legend
            HStack(spacing: 12) {
                Spacer()
                ganttLegendItem(color: AppTheme.orange, label: "唤醒")
                ganttLegendItem(color: AppTheme.blue, label: "休眠")
                ganttLegendItem(color: AppTheme.textTertiary, label: "离线")
            }

            // 3-Lane Gantt timeline
            VStack(spacing: 8) {
                ganttLaneRow(label: "唤醒", lane: "wake", color: AppTheme.orange, segments: g.segments)
                ganttLaneRow(label: "休眠", lane: "asleep", color: AppTheme.blue, segments: g.segments)
                ganttLaneRow(label: "离线", lane: "offline", color: AppTheme.textTertiary, segments: g.segments)
            }

            // 3-point time axis labels (start · midpoint · end)
            let startDate = Formatters.parseISO(d.startDate)
            let endDate = d.endDate.flatMap(Formatters.parseISO)
            let effectiveEnd = endDate ?? Date()
            let midDate = startDate.map { $0.addingTimeInterval(effectiveEnd.timeIntervalSince($0) / 2.0) }
            HStack {
                Text(startDate.map(Formatters.formatHHMM) ?? "")
                Spacer()
                Text(midDate.map(Formatters.formatHHMM) ?? "")
                Spacer()
                if let e = endDate {
                    Text(Formatters.formatHHMM(e))
                } else {
                    Text("现在")
                }
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(AppTheme.textSecondary)
            .monospacedDigit()
            .padding(.leading, 38)
        }
        .appCard()
    }

    private func ganttLegendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    private func ganttLaneRow(label: String, lane: String, color: Color, segments: [SleepSegment]) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
                .frame(width: 30, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(AppTheme.metricBoxBackground)
                    ForEach(segments.filter { $0.lane == lane }) { seg in
                        let x = geo.size.width * CGFloat(max(0, min(1, seg.startRatio)))
                        let w = max(3, geo.size.width * CGFloat(max(0, min(1, seg.endRatio - seg.startRatio))))
                        RoundedRectangle(cornerRadius: 5)
                            .fill(color)
                            .frame(width: w, height: 18)
                            .offset(x: x)
                    }
                }
            }
            .frame(height: 18)
        }
    }

    // Drop & companion records (NO sentry pill per Audit & PRD v1.1!)
    private func dropAndCompanionCard(_ d: ParkingDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("掉电与伴随记录")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(d.rangeLossKm.map { String(format: "%.1f km", $0) } ?? "--")
                    .numericFont(size: 26)
                    .foregroundStyle(AppTheme.textPrimary)
                if let loss = d.socLossPct, loss > 0 {
                    Text("-\(loss)%")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.orange.opacity(0.12))
                        .clipShape(Capsule())
                }
                Spacer()
                Text("续航下降")
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppTheme.textSecondary)
            }

            HStack(spacing: 10) {
                if let t1 = d.tempStartC, let t2 = d.tempEndC {
                    companionPill(
                        icon: "thermometer.medium",
                        color: AppTheme.blue,
                        text: String(format: "室外 %.1f°C → %.1f°C", t1, t2)
                    )
                }
                if d.climateMinutes > 0 {
                    companionPill(
                        icon: "fanblades.fill",
                        color: AppTheme.teal,
                        text: "空调运行 \(d.climateMinutes)min"
                    )
                }
            }
        }
        .appCard()
    }

    private func companionPill(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.1))
        .clipShape(Capsule())
    }
}
