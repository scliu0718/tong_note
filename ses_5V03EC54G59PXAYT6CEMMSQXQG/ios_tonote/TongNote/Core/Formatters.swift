import Foundation

enum TNDateFormat {
    static func displayTime(_ iso: String?) -> String {
        guard let date = ISO8601.date(from: iso) else { return "" }
        let calendar = Calendar.current
        let time = format(date, template: "HH:mm")
        if calendar.isDateInToday(date) {
            return "今天 \(time)"
        }
        if calendar.isDateInYesterday(date) {
            return "昨天 \(time)"
        }
        return format(date, template: "M月d日")
    }

    static func displayPlannedDate(_ iso: String?) -> String {
        guard let date = ISO8601.date(from: iso) else { return "" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "今天" }
        if calendar.isDateInYesterday(date) { return "昨天" }
        if calendar.isDateInTomorrow(date) { return "明天" }
        return format(date, template: "M月d日")
    }

    static func shortTime(_ iso: String?) -> String {
        guard let date = ISO8601.date(from: iso) else { return "尚未同步" }
        if Calendar.current.isDateInToday(date) {
            return format(date, template: "HH:mm")
        }
        return format(date, template: "M月d日 HH:mm")
    }

    static func dateOnly(_ date: Date) -> String {
        format(date, template: "yyyy-MM-dd")
    }

    static func byteString(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: bytes)
    }

    private static func format(_ date: Date, template: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = Calendar.current
        formatter.dateFormat = template
        return formatter.string(from: date)
    }
}
