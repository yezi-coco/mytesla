import SwiftUI

struct QuickParkingFeeSheet: View {
    @ObservedObject var vm: StatsViewModel
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var editingItem: TimelineItem?

    var body: some View {
        NavigationStack {
            Group {
                if vm.recentParkings.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "p.circle")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text("暂无已完成的停车记录")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(vm.recentParkings) { item in
                            Button {
                                editingItem = item
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        Circle().fill(AppTheme.blue.opacity(0.12)).frame(width: 34, height: 34)
                                        Text("P").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(AppTheme.blue)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.address ?? "未知地点")
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(AppTheme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(Formatters.formatMonthDay(item.startDate)) · \(Formatters.formatDuration(minutes: item.durationMin))")
                                            .font(.system(size: 12))
                                            .foregroundStyle(AppTheme.textSecondary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    Text(Formatters.formatCurrency(item.feeAmount ?? 0, freeWhenZero: true))
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle((item.feeAmount ?? 0) > 0 ? AppTheme.blue : AppTheme.textSecondary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(AppTheme.metricBoxBackground)
                                        .clipShape(Capsule())
                                }
                                .padding(.vertical, 3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("快捷设置停车费")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $editingItem) { item in
            FeeEditSheet(
                title: "设置停车费用",
                subtitle: item.address,
                initialAmount: item.feeAmount ?? 0,
                presets: [0, 5, 10, 20],
                helperText: "保存后统计页的停车费与估算成本将自动重新汇总。"
            ) { amount in
                if let key = item.parkingKey {
                    let ok = await vm.updateParkingFee(parkingKey: key, fee: amount, api: appState.apiClient)
                    if ok { appState.notifyRecordsChanged() }
                }
            }
        }
    }
}
