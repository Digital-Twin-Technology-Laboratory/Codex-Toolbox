import Foundation

public enum MetricFormatter {
    public static func nativeCredits(_ value: String?) -> String {
        guard let value else { return "未提供" }
        let parsed = NSDecimalNumber(string: value, locale: Locale(identifier: "en_US_POSIX"))
        guard !parsed.decimalValue.isNaN else { return "未提供" }
        return parsed.stringValue
    }

    public static func benchmarkDateLabel(
        _ dateKey: String,
        includesDetailedTime: Bool = true,
        timeZone: TimeZone = .current
    ) -> String {
        let value = dateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 10 else { return dateKey }

        let dateEnd = value.index(value.startIndex, offsetBy: 10)
        let date = String(value[..<dateEnd])
        guard isCalendarDate(date) else { return dateKey }

        let remainder = value[dateEnd...]
        guard let separator = remainder.first else { return date }

        if separator == "T" || separator == "t" || separator == " " {
            guard let time = clockComponents(in: remainder) else {
                return date
            }

            if let instant = sourceDate(value) {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = timeZone
                let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: instant)
                if let year = c.year, let month = c.month, let day = c.day,
                   let hour = c.hour, let minute = c.minute, let second = c.second {
                    let localDate = String(format: "%04d-%02d-%02d", year, month, day)
                    let clock = includesDetailedTime ? String(format: "%02d:%02d:%02d", hour, minute, second)
                        : (hour < 12 ? "AM" : "PM")
                    return localDate + " · " + clock
                }
            }
            let clock = includesDetailedTime ? String(format: "%02d:%02d:%02d", time.hour, time.minute, time.second)
                : (time.hour < 12 ? "AM" : "PM")
            return date + " · " + clock
        }

        if separator == "-" {
            let session = remainder
                .dropFirst()
                .split(whereSeparator: { $0 == "_" || $0 == "-" })
                .first?
                .uppercased()
            if let session, ["AM", "PM"].contains(session) {
                return "\(date) · \(session)"
            }
        }

