import Foundation
import os

enum Formatters {
    private static let formatterLock = OSAllocatedUnfairLock<FormatterBag>(initialState: FormatterBag())

    private final class FormatterBag: @unchecked Sendable {
        let hhmm: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "HH:mm"
            return f
        }()

        let sectionDate: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "M月d日 EEE"
            return f
        }()

        let ymd: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f
        }()

        let monthDay: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "M月d日"
            return f
        }()
    }

    private static let isoFractionalStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let isoStandardStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: false)

    static func parseISO(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if value.contains(".") {
            if let d = try? isoFractionalStyle.parse(value) { return d }
            return try? isoStandardStyle.parse(value)
        } else {
            return try? isoStandardStyle.parse(value)
        }
    }

    static func formatYMD(_ date: Date) -> String {
        formatterLock.withLock { $0.ymd.string(from: date) }
    }

    private static let shortWeekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    static func formatSectionDate(_ isoString: String) -> String {
        guard let date = parseISO(isoString) else { return isoString }
        return formatterLock.withLock { $0.sectionDate.string(from: date) }
    }

    /// Timeline day header: 今天 / 昨天 / 前天 / M月d日 周X
    static func formatTimelineDayHeader(_ isoString: String, now: Date = Date()) -> String {
        guard let date = parseISO(isoString) else { return isoString }
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let startTarget = cal.startOfDay(for: date)
        let diffDays = cal.dateComponents([.day], from: startTarget, to: startToday).day ?? 99
        switch diffDays {
        case 0: return "今天"
        case 1: return "昨天"
        case 2: return "前天"
        default:
            let month = cal.component(.month, from: date)
            let day = cal.component(.day, from: date)
            let weekdayIndex = max(0, min(6, cal.component(.weekday, from: date) - 1))
            return "\(month)月\(day)日 \(shortWeekdays[weekdayIndex])"
        }
    }

    static func formatMonthDay(_ isoString: String) -> String {
        guard let date = parseISO(isoString) else { return "" }
        return formatterLock.withLock { $0.monthDay.string(from: date) }
    }

    static func formatHHMM(_ date: Date) -> String {
        formatterLock.withLock { $0.hhmm.string(from: date) }
    }

    static func formatTimeRange(startISO: String, endISO: String?, isOngoing: Bool = false) -> String {
        guard let s = parseISO(startISO) else { return "" }
        if isOngoing || endISO == nil {
            return "\(formatHHMM(s)) 至今"
        }
        guard let e = parseISO(endISO) else {
            return formatHHMM(s)
        }
        return "\(formatHHMM(s)) - \(formatHHMM(e))"
    }

    static func formatRelativeTime(from isoString: String, now: Date = Date()) -> String {
        guard let date = parseISO(isoString) else { return "最近" }
        let sec = max(0, now.timeIntervalSince(date))
        if sec < 60 { return "刚刚" }
        if sec < 3600 { return "\(Int(sec / 60))分钟前" }
        if sec < 86400 { return "\(Int(sec / 3600))小时前" }
        if sec < 86400 * 2 { return "昨天" }
        let days = Int(sec / 86400)
        if days < 30 { return "\(days)天前" }
        return formatterLock.withLock { $0.monthDay.string(from: date) }
    }

    static func formatDuration(minutes: Double) -> String {
        let total = max(0, Int(minutes.rounded()))
        if total < 60 { return "\(total)min" }
        let h = total / 60
        let m = total % 60
        return m == 0 ? "\(h)h" : "\(h)h\(m)min"
    }

    static func formatCurrency(_ value: Double?, freeWhenZero: Bool = false, fallback: String = "--") -> String {
        guard let value else { return fallback }
        if freeWhenZero && value <= 0.001 {
            return "¥ 免费"
        }
        return String(format: "¥%.2f", value)
    }

    static func formatDistance(_ km: Double) -> String {
        if km >= 100 && km.rounded() == km {
            return String(format: "%.0f km", km)
        }
        return String(format: "%.1f km", km)
    }

    static func formatSignedPercent(_ delta: Int?) -> String {
        guard let delta else { return "--" }
        if delta > 0 { return "+\(delta)%" }
        return "\(delta)%"
    }

    static func maskAddress(_ address: String, isPrivate: Bool) -> String {
        guard isPrivate else { return address }
        if let commaRange = address.range(of: ", ") {
            let city = address[commaRange.upperBound...]
            return "••••, \(city)"
        }
        return "••••"
    }

    static func dayKey(from isoString: String) -> String {
        guard let date = parseISO(isoString) else { return "unknown" }
        return formatterLock.withLock { $0.ymd.string(from: date) }
    }
}
