import Foundation
import Combine

public func newId() -> String { UUID().uuidString.lowercased() }

// MARK: - Money

/// Money is stored as integer minor units (cents), as on Android.
public final class Money: ObservableObject {
    public static let shared = Money()
    public static let supported = ["COP", "USD"]
    @Published public private(set) var currency: String = "COP"
    private init() {}

    public static var currency: String { shared.currency }

    public static func setCurrency(_ code: String?) {
        let c = code?.uppercased()
        let value = (c.map { supported.contains($0) } ?? false) ? c! : "COP"
        if Thread.isMainThread { shared.currency = value } else { DispatchQueue.main.sync { shared.currency = value } }
    }

    /// Accepts "12.500", "12500", "12500,50" and "12,500.50" style inputs.
    public static func parse(_ input: String) -> Int64? {
        var s = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "$", with: "")
        if s.hasPrefix("US") { s.removeFirst(2) }
        if s.isEmpty { return nil }
        let lastComma = s.lastIndex(of: ",").map { s.distance(from: s.startIndex, to: $0) }
        let lastDot = s.lastIndex(of: ".").map { s.distance(from: s.startIndex, to: $0) }
        var decimalSep: Character?
        if let c = lastComma, let d = lastDot { decimalSep = c > d ? "," : "." }
        else if let c = lastComma { decimalSep = (1...2).contains(s.count - c - 1) ? "," : nil }
        else if let d = lastDot { decimalSep = (1...2).contains(s.count - d - 1) ? "." : nil }
        if let sep = decimalSep {
            let other: Character = sep == "," ? "." : ","
            s = String(s.filter { $0 != other }.map { $0 == sep ? "." : $0 })
        } else {
            s = s.filter { $0 != "," && $0 != "." }
        }
        guard s.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard let units = Int64(parts[0]) else { return nil }
        var cents: Int64 = 0
        if parts.count == 2 {
            let frac = parts[1].count == 1 ? parts[1] + "0" : parts[1]
            cents = Int64(frac) ?? 0
        }
        let (m, o1) = units.multipliedReportingOverflow(by: 100)
        let (r, o2) = m.addingReportingOverflow(cents)
        return (o1 || o2) ? nil : r
    }

    /// COP: `$ 1.000.000` (dot thousands; decimals only when there are cents, with a comma).
    /// USD: `US$ 1,000.00` (comma thousands; always two decimals).
    public static func format(_ minor: Int64, currency: String? = nil) -> String {
        let usd = (currency ?? Money.currency) == "USD"
        let negative = minor < 0
        let absMinor = minor.magnitude
        let units = absMinor / 100, cents = absMinor % 100
        var digits = Array(String(units))
        var grouped = ""
        while digits.count > 3 {
            grouped = (usd ? "," : ".") + String(digits.suffix(3)) + grouped
            digits.removeLast(3)
        }
        grouped = String(digits) + grouped
        let showCents = usd || cents != 0
        let centsText = showCents ? (usd ? "." : ",") + String(format: "%02d", cents) : ""
        return (negative ? "-" : "") + (usd ? "US$ " : "$ ") + grouped + centsText
    }

    /// "$ 1.000.000" / "US$ 1,000.00", used in labels and settings.
    public static func example(_ currency: String) -> String { format(currency == "USD" ? 100_000 : 100_000_000, currency: currency) }

    /// Text for editing an amount: "12500" or "12500.5".
    public static func editable(_ minor: Int64?) -> String {
        guard let m = minor else { return "" }
        if m % 100 == 0 { return String(m / 100) }
        var s = String(format: "%.2f", Double(m) / 100)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }
}

// MARK: - Quantities

