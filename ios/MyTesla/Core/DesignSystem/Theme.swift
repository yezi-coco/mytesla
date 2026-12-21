import SwiftUI

enum AppTheme {
    // Base light-mode palette matching MyTess 1:1
    static let pageBackground = Color(red: 242/255, green: 242/255, blue: 247/255) // #F2F2F7
    static let cardBackground = Color.white
    static let metricBoxBackground = Color(red: 243/255, green: 244/255, blue: 246/255) // #F3F4F6
    static let divider = Color(red: 229/255, green: 229/255, blue: 234/255) // #E5E5EA
    static let subtleBorder = Color.black.opacity(0.04)

    // Accents
    static let blue = Color(red: 0/255, green: 122/255, blue: 255/255) // #007AFF
    static let skyBlue = Color(red: 14/255, green: 165/255, blue: 233/255) // #0EA5E9
    static let teal = Color(red: 20/255, green: 184/255, blue: 166/255) // #14B8A6
    static let cyan = Color(red: 6/255, green: 182/255, blue: 212/255) // #06B6D4
    static let green = Color(red: 52/255, green: 199/255, blue: 89/255) // #34C759
    static let darkGreen = Color(red: 22/255, green: 163/255, blue: 74/255) // #16A34A
    static let orange = Color(red: 255/255, green: 149/255, blue: 0/255) // #FF9500
    static let amber = Color(red: 245/255, green: 158/255, blue: 11/255) // #F59E0B
    static let brown = Color(red: 161/255, green: 98/255, blue: 7/255) // #A16207
    static let purple = Color(red: 175/255, green: 82/255, blue: 222/255) // #AF52DE
    static let red = Color(red: 255/255, green: 59/255, blue: 48/255) // #FF3B30

    // Text
    static let textPrimary = Color(red: 28/255, green: 28/255, blue: 30/255) // #1C1C1E
    static let textSecondary = Color(red: 142/255, green: 142/255, blue: 147/255) // #8E8E93
    static let textTertiary = Color(red: 174/255, green: 174/255, blue: 178/255) // #AEAEB2

    // Radii
    static let cardRadius: CGFloat = 20
    static let metricBoxRadius: CGFloat = 14
    static let pillRadius: CGFloat = 999

    // Spacing
    static let pagePadding: CGFloat = 16
    static let cardPadding: CGFloat = 16
    static let tabBarBottomInset: CGFloat = 92
    static var scrollBottomInset: CGFloat {
        if #available(iOS 26.0, *) {
            return 24
        }
        return tabBarBottomInset
    }
}

struct CardStyle: ViewModifier {
    var radius: CGFloat = AppTheme.cardRadius
    var padding: CGFloat = AppTheme.cardPadding

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(AppTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: Color.black.opacity(0.035), radius: 10, x: 0, y: 3)
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color.black.opacity(0.025), lineWidth: 0.5)
            )
    }
}

extension View {
    func appCard(radius: CGFloat = AppTheme.cardRadius, padding: CGFloat = AppTheme.cardPadding) -> some View {
        modifier(CardStyle(radius: radius, padding: padding))
    }

    func numericFont(size: CGFloat, weight: Font.Weight = .bold) -> some View {
        self.font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, opacity: opacity)
    }
}
