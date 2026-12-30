import SwiftUI

/// Pure display-only category counts (NO chevron, NOT clickable, NO auto-classify per PRD v1.1!).
struct CategoriesView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = SettingsViewModel()

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageBackground.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 0) {
                        ForEach(Array(vm.categories.enumerated()), id: \.element.id) { idx, item in
                            let style = categoryStyle(item.category)
                            HStack(spacing: 12) {
                                Image(systemName: style.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(style.color)
                                    .frame(width: 34, height: 34)
                                    .background(style.color.opacity(0.12))
                                    .clipShape(Circle())

                                Text(item.label)
                                    .appFont(size: 16, weight: .medium)
                                    .foregroundStyle(AppTheme.textPrimary)

                                Spacer()

                                Text("\(item.count)")
                                    .numericFont(size: 17, weight: .semibold)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            // Strictly NO '>' chevron and NOT clickable!

                            if idx < vm.categories.count - 1 {
                                Divider().padding(.leading, 62)
                            }
                        }
                    }
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                    .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 2)

                    Text("设置「家」和「公司」后，往返行程自动归为「通勤」，其余驾驶行程默认归为「个人」；左滑卡片或批量操作可随时修改为「旅游」等分类。")
                        .appFont(size: 12.5)
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.bottom, AppTheme.scrollBottomInset)
            }
            .contentMargins(.top, 54, for: .scrollContent)
            .contentMargins(.top, 54, for: .scrollIndicators)

            FloatingStickyHeader(fadeColor: AppTheme.pageBackground) {
                HStack {
                    LiquidGlassCircleButton(systemName: "chevron.left") { dismiss() }
                    Spacer()
                    Text("行程分类")
                        .appFont(size: 17, weight: .semibold)
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Color.clear.frame(width: 40, height: 40)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await vm.loadCategories(api: appState.apiClient) }
    }

    private func categoryStyle(_ category: String) -> (icon: String, color: Color) {
        switch category {
        case "commute", "business":
            return ("briefcase.fill", Color(hex: 0x4F46E5))
        case "travel":
            return ("suitcase.rolling.fill", AppTheme.orange)
        default:
            return ("person.fill", AppTheme.teal)
        }
    }
}
