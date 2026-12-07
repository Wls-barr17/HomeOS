import XCTest
@testable import HomeOSKit

final class RecurrenceTests: XCTestCase {
    private func d(_ s: String) -> LocalDate { LocalDate.parse(s)! }
    override func tearDown() { I18n.shared.set(.en) }

    func testParsesAndSerializesRules() {
        let r = Recurrence.parse("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH")!
        XCTAssertEqual(r.freq, .WEEKLY)
        XCTAssertEqual(r.interval, 2)
        XCTAssertEqual(r.byDay, [1, 4])
        XCTAssertEqual(r.toRule(), "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH")
        XCTAssertNil(Recurrence.parse("FREQ=HOURLY"))
        XCTAssertNil(Recurrence.parse(nil))
    }

    func testDailyAndInterval() {
        let r = Recurrence.parse("FREQ=DAILY;INTERVAL=3")!
        XCTAssertEqual(r.nextAfter(d("2026-01-01"), d("2026-01-01")), d("2026-01-04"))
        XCTAssertEqual(r.nextAfter(d("2026-01-01"), d("2026-01-05")), d("2026-01-07"))
    }

    func testWeeklyByDayAcrossWeeks() {
        let r = Recurrence.parse("FREQ=WEEKLY;BYDAY=TU,FR")!
        let anchor = d("2026-12-01") // Tuesday
        XCTAssertEqual(anchor.dayOfWeek, 2)
        XCTAssertEqual(r.nextAfter(anchor, anchor), d("2026-12-04"))
        XCTAssertEqual(r.nextAfter(anchor, d("2026-12-04")), d("2026-12-08"))
        XCTAssertEqual(r.between(anchor, d("2026-11-01"), d("2026-12-11")), [d("2026-12-01"), d("2026-12-04"), d("2026-12-08"), d("2026-12-11")])
    }

    func testBiweeklySkipsOffWeeks() {
        let r = Recurrence.parse("FREQ=WEEKLY;INTERVAL=2")!
        let anchor = d("2026-12-07") // Monday
        XCTAssertEqual(r.nextAfter(anchor, anchor), d("2026-12-21"))
        XCTAssertFalse(r.matches(anchor, d("2026-12-14")))
    }

    func testMonthlyPinnedDayDoesNotDrift() {
        let r = Recurrence.parse("FREQ=MONTHLY;BYMONTHDAY=31")!
        let anchor = d("2026-01-31")
        let feb = r.nextAfter(anchor, anchor)
        XCTAssertEqual(feb, d("2026-02-28"))
        XCTAssertEqual(r.nextAfter(feb, feb), d("2026-03-31"))
    }

    func testMonthlyEveryThreeMonthsAndYearlyLeapDay() {
        XCTAssertEqual(Recurrence.parse("FREQ=MONTHLY;INTERVAL=3")!.nextAfter(d("2026-01-15"), d("2026-01-15")), d("2026-04-15"))
        XCTAssertEqual(Recurrence.parse("FREQ=YEARLY")!.nextAfter(d("2024-02-29"), d("2024-02-29")), d("2025-02-28"))
    }

    func testDescribesInEachLanguage() {
        I18n.shared.set(.en)
        XCTAssertEqual(Recurrence.describe("FREQ=MONTHLY;BYMONTHDAY=5"), "Monthly (day 5)")
        XCTAssertEqual(Recurrence.describe("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH"), "Every 2 weeks (Mon, Thu)")
        XCTAssertEqual(Recurrence.describe(nil), "Does not repeat")
        I18n.shared.set(.es)
        XCTAssertEqual(Recurrence.describe("FREQ=MONTHLY;BYMONTHDAY=5"), "Cada mes (día 5)")
        XCTAssertEqual(Recurrence.describe("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH"), "Cada 2 semanas (lun, jue)")
    }
}

final class FormatsTests: XCTestCase {
    override func tearDown() { Money.setCurrency(nil); I18n.shared.set(.en) }

    func testParsesMoneyInputs() {
        XCTAssertEqual(Money.parse("12.500"), 1_250_000)
        XCTAssertEqual(Money.parse("12500"), 1_250_000)
        XCTAssertEqual(Money.parse("12500,50"), 1_250_050)
        XCTAssertEqual(Money.parse("12,500.50"), 1_250_050)
        XCTAssertEqual(Money.parse("$ 1.250.000"), 125_000_000)
        XCTAssertEqual(Money.parse("1,000,000"), 100_000_000)
        XCTAssertEqual(Money.parse("1.000,50"), 100_050)
        XCTAssertEqual(Money.parse("US$ 1,000.00"), 100_000)
        XCTAssertNil(Money.parse("abc"))
        XCTAssertNil(Money.parse(""))
    }

