import XCTest
@testable import HomeOSKit

final class DefaultsTests: XCTestCase {
    override func tearDown() { I18n.shared.set(.en) }

    func testSeedNamesMatchInEitherLanguage() {
        XCTAssertTrue(Defaults.GROCERIES.matches("Mercado"))
        XCTAssertTrue(Defaults.GROCERIES.matches("groceries"))
        XCTAssertFalse(Defaults.GROCERIES.matches("Mercado Libre"))
        XCTAssertEqual(Defaults.PANTRY.nameIn(.en), "Pantry")
        XCTAssertEqual(Defaults.PANTRY.nameIn(.es), "Despensa")
        struct Loc: Equatable { let name: String }
        XCTAssertEqual(Defaults.PANTRY.firstIn([Loc(name: "Nevera"), Loc(name: "Despensa")], { $0.name }), Loc(name: "Despensa"))
    }

    func testEveryDefaultHasBothNamesAndCategoriesHaveColors() {
        for d in Defaults.allCases { XCTAssertTrue(!d.es.isEmpty && !d.en.isEmpty, d.rawValue) }
        for d in Defaults.EXPENSE_CATEGORIES + Defaults.INCOME_CATEGORIES { XCTAssertNotNil(d.color, d.rawValue) }
        XCTAssertEqual(Defaults.EXPENSE_CATEGORIES.count, 11)
        XCTAssertEqual(Defaults.INCOME_CATEGORIES.count, 2)
    }

    func testDefaultHouseholdNameSwitchesLanguage() {
        XCTAssertEqual(Defaults.householdNameIn("Hogar de Laura", .en), "Laura's home")
        XCTAssertEqual(Defaults.householdNameIn("Laura's home", .es), "Hogar de Laura")
        XCTAssertEqual(Defaults.householdNameIn("Hogar de Laura", .es), "Hogar de Laura")
        XCTAssertNil(Defaults.householdNameIn("Casa Laura", .en)) // named by the user: untouched
        I18n.shared.set(.es); XCTAssertEqual(Defaults.householdName("Ana"), "Hogar de Ana")
        I18n.shared.set(.en); XCTAssertEqual(Defaults.householdName("Ana"), "Ana's home")
    }
}
