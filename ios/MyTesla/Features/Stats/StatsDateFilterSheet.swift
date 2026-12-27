import SwiftUI

struct StatsDateFilterSheet: View {
    @ObservedObject var vm: StatsViewModel
    let onApply: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draftPeriod: DatePeriodPreset = .last30d
    @State private var draftUseCustom = false
    @State private var draftStart = Date()
    @State private var draftEnd = Date()
    @State private var showCustom = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("日期范围")
                        .appFont(size: 13.5, weight: .semibold)
                        .foregroundStyle(AppTheme.textSecondary)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(DatePeriodPreset.allCases) { preset in
                            let active = !draftUseCustom && draftPeriod == preset
                            Button {
                                draftUseCustom = false
                                draftPeriod = preset
                                showCustom = false
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: preset.icon).font(.system(size: 11.5))
                                    Text(preset.title).appFont(size: 12.5, weight: .medium)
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

                    Button {
                        withAnimation { showCustom.toggle(); if showCustom { draftUseCustom = true } }
                    } label: {
                        HStack {
                            Image(systemName: "calendar").foregroundStyle(AppTheme.blue)
                            Text("自定义日期").appFont(size: 14, weight: .medium).foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            Image(systemName: showCustom ? "chevron.up" : "chevron.down").font(.system(size: 12)).foregroundStyle(AppTheme.textSecondary)
                        }
                        .padding(13)
                        .background(AppTheme.metricBoxBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if showCustom {
                        VStack(spacing: 10) {
                            DatePicker("开始日期", selection: $draftStart, displayedComponents: .date)
                            DatePicker("结束日期", selection: $draftEnd, in: draftStart..., displayedComponents: .date)
                        }
                        .padding(12)
                        .background(AppTheme.metricBoxBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button("重置筛选") {
                        draftPeriod = .last30d
                        draftUseCustom = false
                        showCustom = false
                    }
                    .appFont(size: 14.5, weight: .medium)
                    .foregroundStyle(AppTheme.blue)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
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
                        vm.selectedPeriod = draftPeriod
                        vm.useCustomDate = draftUseCustom
                        vm.customStartDate = draftStart
                        vm.customEndDate = draftEnd
                        onApply()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onAppear {
            draftPeriod = vm.selectedPeriod
            draftUseCustom = vm.useCustomDate
            draftStart = vm.customStartDate
            draftEnd = vm.customEndDate
            showCustom = vm.useCustomDate
        }
    }
}
