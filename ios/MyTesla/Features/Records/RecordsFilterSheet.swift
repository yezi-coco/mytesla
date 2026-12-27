import SwiftUI

struct RecordsFilterSheet: View {
    @ObservedObject var vm: RecordsViewModel
    let onApply: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draftType: RecordTypeFilter = .all
    @State private var draftPeriod: DatePeriodPreset = .last30d
    @State private var draftUseCustom: Bool = false
    @State private var draftStart: Date = Date()
    @State private var draftEnd: Date = Date()
    @State private var draftCategory: String? = nil
    @State private var showCustomPickers: Bool = false

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    private let categoryOptions: [(key: String?, title: String, icon: String)] = [
        (nil, "全部", "square.grid.2x2"),
        ("uncategorized", "待分类", "tag.slash"),
        ("commute", "通勤", "briefcase.fill"),
        ("personal", "个人", "person.fill"),
        ("travel", "旅游", "suitcase.rolling.fill")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // 记录类型
                    VStack(alignment: .leading, spacing: 10) {
                        Text("记录类型")
                            .appFont(size: 13.5, weight: .semibold)
                            .foregroundStyle(AppTheme.textSecondary)

                        HStack(spacing: 8) {
                            ForEach(RecordTypeFilter.allCases) { type in
                                let active = draftType == type
                                Button {
                                    draftType = type
                                    if type == .charge || type == .parking {
                                        draftCategory = nil
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: type.icon)
                                            .font(.system(size: 12, weight: .semibold))
                                        Text(type.title)
                                            .appFont(size: 13, weight: .semibold)
                                    }
                                    .foregroundStyle(active ? .white : AppTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(active ? AppTheme.blue : AppTheme.metricBoxBackground)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(TactilePillButtonStyle())
                            }
                        }
                    }

                    // 日期 (no 行程筛选, no 地点筛选 per PRD v1.1!)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("日期")
                            .appFont(size: 13.5, weight: .semibold)
                            .foregroundStyle(AppTheme.textSecondary)

                        LazyVGrid(columns: gridColumns, spacing: 8) {
                            ForEach(DatePeriodPreset.allCases) { preset in
                                let active = !draftUseCustom && draftPeriod == preset
                                Button {
                                    draftUseCustom = false
                                    draftPeriod = preset
                                    showCustomPickers = false
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: preset.icon)
                                            .font(.system(size: 11.5))
                                        Text(preset.title)
                                            .appFont(size: 12.5, weight: .medium)
                                    }
                                    .foregroundStyle(active ? .white : AppTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(active ? AppTheme.blue : AppTheme.metricBoxBackground)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(TactilePillButtonStyle())
                            }
                        }

                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showCustomPickers.toggle()
                                if showCustomPickers { draftUseCustom = true }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "calendar")
                                    .foregroundStyle(AppTheme.blue)
                                Text("自定义日期")
                                    .appFont(size: 14, weight: .medium)
                                    .foregroundStyle(AppTheme.textPrimary)
                                Spacer()
                                Image(systemName: showCustomPickers ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(AppTheme.metricBoxBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        if showCustomPickers {
                            VStack(spacing: 10) {
                                DatePicker("开始日期", selection: $draftStart, displayedComponents: .date)
                                DatePicker("结束日期", selection: $draftEnd, in: draftStart..., displayedComponents: .date)
                            }
                            .padding(12)
                            .background(AppTheme.metricBoxBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }

                    // 分类
                    VStack(alignment: .leading, spacing: 10) {
                        Text("分类")
                            .appFont(size: 13.5, weight: .semibold)
                            .foregroundStyle(AppTheme.textSecondary)

                        LazyVGrid(columns: gridColumns, spacing: 8) {
                            ForEach(Array(categoryOptions.enumerated()), id: \.offset) { _, option in
                                categoryButton(key: option.key, title: option.title, icon: option.icon)
                            }
                        }
                    }

                    // 重置筛选
                    Button {
                        draftType = .all
                        draftPeriod = .last30d
                        draftUseCustom = false
                        draftCategory = nil
                        showCustomPickers = false
                    } label: {
                        Text("重置筛选")
                            .appFont(size: 14.5, weight: .medium)
                            .foregroundStyle(AppTheme.blue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(TactilePillButtonStyle())
                }
                .padding(20)
            }
            .background(Color.white)
            .navigationTitle("筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        vm.selectedType = draftType
                        vm.selectedPeriod = draftPeriod
                        vm.useCustomDate = draftUseCustom
                        vm.customStartDate = draftStart
                        vm.customEndDate = draftEnd
                        vm.selectedCategory = draftCategory
                        onApply()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.fraction(0.65), .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            draftType = vm.selectedType
            draftPeriod = vm.selectedPeriod
            draftUseCustom = vm.useCustomDate
            draftStart = vm.customStartDate
            draftEnd = vm.customEndDate
            draftCategory = vm.selectedCategory
            showCustomPickers = vm.useCustomDate
        }
    }

    private func categoryButton(key: String?, title: String, icon: String) -> some View {
        let active = draftCategory == key
        return Button {
            draftCategory = key
            if key != nil && (draftType == .charge || draftType == .parking) {
                draftType = .drive
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                Text(title)
                    .appFont(size: 12.5, weight: .medium)
            }
            .foregroundStyle(active ? .white : AppTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? AppTheme.blue : AppTheme.metricBoxBackground)
            .clipShape(Capsule())
        }
        .buttonStyle(TactilePillButtonStyle())
    }
}
