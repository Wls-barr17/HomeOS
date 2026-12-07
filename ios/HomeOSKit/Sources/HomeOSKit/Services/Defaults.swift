import Foundation

/// Names of the records the app creates by itself (seed data), in both languages.
///
/// Code never looks these up by a literal name: it uses `matches`, which accepts either language, so automations keep
/// working after the user switches language.
public enum Defaults: String, CaseIterable, Sendable {
    // Accounts
    case CASH, SAVINGS
    // Expense categories
    case GROCERIES, UTILITIES, RENT, TRANSPORT, HEALTH, CLEANING, MAINTENANCE, ENTERTAINMENT, SUBSCRIPTIONS, EDUCATION, OTHER_EXPENSE
    // Income categories
    case SALARY, OTHER_INCOME
    // Storage locations
    case FRIDGE, FREEZER, PANTRY, BATHROOM, LAUNDRY_ROOM
    // Shopping lists
    case GROCERY_LIST, HOME_LIST

    private var spec: (es: String, en: String, color: String?, kind: CategoryKind?) {
        switch self {
        case .CASH: ("Efectivo", "Cash", nil, nil)
        case .SAVINGS: ("Ahorros", "Savings", nil, nil)
        case .GROCERIES: ("Mercado", "Groceries", "green", .EXPENSE)
        case .UTILITIES: ("Servicios públicos", "Utilities", "blue", .EXPENSE)
        case .RENT: ("Arriendo/Administración", "Rent & HOA fees", "purple", .EXPENSE)
        case .TRANSPORT: ("Transporte", "Transportation", "orange", .EXPENSE)
        case .HEALTH: ("Salud", "Health", "red", .EXPENSE)
        case .CLEANING: ("Aseo y hogar", "Cleaning & household", "teal", .EXPENSE)
        case .MAINTENANCE: ("Mantenimiento", "Maintenance", "brown", .EXPENSE)
        case .ENTERTAINMENT: ("Entretenimiento", "Entertainment", "pink", .EXPENSE)
        case .SUBSCRIPTIONS: ("Suscripciones", "Subscriptions", "indigo", .EXPENSE)
        case .EDUCATION: ("Educación", "Education", "cyan", .EXPENSE)
        case .OTHER_EXPENSE: ("Otros", "Other", "gray", .EXPENSE)
        case .SALARY: ("Salario", "Salary", "green", .INCOME)
        case .OTHER_INCOME: ("Otros ingresos", "Other income", "teal", .INCOME)
        case .FRIDGE: ("Nevera", "Fridge", nil, nil)
        case .FREEZER: ("Congelador", "Freezer", nil, nil)
        case .PANTRY: ("Despensa", "Pantry", nil, nil)
        case .BATHROOM: ("Baño", "Bathroom", nil, nil)
        case .LAUNDRY_ROOM: ("Lavandería", "Laundry room", nil, nil)
        case .GROCERY_LIST: ("Mercado", "Groceries", nil, nil)
        case .HOME_LIST: ("Compras del hogar", "Home shopping", nil, nil)
        }
    }

    public var es: String { spec.es }
    public var en: String { spec.en }
    public var color: String? { spec.color }
    public var kind: CategoryKind? { spec.kind }

    /// Name in the active language.
    public var label: String { tr(es, en) }
    public func nameIn(_ lang: Lang) -> String { lang == .es ? es : en }
    public func matches(_ name: String?) -> Bool {
        guard let name else { return false }
        return name.caseInsensitiveCompare(es) == .orderedSame || name.caseInsensitiveCompare(en) == .orderedSame
    }
    /// The first of `items` named like this default, in either language.
    public func firstIn<X>(_ items: [X], _ name: (X) -> String) -> X? { items.first { matches(name($0)) } }

    public static let ACCOUNTS: [Defaults] = [.CASH, .SAVINGS]
    public static let EXPENSE_CATEGORIES: [Defaults] = allCases.filter { $0.kind == .EXPENSE }
    public static let INCOME_CATEGORIES: [Defaults] = allCases.filter { $0.kind == .INCOME }
    public static let LOCATIONS: [Defaults] = [.FRIDGE, .FREEZER, .PANTRY, .BATHROOM, .LAUNDRY_ROOM]
    public static let LISTS: [Defaults] = [.GROCERY_LIST, .HOME_LIST]

    /// "Hogar de Laura" / "Laura's home".
    public static func householdName(_ firstName: String) -> String { tr("Hogar de \(firstName)", "\(firstName)'s home") }

    /// The default household name in `lang`, or nil if `name` is not a default name.
    public static func householdNameIn(_ name: String, _ lang: Lang) -> String? {
        let first: String
        let esPrefix = "Hogar de ", enSuffix = "'s home"
        if name.hasPrefix(esPrefix), name.count > esPrefix.count, !name.contains("\n") {
            first = String(name.dropFirst(esPrefix.count))
        } else if name.hasSuffix(enSuffix), name.count > enSuffix.count, !name.contains("\n") {
            first = String(name.dropLast(enSuffix.count))
        } else {
            return nil
        }
        return lang == .es ? "Hogar de \(first)" : "\(first)'s home"
    }

    /// Renames the seed records of the current household to `lang` (accounts, categories, locations, lists and the
    /// default household name). Records the user named differently are left alone. Returns how many were renamed.
    @discardableResult
    public static func relocalize(_ store: Store, _ households: HouseholdService, _ lang: Lang = I18n.lang) throws -> Int {
        try store.tx {
            var n = 0
            func target(_ name: String, _ pool: [Defaults]) -> String? {
                guard let t = pool.first(where: { $0.matches(name) })?.nameIn(lang), t != name else { return nil }
                return t
            }
            for var a in try store.list(Account.self) {
                if let t = target(a.name, ACCOUNTS) { a.name = t; try store.save(a); n += 1 }
            }
            for var c in try store.list(FinanceCategory.self) {
                if let t = target(c.name, c.kind == .EXPENSE ? EXPENSE_CATEGORIES : INCOME_CATEGORIES) { c.name = t; try store.save(c); n += 1 }
            }
            for var l in try store.list(StorageLocation.self) {
                if let t = target(l.name, LOCATIONS) { l.name = t; try store.save(l); n += 1 }
            }
            for var l in try store.list(ShoppingList.self) {
                if let t = target(l.name, LISTS) { l.name = t; try store.save(l); n += 1 }
            }
            if let h = try households.household(), let t = householdNameIn(h.name, lang), t != h.name {
                try households.rename(t); n += 1
            }
            return n
        }
    }
}
