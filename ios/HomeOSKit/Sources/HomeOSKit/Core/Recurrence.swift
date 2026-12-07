import Foundation

/// Subset of RFC 5545 RRULE used across the app (same as Android):
/// FREQ=DAILY|WEEKLY|MONTHLY|YEARLY; INTERVAL=n; BYDAY=MO,TU…; BYMONTHDAY=n.
/// Occurrences are computed from an anchor date (the first occurrence).
public struct Recurrence: Equatable, Sendable {
    public enum Freq: String, Sendable { case DAILY, WEEKLY, MONTHLY, YEARLY }

    public var freq: Freq
    public var interval: Int = 1
    /// ISO weekdays, 1 = Monday … 7 = Sunday.
    public var byDay: Set<Int> = []
    public var byMonthDay: Int?

    public init(freq: Freq, interval: Int = 1, byDay: Set<Int> = [], byMonthDay: Int? = nil) {
        self.freq = freq; self.interval = max(1, interval); self.byDay = byDay; self.byMonthDay = byMonthDay
    }

    static let codes = [1: "MO", 2: "TU", 3: "WE", 4: "TH", 5: "FR", 6: "SA", 7: "SU"]

    public func toRule() -> String {
        var s = "FREQ=\(freq.rawValue)"
        if interval > 1 { s += ";INTERVAL=\(interval)" }
        if !byDay.isEmpty { s += ";BYDAY=" + byDay.sorted().map { Recurrence.codes[$0]! }.joined(separator: ",") }
        if let m = byMonthDay { s += ";BYMONTHDAY=\(m)" }
        return s
    }

    /// First occurrence strictly after `after`, for a series anchored at `anchor`.
    public func nextAfter(_ anchor: LocalDate, _ after: LocalDate) -> LocalDate {
        firstOnOrAfter(anchor, max(anchor, after.plusDays(1)))
    }

    /// All occurrences within [from, to] inclusive.
    public func between(_ anchor: LocalDate, _ from: LocalDate, _ to: LocalDate, limit: Int = 400) -> [LocalDate] {
        var out: [LocalDate] = []
        var d = firstOnOrAfter(anchor, from < anchor ? anchor : from)
        while d <= to && out.count < limit {
            out.append(d)
            d = firstOnOrAfter(anchor, d.plusDays(1))
        }
        return out
    }

    private func firstOnOrAfter(_ anchor: LocalDate, _ start: LocalDate) -> LocalDate {
        var d = start
        for _ in 0..<3700 {
            if matches(anchor, d) { return d }
            d = d.plusDays(1)
        }
        return d
    }

    public func matches(_ anchor: LocalDate, _ d: LocalDate) -> Bool {
        if d < anchor { return false }
        switch freq {
        case .DAILY:
            return anchor.daysUntil(d) % interval == 0
        case .WEEKLY:
            let days = byDay.isEmpty ? [anchor.dayOfWeek] : byDay
            let weeks = anchor.monday.daysUntil(d.monday) / 7
            return days.contains(d.dayOfWeek) && weeks % interval == 0
        case .MONTHLY:
            let months = (d.year - anchor.year) * 12 + (d.month - anchor.month)
            let wanted = byMonthDay ?? anchor.day
            return months % interval == 0 && d.day == min(wanted, d.lengthOfMonth)
        case .YEARLY:
            let years = d.year - anchor.year
            let effective = min(anchor.day, LocalDate(d.year, anchor.month, 1).lengthOfMonth)
            return years % interval == 0 && d.month == anchor.month && d.day == effective
        }
    }

    public func describe() -> String {
        var base: String
        switch freq {
        case .DAILY: base = interval == 1 ? tr("Cada día", "Daily") : tr("Cada \(interval) días", "Every \(interval) days")
        case .WEEKLY: base = interval == 1 ? tr("Cada semana", "Weekly") : tr("Cada \(interval) semanas", "Every \(interval) weeks")
        case .MONTHLY: base = interval == 1 ? tr("Cada mes", "Monthly") : tr("Cada \(interval) meses", "Every \(interval) months")
        case .YEARLY: base = interval == 1 ? tr("Cada año", "Yearly") : tr("Cada \(interval) años", "Every \(interval) years")
        }
        if !byDay.isEmpty { base += " (" + byDay.sorted().map { Recurrence.short[$0]! }.joined(separator: ", ") + ")" }
        if let m = byMonthDay { base += tr(" (día \(m))", " (day \(m))") }
        return base
    }

    /// Short weekday names in the active language, keyed by ISO weekday.
    public static var short: [Int: String] {
        I18n.lang == .es
            ? [1: "lun", 2: "mar", 3: "mié", 4: "jue", 5: "vie", 6: "sáb", 7: "dom"]
            : [1: "Mon", 2: "Tue", 3: "Wed", 4: "Thu", 5: "Fri", 6: "Sat", 7: "Sun"]
    }

    public static func parse(_ rule: String?) -> Recurrence? {
        guard let rule, !rule.isEmpty else { return nil }
        var parts: [String: String] = [:]
        for p in rule.replacingOccurrences(of: "RRULE:", with: "").split(separator: ";") {
            let kv = p.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { parts[kv[0].trimmingCharacters(in: .whitespaces).uppercased()] = kv[1].trimmingCharacters(in: .whitespaces) }
        }
        guard let f = parts["FREQ"], let freq = Freq(rawValue: f) else { return nil }
        let interval = max(1, Int(parts["INTERVAL"] ?? "") ?? 1)
        let byDay = Set((parts["BYDAY"] ?? "").split(separator: ",").compactMap { code in codes.first { $0.value == code.trimmingCharacters(in: .whitespaces) }?.key })
        let byMonthDay = Int(parts["BYMONTHDAY"] ?? "").flatMap { (1...31).contains($0) ? $0 : nil }
        return Recurrence(freq: freq, interval: interval, byDay: byDay, byMonthDay: byMonthDay)
    }

    public static func describe(_ rule: String?) -> String { parse(rule)?.describe() ?? tr("No se repite", "Does not repeat") }

    /// Presets offered in forms.
    public static var presets: [(rule: String?, label: String)] {
        [
            (nil, tr("No se repite", "Does not repeat")),
            ("FREQ=DAILY", tr("Cada día", "Daily")),
            ("FREQ=WEEKLY", tr("Cada semana", "Weekly")),
            ("FREQ=WEEKLY;INTERVAL=2", tr("Cada 2 semanas", "Every 2 weeks")),
            ("FREQ=MONTHLY", tr("Cada mes", "Monthly")),
            ("FREQ=MONTHLY;INTERVAL=2", tr("Cada 2 meses", "Every 2 months")),
            ("FREQ=MONTHLY;INTERVAL=3", tr("Cada 3 meses", "Every 3 months")),
            ("FREQ=MONTHLY;INTERVAL=6", tr("Cada 6 meses", "Every 6 months")),
            ("FREQ=YEARLY", tr("Cada año", "Yearly")),
        ]
    }
}
