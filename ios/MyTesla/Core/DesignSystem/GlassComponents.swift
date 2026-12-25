import SwiftUI

/// Subtle tactile press feedback for cards & rows.
struct TactileCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.978 : 1.0)
            .opacity(configuration.isPressed ? 0.93 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.74), value: configuration.isPressed)
    }
}

/// Native iOS grouped-row highlight with full-width hit-testing.
struct TactileRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.black.opacity(configuration.isPressed ? 0.05 : 0))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Snappy tactile press feedback for circular glass buttons, pills, and badges.
struct TactilePillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.20, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

/// Native iOS 26+ Liquid Glass surface helpers with iOS 17–25 `.ultraThinMaterial` fallback.
extension View {
    @ViewBuilder
    func liquidGlassCircle(interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: .circle)
        } else {
            self
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.09), radius: 8, x: 0, y: 3)
        }
    }

    @ViewBuilder
    func liquidGlassCapsule(interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: .capsule)
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.85), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.09), radius: 8, x: 0, y: 3)
        }
    }

    @ViewBuilder
    func liquidGlassRoundedRect(cornerRadius: CGFloat = 22, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.11), radius: 14, x: 0, y: 6)
        }
    }
}

/// Sticky floating top header with soft vertical feathering scrim so scrolled content glides smoothly underneath.
struct FloatingStickyHeader<Content: View>: View {
    var fadeColor: Color = AppTheme.pageBackground
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, AppTheme.pagePadding)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .background(alignment: .top) {
                LinearGradient(
                    stops: [
                        .init(color: fadeColor.opacity(0.94), location: 0.0),
                        .init(color: fadeColor.opacity(0.78), location: 0.62),
                        .init(color: fadeColor.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
            }
    }
}

/// Subtle pulsing live-status dot used on ongoing parking cards (`驻车中`).
struct BreathingDot: View {
    var color: Color = AppTheme.green
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.55))
                .frame(width: 12, height: 12)
                .scaleEffect(isPulsing ? 1.35 : 0.7)
                .opacity(isPulsing ? 0.0 : 0.55)
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
        }
        .frame(width: 10, height: 10)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) {
                isPulsing = true
            }
        }
    }
}

struct LiquidGlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 17
    var tint: Color = AppTheme.textPrimary
    var showBadgeDot: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemName)
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: size, height: size)
                    .liquidGlassCircle(interactive: true)

                if showBadgeDot {
                    Circle()
                        .fill(AppTheme.blue)
                        .frame(width: 8, height: 8)
                        .offset(x: -5, y: 5)
                }
            }
        }
        .buttonStyle(TactilePillButtonStyle())
    }
}

struct LiquidGlassPill<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 4) {
            content()
        }
        .padding(.horizontal, 6)
        .frame(height: 40)
        .liquidGlassCapsule(interactive: true)
    }
}

enum AppTab: Int, CaseIterable, Identifiable {
    case records = 0
    case stats = 1
    case settings = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .records: return "记录"
        case .stats: return "统计"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .records: return "clock.arrow.circlepath"
        case .stats: return "chart.bar.fill"
        case .settings: return "gearshape"
        }
    }
}

struct FloatingTabBar: View {
    @Binding var selectedTab: AppTab
    @Namespace private var tabNamespace

    var body: some View {
        HStack(spacing: 6) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    guard selectedTab != tab else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 18, weight: isSelected ? .semibold : .medium))
                            .scaleEffect(isSelected ? 1.05 : 1.0)
                        Text(tab.title)
                            .appFont(size: 10, weight: isSelected ? .semibold : .medium)
                    }
                    .foregroundStyle(isSelected ? AppTheme.blue : AppTheme.textPrimary.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        ZStack {
                            if isSelected {
                                Capsule()
                                    .fill(Color.black.opacity(0.065))
                                    .matchedGeometryEffect(id: "activeTabPill", in: tabNamespace)
                            }
                        }
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(TactilePillButtonStyle())
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.9), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.12), radius: 18, x: 0, y: 8)
        .padding(.horizontal, 36)
        .padding(.bottom, 8)
    }
}

struct MetricBoxItem: Identifiable {
    var id: String { label }
    let icon: String
    let iconColor: Color
    let value: String
    let label: String
}

/// 4-column gray metric strip strictly replicating MyTess icons above every value.
struct MetricGrid4Col: View {
    let items: [MetricBoxItem]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                VStack(spacing: 4) {
                    Image(systemName: item.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(item.iconColor)
                        .frame(height: 15)

                    Text(item.value)
                        .appFont(size: 13.5, weight: .bold, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text(item.label)
                        .appFont(size: 10.5, weight: .regular)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .padding(.horizontal, 2)

                if index < items.count - 1 {
                    Rectangle()
                        .fill(Color.black.opacity(0.05))
                        .frame(width: 0.7, height: 34)
                }
            }
        }
        .background(AppTheme.metricBoxBackground)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.metricBoxRadius, style: .continuous))
    }
}

struct CategoryTagCapsule: View {
    let category: String // "commute" | "personal" | "travel" (also maps legacy "business" -> "通勤")

    private var meta: (label: String, icon: String, color: Color) {
        switch category {
        case "commute", "business":
            return ("通勤", "briefcase.fill", Color(hex: 0x4F46E5))
        case "travel":
            return ("旅游", "suitcase.rolling.fill", AppTheme.orange)
        default:
            return ("个人", "person.fill", AppTheme.teal)
        }
    }

    var body: some View {
        let info = meta
        HStack(spacing: 3) {
            Image(systemName: info.icon)
                .font(.system(size: 9, weight: .semibold))
            Text(info.label)
                .appFont(size: 10.5, weight: .semibold)
        }
        .foregroundStyle(info.color)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(info.color.opacity(0.11))
        .clipShape(Capsule())
    }
}

struct FeeBadgeButton: View {
    let text: String
    var icon: String = "yensign.circle"
    var tint: Color = AppTheme.textSecondary
    var backgroundColor: Color = AppTheme.metricBoxBackground
    var showEditIcon: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(text)
                    .appFont(size: 11.5, weight: .medium, design: .rounded)
                    .monospacedDigit()
                if showEditIcon {
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .medium))
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(backgroundColor)
            .clipShape(Capsule())
        }
        .buttonStyle(TactilePillButtonStyle())
    }
}

struct EmptyStateCard: View {
    let icon: String
    let title: String
    let subtitle: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(AppTheme.textSecondary)
            Text(title)
                .appFont(size: 15, weight: .semibold)
                .foregroundStyle(AppTheme.textPrimary)
            Text(subtitle)
                .appFont(size: 13)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .appFont(size: 13.5, weight: .semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(AppTheme.blue)
                    .clipShape(Capsule())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .appCard()
    }
}
