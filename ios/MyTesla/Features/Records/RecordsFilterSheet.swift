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
                        HStack {
                            Text("日期")
                                .appFont(size: 13.5, weight: .semibold)
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer()
                            HStack(spacing: 0) {
                                Button {
                                    draftUseCustom = false
                                    draftPeriod = draftPeriod.shifted(by: -1)
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 12, weight: .semibold))
                                        .frame(width: 28, height: 24)
                                }
                                Divider().frame(height: 14)
                                Button {
                                    draftUseCustom = false
                                    draftPeriod = draftPeriod.shifted(by: 1)
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .frame(width: 28, height: 24)
                                }
                            }
                            .foregroundStyle(AppTheme.blue)
                            .background(AppTheme.metricBoxBackground)
                            .clipShape(Capsule())
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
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

                        HStack(spacing: 10) {
                            categoryButton(key: "commute", title: "通勤", icon: "briefcase.fill")
                            categoryButton(key: "personal", title: "个人", icon: "person.fill")
                            categoryButton(key: "travel", title: "旅游", icon: "suitcase.rolling.fill")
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
        .presentationDetents([.medium, .large])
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

    private func categoryButton(key: String, title: String, icon: String) -> some View {
        let active = draftCategory == key
        return Button {
            draftCategory = active ? nil : key
        } label: {
            HStack(spacing: 6) {
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(active ? AppTheme.blue : AppTheme.textSecondary)
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(active ? AppTheme.blue : AppTheme.textSecondary)
                Text(title)
                    .appFont(size: 14, weight: .medium)
                    .foregroundStyle(AppTheme.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(active ? AppTheme.blue.opacity(0.1) : AppTheme.metricBoxBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(TactilePillButtonStyle())
    }
}