/// Quantities are stored in thousandths (1.5 kg = 1500). Unit codes are stored language-neutral ("un").
public enum Qty {
    public static func parse(_ input: String) -> Int64? {
        let s = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let d = Decimal(string: s, locale: Locale(identifier: "en_US")), d >= 0, !s.isEmpty,
              s.range(of: #"^\d+(\.\d+)?$"#, options: .regularExpression) != nil else { return nil }
        var scaled = d * 1000, rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    public static func format(_ milli: Int64) -> String {
        if milli % 1000 == 0 { return String(milli / 1000) }
        var s = String(format: "%.3f", Double(milli) / 1000)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }

    public static let units = ["un", "g", "kg", "ml", "l", "paquete", "caja", "bolsa", "lata", "botella", "docena"]
    public static let defaultUnit = "un"
    private static let english = ["un": "pc", "paquete": "pack", "caja": "box", "bolsa": "bag", "lata": "can", "botella": "bottle", "docena": "dozen"]

    /// How a stored unit code is shown: "un" → "pc" in English.
    public static func unitLabel(_ code: String) -> String { I18n.lang == .es ? code : (english[code] ?? code) }

    /// Stored code for what the user typed: "pc" → "un", "pack" → "paquete"; anything else unchanged.
    public static func unitCode(_ input: String) -> String {
        let t = input.trimmingCharacters(in: .whitespaces)
        if ["pcs", "unit", "units"].contains(t.lowercased()) { return "un" }
        return english.first { $0.value.caseInsensitiveCompare(t) == .orderedSame }?.key ?? t
    }
}

// MARK: - Dates

/// A calendar date without time or zone, stored as ISO "yyyy-MM-dd" (Android's LocalDate).
public struct LocalDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int, month: Int, day: Int

    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }()

    public init(_ year: Int, _ month: Int, _ day: Int) { self.year = year; self.month = month; self.day = day }

    init(date: Date) {
        let c = LocalDate.utc.dateComponents([.year, .month, .day], from: date)
        self.init(c.year!, c.month!, c.day!)
    }

    var date: Date { LocalDate.utc.date(from: DateComponents(year: year, month: month, day: day))! }

    public static func parse(_ s: String?) -> LocalDate? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), s.count == 10 else { return nil }
        let p = s.split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]), (1...12).contains(m), d >= 1 else { return nil }
        let candidate = LocalDate(y, m, 1)
        guard d <= candidate.lengthOfMonth else { return nil }
        return LocalDate(y, m, d)
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var iso: String { description }

    public static func < (a: LocalDate, b: LocalDate) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    public func plusDays(_ n: Int) -> LocalDate { LocalDate(date: LocalDate.utc.date(byAdding: .day, value: n, to: date)!) }
    public func plusMonths(_ n: Int) -> LocalDate { LocalDate(date: LocalDate.utc.date(byAdding: .month, value: n, to: date)!) }
    public func plusYears(_ n: Int) -> LocalDate { LocalDate(date: LocalDate.utc.date(byAdding: .year, value: n, to: date)!) }
    public func minusDays(_ n: Int) -> LocalDate { plusDays(-n) }

    /// ISO weekday: 1 = Monday … 7 = Sunday.
    public var dayOfWeek: Int { let w = LocalDate.utc.component(.weekday, from: date); return w == 1 ? 7 : w - 1 }
    public var lengthOfMonth: Int { LocalDate.utc.range(of: .day, in: .month, for: LocalDate(year, month, 1).date)!.count }
    public func withDay(_ d: Int) -> LocalDate { LocalDate(year, month, min(d, lengthOfMonth)) }
    public var firstOfMonth: LocalDate { LocalDate(year, month, 1) }
    /// Monday of this date's week.
    public var monday: LocalDate { plusDays(1 - dayOfWeek) }
    public func daysUntil(_ other: LocalDate) -> Int { LocalDate.utc.dateComponents([.day], from: date, to: other.date).day! }
    public var yearMonth: YearMonth { YearMonth(year, month) }
}

/// "2026-12" (Android's YearMonth).
public struct YearMonth: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int, month: Int
    public init(_ year: Int, _ month: Int) { self.year = year; self.month = month }
    public static func parse(_ s: String) -> YearMonth? {
        let p = s.split(separator: "-"); guard p.count == 2, let y = Int(p[0]), let m = Int(p[1]), (1...12).contains(m) else { return nil }
        return YearMonth(y, m)
    }
    public var description: String { String(format: "%04d-%02d", year, month) }
    public static func < (a: YearMonth, b: YearMonth) -> Bool { (a.year, a.month) < (b.year, b.month) }
    public var first: LocalDate { LocalDate(year, month, 1) }
    public var last: LocalDate { first.withDay(31) }
    public func plus(_ n: Int) -> YearMonth { first.plusMonths(n).yearMonth }
}

