import SwiftUI

struct BatchCategorySheet: View {
    let title: String
    let subtitle: String?
    let onSelect: (String?) async -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                rowButton(icon: "briefcase.fill", iconColor: Color(hex: 0x4F46E5), title: "通勤", desc: "上下班与工作日常往返") {
                    Task { await onSelect("commute"); dismiss() }
                }
                rowButton(icon: "person.fill", iconColor: AppTheme.teal, title: "个人", desc: "休闲、家庭与日常出行") {
                    Task { await onSelect("personal"); dismiss() }
                }
                rowButton(icon: "suitcase.rolling.fill", iconColor: AppTheme.orange, title: "旅游", desc: "自驾游、长途与度假行程") {
                    Task { await onSelect("travel"); dismiss() }
                }
                rowButton(icon: "tag.slash", iconColor: AppTheme.textSecondary, title: "清除分类", desc: "移除所选行程的分类标签") {
                    Task { await onSelect(nil); dismiss() }
                }

                Spacer()
            }
            .padding(20)
            .background(Color.white)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(380)])
        .presentationDragIndicator(.visible)
    }

    private func rowButton(icon: String, iconColor: Color, title: String, desc: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 38, height: 38)
                    .background(iconColor.opacity(0.12))
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(desc)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .padding(12)
            .background(AppTheme.metricBoxBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