        return date
    }

    public static func detailValue(
        _ value: Double,
        metric: RankingMetric,
        overallMode: OverallRankingMode = .localWeighted
    ) -> String {
        guard value.isFinite else { return "—" }
        return switch metric {
        case .iq:
            formatNumber(value, maximumFractionDigits: value.rounded() == value ? 0 : 1)
        case .cost:
            "$" + formatNumber(value, minimumFractionDigits: 2, maximumFractionDigits: 2)
        case .duration:
            detailDuration(value)
        case .overall:
            overallMode == .radarCostEfficiency
                ? formatSignificantNumber(value)
                : formatNumber(value, minimumFractionDigits: 1, maximumFractionDigits: 1)
        }
    }

    public static func menuBarValue(
        _ value: Double,
        metric: RankingMetric,
        overallMode: OverallRankingMode = .localWeighted
    ) -> String {
        switch metric {
        case .duration:
            guard value.isFinite, value >= 0, value < Double(Int.max) else { return "—" }
            if value < 3_600 {
                return "\(Int((value / 60).rounded()))m"
            }
            return formatNumber(value / 3_600, maximumFractionDigits: 1) + "h"
        default:
            return detailValue(value, metric: metric, overallMode: overallMode)
        }
    }

    public static func compactModelName(_ label: String) -> String {
        label
            .replacingOccurrences(of: "GPT-", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: " medium", with: " med")
            .replacingOccurrences(of: " xhigh", with: " xh")
            .replacingOccurrences(of: " high", with: " hi")
            .replacingOccurrences(of: " low", with: " lo")
            .replacingOccurrences(of: " max", with: " max")
    }

    public static func apiCost(
        _ amount: Decimal?,
        precision: CostEstimatePrecision? = nil
    ) -> String {
        guard let amount else { return "—" }
        let value = NSDecimalNumber(decimal: amount).doubleValue
        let digits = value > 0 && value < 0.01 ? 4 : 2
        let prefix: String
        switch precision {
        case .lowerBound: prefix = "≥"
        case .approximate: prefix = "≈"
        case .exact, nil: prefix = ""
        }
        return prefix + "$" + formatNumber(
            value,
            minimumFractionDigits: digits,
            maximumFractionDigits: digits
        )
    }

    private static func detailDuration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "—" }
        if seconds < 60 {
            return "\(Int(seconds.rounded())) 秒"
        }
        if seconds < 3_600 {
            return "\(Int((seconds / 60).rounded())) 分钟"
        }
        let hours = Int(seconds) / 3_600
        let minutes = (Int(seconds) % 3_600) / 60
        return minutes == 0 ? "\(hours) 小时" : "\(hours) 小时 \(minutes) 分"
    }

    private static func isCalendarDate(_ value: String) -> Bool {
        guard value.count == 10 else { return false }
        for (offset, character) in value.enumerated() {
            if offset == 4 || offset == 7 {
                guard character == "-" else { return false }
            } else {
                guard character.isNumber else { return false }
            }
        }
        return true
    }

    private static func clockComponents(
        in remainder: Substring
    ) -> (hour: Int, minute: Int, second: Int)? {
        let clock = String(remainder.dropFirst().prefix(8))
        guard clock.count == 8 else { return nil }

        let components = clock.split(separator: ":", omittingEmptySubsequences: false)
        guard components.count == 3,
              components[0].count == 2,
              components[1].count == 2,
              components[2].count == 2,
              let hour = Int(components[0]),
              let minute = Int(components[1]),
              let second = Int(components[2]),
              (0..<24).contains(hour),
              (0..<60).contains(minute),
              (0..<60).contains(second) else {
            return nil
        }

        return (hour, minute, second)
    }

    private static func formatNumber(
        _ value: Double,
        minimumFractionDigits: Int = 0,
        maximumFractionDigits: Int
    ) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.roundingMode = .halfUp
        formatter.minimumFractionDigits = minimumFractionDigits
        formatter.maximumFractionDigits = maximumFractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static func formatSignificantNumber(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.roundingMode = .halfUp
        formatter.usesSignificantDigits = true
        formatter.minimumSignificantDigits = 1
        formatter.maximumSignificantDigits = 4
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

public extension MetricFormatter {
    static func sourceDate(_ value: String) -> Date? {
        (try? Date(value, strategy: .iso8601))
            ?? (try? Date(value, strategy: .iso8601.time(includingFractionalSeconds: true)))
            ?? ISO8601DateFormatter().date(from: value)
    }

    static func chineseAccountDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy年M月d日 EEEE HH:mm"
        return formatter.string(from: date)
    }

    static func menuBarTokens(_ tokens: Int64, format: MenuBarNumberFormat) -> String {
        if format == .abbreviated, tokens >= 1000 { return abbreviatedNumber(Double(tokens)) }
        return tokens.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.automatic))
    }

    static func menuBarAPICost(_ amount: Decimal?, precision: CostEstimatePrecision?, format: MenuBarNumberFormat) -> String {
        guard let amount else { return "—" }
        let value = NSDecimalNumber(decimal: amount).doubleValue
        guard format == .abbreviated, value >= 1000 else { return apiCost(amount, precision: precision) }
        let prefix = precision == .lowerBound ? "≥" : precision == .approximate ? "≈" : ""
        return prefix + "$" + abbreviatedNumber(value)
    }

    private static func abbreviatedNumber(_ value: Double) -> String {
        let units: [(Double, String)] = [(1e9, "B"), (1e6, "M"), (1e3, "K")]
        // Promote values that round across a unit boundary (999,999 -> 1M).
        let unit = units.first { value >= $0.0 || (value / ($0.0 / 1000) * 10).rounded() >= 10000 } ?? (1, "")
        return (value / unit.0).formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never).precision(.fractionLength(0...1))) + unit.1
    }
}