/// Wall-clock time "HH:mm".
public struct LocalTime: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let hour: Int, minute: Int
    public init(_ hour: Int, _ minute: Int) { self.hour = hour; self.minute = minute }
    public static func parse(_ s: String?) -> LocalTime? {
        guard let p = s?.trimmingCharacters(in: .whitespaces).split(separator: ":"), p.count >= 2,
              let h = Int(p[0]), let m = Int(p[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
        return LocalTime(h, m)
    }
    public var description: String { String(format: "%02d:%02d", hour, minute) }
    public static func < (a: LocalTime, b: LocalTime) -> Bool { (a.hour, a.minute) < (b.hour, b.minute) }
}

public enum Dates {
    /// Household time zone (Colombia), as on Android.
    public static var zone = TimeZone(identifier: "America/Bogota")!
    /// Tests can pin "now".
    public static var clock: () -> Date = { Date() }

    static var zoned: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = zone; return c }

    public static func today() -> LocalDate { dateOf(nowMs()) }
    public static func nowMs() -> Int64 { Int64((clock().timeIntervalSince1970 * 1000).rounded()) }
    public static func month(_ d: LocalDate? = nil) -> String { (d ?? today()).yearMonth.description }

    public static func toMs(_ d: LocalDate, _ t: LocalTime = LocalTime(9, 0)) -> Int64 {
        let date = zoned.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: t.hour, minute: t.minute))!
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
    public static func dateOf(_ ms: Int64) -> LocalDate {
        let c = zoned.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        return LocalDate(c.year!, c.month!, c.day!)
    }
    public static func timeOf(_ ms: Int64) -> LocalTime {
        let c = zoned.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        return LocalTime(c.hour!, c.minute!)
    }

    /// Parses user input as ISO (2026-12-31) or d/M/yyyy.
    public static func parseInput(_ s: String) -> LocalDate? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if let d = LocalDate.parse(t) { return d }
        let p = t.split(separator: "/")
        guard p.count == 3, let d = Int(p[0]), let m = Int(p[1]), let y = Int(p[2]) else { return nil }
        return LocalDate.parse(String(format: "%04d-%02d-%02d", y, m, d))
    }

    private static func fmt(_ pattern: String, _ date: Date, utc: Bool = true) -> String {
        let f = DateFormatter()
        f.locale = I18n.locale
        f.timeZone = utc ? TimeZone(identifier: "UTC") : zone
        f.dateFormat = pattern
        return f.string(from: date)
    }
    private static var es: Bool { I18n.lang == .es }

    /// "Dec 6, 2026" / "6 dic 2026".
    public static func show(_ d: LocalDate?) -> String {
        guard let d else { return "" }
        return fmt(es ? "d MMM yyyy" : "MMM d, yyyy", d.date).replacingOccurrences(of: ".", with: "")
    }
    public static func showIso(_ s: String?) -> String { LocalDate.parse(s).map { show($0) } ?? (s ?? "") }
    /// "Sun, Dec 6" / "Dom 6 dic".
    public static func showShort(_ d: LocalDate) -> String {
        let s = fmt(es ? "EEE d MMM" : "EEE, MMM d", d.date).replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }
    /// "December 2026" / "Diciembre 2026".
    public static func showMonth(_ m: YearMonth) -> String {
        let s = fmt("LLLL", m.first.date)
        return s.prefix(1).uppercased() + s.dropFirst() + " \(m.year)"
    }
    public static func showDateTime(_ ms: Int64) -> String {
        fmt(es ? "d MMM yyyy, h:mm a" : "MMM d, yyyy, h:mm a", Date(timeIntervalSince1970: Double(ms) / 1000), utc: false)
            .replacingOccurrences(of: ".", with: "")
    }
    /// Weekday initials for calendar headers, Monday first.
    public static var weekdayInitials: [String] { es ? ["L", "M", "M", "J", "V", "S", "D"] : ["M", "T", "W", "T", "F", "S", "S"] }
}