    func testFormatsEachCurrency() {
        XCTAssertEqual(Money.format(100_000_000, currency: "COP"), "$ 1.000.000")
        XCTAssertEqual(Money.format(125_050, currency: "COP"), "$ 1.250,50")
        XCTAssertEqual(Money.format(0, currency: "COP"), "$ 0")
        XCTAssertEqual(Money.format(-8_500_000, currency: "COP"), "-$ 85.000")
        XCTAssertEqual(Money.format(100_000, currency: "USD"), "US$ 1,000.00")
        XCTAssertEqual(Money.format(123_456_789, currency: "USD"), "US$ 1,234,567.89")
        XCTAssertEqual(Money.format(5, currency: "USD"), "US$ 0.05")
        XCTAssertEqual(Money.format(-1_230, currency: "USD"), "-US$ 12.30")
        Money.setCurrency("USD"); XCTAssertEqual(Money.format(100_000), "US$ 1,000.00")
        Money.setCurrency("EUR"); XCTAssertEqual(Money.currency, "COP")
        XCTAssertEqual(Money.editable(1_250_000), "12500")
        XCTAssertEqual(Money.editable(1_250_050), "12500.5")
    }

    func testQuantitiesAndUnits() {
        XCTAssertEqual(Qty.parse("1,5"), 1500)
        XCTAssertEqual(Qty.parse("0.25"), 250)
        XCTAssertEqual(Qty.format(1500), "1.5")
        XCTAssertEqual(Qty.format(2000), "2")
        XCTAssertNil(Qty.parse("-1"))
        I18n.shared.set(.en)
        XCTAssertEqual(Qty.unitLabel("un"), "pc")
        XCTAssertEqual(Qty.unitCode("pc"), "un")
        XCTAssertEqual(Qty.unitCode("Pack"), "paquete")
        I18n.shared.set(.es)
        XCTAssertEqual(Qty.unitLabel("un"), "un")
    }

    func testDatesFollowTheLanguage() {
        let d = LocalDate(2026, 12, 6)
        I18n.shared.set(.en)
        XCTAssertEqual(Dates.show(d), "Dec 6, 2026")
        XCTAssertEqual(Dates.showShort(d), "Sun, Dec 6")
        XCTAssertEqual(Dates.showMonth(YearMonth(2026, 12)), "December 2026")
        I18n.shared.set(.es)
        XCTAssertEqual(Dates.show(d), "6 dic 2026")
        XCTAssertEqual(Dates.showMonth(YearMonth(2026, 12)), "Diciembre 2026")
        XCTAssertEqual(Dates.parseInput("20/11/2026"), LocalDate(2026, 11, 20))
        XCTAssertEqual(Dates.parseInput("2026-11-20"), LocalDate(2026, 11, 20))
        XCTAssertNil(Dates.parseInput("mañana"))
        XCTAssertEqual(Dates.dateOf(Dates.toMs(d)), d)
    }

    func testPasswordHashing() {
        let h = PasswordHasher.create("ClaveSegura2026")
        XCTAssertTrue(PasswordHasher.verify("ClaveSegura2026", salt: h.salt, expected: h.hash))
        XCTAssertFalse(PasswordHasher.verify("otra", salt: h.salt, expected: h.hash))
        XCTAssertNotEqual(PasswordHasher.create("ClaveSegura2026").salt, h.salt)
    }
}

final class StoreTests: XCTestCase {
    func testSchemaCreatesAndStoreWritesOutboxAndHistory() throws {
        let db = try SQLiteDatabase(path: ":memory:")
        try Schema.migrate(db)
        let hid = newId()
        try db.insert("household", ["id": hid, "name": "Test", "created_at": Int64(0), "updated_at": Int64(0)])
        let store = Store(db: db) { Scope(householdId: hid, actorKey: "me", cloud: true) }
        var acc = try store.save(Account(householdId: hid, name: "Cash", type: .CASH))
        XCTAssertEqual(try store.list(Account.self).map(\.name), ["Cash"])
        acc.name = "Wallet"
        try store.save(acc)
        XCTAssertEqual(try store.get(Account.self, acc.id)?.name, "Wallet")
        XCTAssertEqual(try store.scalar("SELECT version FROM account WHERE id = ?", [acc.id]), 2)
        // Outbox keeps only the latest state of the account (+ one per activity entry).
        XCTAssertEqual(try store.scalar("SELECT COUNT(*) FROM sync_outbox WHERE collection = 'accounts'"), 1)
        XCTAssertEqual(try store.scalar("SELECT COUNT(*) FROM activity_log"), 2)
        try store.softDelete("account", acc.id)
        XCTAssertTrue(try store.list(Account.self).isEmpty)
        // A failing transaction rolls everything back.
        XCTAssertThrowsError(try store.tx {
            try store.save(Account(householdId: hid, name: "Temp"))
            throw HomeError.user("boom")
        })
        XCTAssertEqual(try store.scalar("SELECT COUNT(*) FROM account WHERE name = 'Temp'"), 0)
    }
}
