import Foundation

/// Sizes, speeds and times the way the design shows them: "3,7 ГБ", "8,2 МБ/с", "осталось 4 мин".
/// Units are decimal (1 MB = 1 000 000 bytes), like Finder.
enum Format {
    private static let units: [String.LocalizationValue] = ["Б", "КБ", "МБ", "ГБ", "ТБ"]

    /// Splits a byte count into number and unit, e.g. ("3,7", "ГБ").
    static func sizeParts(_ bytes: Double) -> (number: String, unit: String) {
        var value = max(bytes, 0)
        var index = 0
        while value >= 1000, index < units.count - 1 {
            value /= 1000
            index += 1
        }
        let unit = String(localized: units[index])
        // Bytes and kilobytes as whole numbers; bigger units keep one decimal below 100.
        if index <= 1 || value >= 100 {
            return (String(Int(value.rounded())), unit)
        }
        return (decimal(value), unit)
    }

    static func size(_ bytes: UInt64) -> String { size(Double(bytes)) }

    static func size(_ bytes: Double) -> String {
        let parts = sizeParts(bytes)
        return "\(parts.number) \(parts.unit)"
    }

    static func speedParts(_ bytesPerSecond: Double) -> (number: String, unit: String) {
        let parts = sizeParts(bytesPerSecond < 1000 && bytesPerSecond > 0 ? 1000 : bytesPerSecond)
        let unit = parts.unit == String(localized: "Б") ? String(localized: "КБ") : parts.unit
        let number = bytesPerSecond <= 0 ? "0" : parts.number
        return (number, String(localized: "\(unit)/с"))
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        let parts = speedParts(bytesPerSecond)
        return "\(parts.number) \(parts.unit)"
    }

    /// Limit values read better without a trailing ",0": "1 МБ/с", "1,5 МБ/с", "250 КБ/с".
    static func limit(kilobytesPerSecond kbps: Int) -> String {
        if kbps >= 1000, kbps % 1000 == 0 {
            return "\(kbps / 1000) " + String(localized: "МБ/с")
        }
        return speed(Double(kbps) * 1000)
    }

    /// "4 мин", "1 ч 10 мин", "меньше минуты".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 1 { return String(localized: "меньше минуты") }
        if minutes < 60 { return String(localized: "\(minutes) мин") }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours >= 48 { return String(localized: "\(hours / 24) дн") }
        return rest == 0 ? String(localized: "\(hours) ч") : String(localized: "\(hours) ч \(rest) мин")
    }

    static func percent(_ fraction: Double) -> String {
        let value = min(max(fraction, 0), 1) * 100
        // 99,9% would round to 100 while the download is still running.
        return "\(Int(value < 100 ? value.rounded(.down) : 100))%"
    }

    static func ratio(_ value: Double) -> String {
        value < 0 ? "—" : decimal(value)
    }

    private static func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }
}
