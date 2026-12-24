import SwiftUI

struct CalendarShareSheet: View {
    let api: APIClient

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appFontConfig) private var fontConfig
    @State private var isYearMode = false
    @State private var year: Int = Calendar.current.component(.year, from: Date())
    @State private var month: Int = Calendar.current.component(.month, from: Date())
    @State private var monthData: CalendarMonthResponse?
    @State private var yearData: CalendarYearResponse?
    @State private var toastMessage: String?
    @State private var shareImage: UIImage?
    @State private var showActivity = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                AppTheme.pageBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        // < 月 / 年 > switcher
                        HStack(spacing: 12) {
                            Button { shift(-1) } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(width: 34, height: 34)
                                    .background(Color.white)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)

                            Picker("模式", selection: $isYearMode) {
                                Text("月").tag(false)
                                Text("年").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 120)

                            Button { shift(1) } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(width: 34, height: 34)
                                    .background(Color.white)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 8)

                        // Poster preview
                        posterContent
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: Color.black.opacity(0.08), radius: 16, x: 0, y: 6)
                            .padding(.horizontal, 18)

                        // Actions
                        HStack(spacing: 12) {
                            Button {
                                Task { await saveToPhotos() }
                            } label: {
                                Label("保存到相册", systemImage: "square.and.arrow.down")
                                    .appFont(size: 14.5, weight: .semibold)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(AppTheme.blue)
                                    .clipShape(Capsule())
                            }
                            Button {
                                if let img = PhotoSaver.renderImage(from: posterContent.frame(width: 360).environment(\.appFontConfig, fontConfig), scale: 3.0) {
                                    shareImage = img
                                    showActivity = true
                                }
                            } label: {
                                Label("分享", systemImage: "square.and.arrow.up")
                                    .appFont(size: 14.5, weight: .semibold)
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Color.white)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(AppTheme.divider, lineWidth: 1))
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 26)
                    }
                }

                if let toastMessage {
                    Text(toastMessage)
                        .appFont(size: 13.5, weight: .semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.82))
                        .clipShape(Capsule())
                        .padding(.bottom, 24)
                }
            }
            .navigationTitle("分享日历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Top-right intentionally EMPTY (7A-1: layer toggle removed!)
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showActivity) {
            if let shareImage { ActivityShareSheet(items: [shareImage]) }
        }
        .task { await reload() }
        .onChange(of: isYearMode) { _, _ in Task { await reload() } }
    }

    @ViewBuilder
    private var posterContent: some View {
        if isYearMode {
            yearPoster
        } else {
            monthPoster
        }
    }

    private var monthPoster: some View {
        let days = monthData?.days ?? []
        let dayMap = Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0.distanceKm) })
        let maxDist = max(1.0, days.map(\.distanceKm).max() ?? 1.0)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(year)年\(month)月")
                        .appFont(size: 20, weight: .bold)
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("出行里程日历")
                        .appFont(size: 12)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                Text(String(format: "%.1f km", monthData?.totalDistanceKm ?? 0))
                    .numericFont(size: 22)
                    .foregroundStyle(AppTheme.blue)
            }

            let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 7)
            let weekdayLabels = ["一", "二", "三", "四", "五", "六", "日"]
            let gridInfo = monthGridInfo(year: year, month: month)
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(weekdayLabels, id: \.self) { lbl in
                    Text(lbl)
                        .appFont(size: 10, weight: .semibold)
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(height: 16)
                }
                ForEach(0..<gridInfo.leadingBlanks, id: \.self) { i in
                    Color.clear
                        .frame(height: 30)
                        .id("blank_\(i)")
                }
                ForEach(1...gridInfo.daysInMonth, id: \.self) { d in
                    let key = String(format: "%04d-%02d-%02d", year, month, d)
                    let dist = dayMap[key] ?? 0
                    let intensity = dist > 0 ? min(1.0, 0.25 + 0.75 * (dist / maxDist)) : 0
                    RoundedRectangle(cornerRadius: 6)
                        .fill(dist > 0 ? AppTheme.blue.opacity(intensity) : Color(hex: 0xF1F5F9))
                        .frame(height: 30)
                        .overlay(
                            Text("\(d)")
                                .appFont(size: 10, weight: .semibold, design: .rounded)
                                .foregroundStyle(dist > maxDist * 0.45 ? .white : AppTheme.textSecondary)
                        )
                }
            }

            Divider()

            HStack {
                posterKPI("日均", String(format: "%.1f km", monthData?.avgDailyDistanceKm ?? 0))
                posterKPI("能耗", (monthData?.displayEfficiencyKwh100km).map { String(format: "%.1f kWh/100km", $0) } ?? "--")
                posterKPI("行程数", "\(monthData?.tripCount ?? 0) 次")
            }
        }
        .padding(18)
        .background(Color.white)
    }

    private func monthGridInfo(year: Int, month: Int) -> (daysInMonth: Int, leadingBlanks: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        guard let first = cal.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = cal.range(of: .day, in: .month, for: first) else {
            return (30, 0)
        }
        let weekday = cal.component(.weekday, from: first)
        return (range.count, (weekday + 5) % 7)
    }

    private var yearPoster: some View {
        let months = yearData?.months ?? (1...12).map { CalendarMonthSummaryItem(month: $0, distanceKm: 0, trips: 0) }
        let maxDist = max(1.0, months.map(\.distanceKm).max() ?? 1.0)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(year) 年度")
                        .appFont(size: 20, weight: .bold)
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("月度里程汇总")
                        .appFont(size: 12)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                Text(String(format: "%.1f km", yearData?.totalDistanceKm ?? 0))
                    .numericFont(size: 22)
                    .foregroundStyle(AppTheme.blue)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(months) { m in
                    let ratio = min(1.0, m.distanceKm / maxDist)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(m.month)月")
                            .appFont(size: 12, weight: .semibold)
                            .foregroundStyle(AppTheme.textPrimary)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xF1F5F9))
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(
                                        LinearGradient(
                                            colors: [AppTheme.skyBlue, AppTheme.blue],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: m.distanceKm > 0 ? max(8, g.size.width * CGFloat(ratio)) : 0)
                            }
                        }
                        .frame(height: 10)
                        Text(m.distanceKm > 0 ? String(format: "%.1f km", m.distanceKm) : "--")
                            .appFont(size: 10.5, weight: .medium, design: .rounded)
                            .foregroundStyle(AppTheme.textSecondary)
                            .monospacedDigit()
                    }
                    .padding(10)
                    .background(Color(hex: 0xF8FAFC))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Divider()

            HStack {
                posterKPI("总里程", String(format: "%.1f km", yearData?.totalDistanceKm ?? 0))
                posterKPI("能耗", (yearData?.displayEfficiencyKwh100km).map { String(format: "%.1f kWh/100km", $0) } ?? "--")
                posterKPI("行程数", "\(yearData?.tripCount ?? 0) 次")
            }
        }
        .padding(18)
        .background(Color.white)
    }

    private func posterKPI(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .appFont(size: 14.5, weight: .bold, design: .rounded)
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
            Text(label)
                .appFont(size: 11)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func shift(_ step: Int) {
        if isYearMode {
            year += step
        } else {
            month += step
            if month > 12 { month = 1; year += 1 }
            if month < 1 { month = 12; year -= 1 }
        }
        Task { await reload() }
    }

    private func reload() async {
        if isYearMode {
            yearData = try? await api.fetchCalendarYear(year: year)
        } else {
            monthData = try? await api.fetchCalendarMonth(year: year, month: month)
        }
    }

    private func saveToPhotos() async {
        guard let img = PhotoSaver.renderImage(from: posterContent.frame(width: 360), scale: 3.0) else { return }
        let res = await PhotoSaver.saveToLibrary(img)
        withAnimation {
            switch res {
            case .success: toastMessage = "已保存日历海报到相册"
            case .failure(let err): toastMessage = err.localizedDescription
            }
        }
        try? await Task.sleep(nanoseconds: 2_200_000_000)
        withAnimation { toastMessage = nil }
    }
}
