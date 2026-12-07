import Foundation

/// v1 modules; those without a dedicated screen keep the generic record form (same keys as Android).
public enum HomeModule: String, CaseIterable, Identifiable, Sendable {
    case finance, budgets, savings, avoided, categories, reports, laundry, groceries
    case home_shopping, inventory, pantry, maintenance, tasks, habits, subscriptions, payments, calendar, reminders, goals

    public var id: String { rawValue }
    public var key: String { rawValue }

    public var acceptsAmount: Bool {
        switch self {
        case .finance, .budgets, .savings, .avoided, .laundry, .groceries, .home_shopping, .subscriptions, .payments: true
        default: false
        }
    }

    private var texts: (es: String, esDesc: String, en: String, enDesc: String) {
        switch self {
        case .finance: ("Finanzas", "Movimientos, ingresos y gastos", "Finance", "Transactions, income and expenses")
        case .budgets: ("Presupuestos", "Límites y planificación", "Budgets", "Limits and planning")
        case .savings: ("Ahorros", "Ahorro y metas financieras", "Savings", "Savings and financial goals")
        case .avoided: ("Gastos evitados", "Ahorros por decisiones del hogar", "Avoided expenses", "Money saved by household decisions")
        case .categories: ("Categorías", "Organiza tu información", "Categories", "Organize your information")
        case .reports: ("Informes", "Resumen de tu actividad", "Reports", "Summary of your activity")
        case .laundry: ("Lavandería", "Servicios y gastos de lavado", "Laundry", "Laundry services and costs")
        case .groceries: ("Supermercado", "Productos y listas del mercado", "Groceries", "Grocery products and lists")
        case .home_shopping: ("Compras del hogar", "Ideas y compras por ambiente", "Home shopping", "Ideas and purchases by room")
        case .inventory: ("Inventario", "Objetos y existencias del hogar", "Inventory", "Household items and stock")
        case .pantry: ("Despensa", "Productos y fechas de vencimiento", "Pantry", "Products and expiry dates")
        case .maintenance: ("Mantenimiento", "Reparaciones y cuidados", "Maintenance", "Repairs and upkeep")
        case .tasks: ("Tareas", "Pendientes del hogar y personales", "Tasks", "Household and personal to-dos")
        case .habits: ("Hábitos", "Rutinas y seguimiento", "Habits", "Routines and tracking")
        case .subscriptions: ("Suscripciones", "Servicios y pagos recurrentes", "Subscriptions", "Recurring services and payments")
        case .payments: ("Pagos", "Historial de pagos", "Payments", "Payment history")
        case .calendar: ("Calendario", "Eventos y fechas importantes", "Calendar", "Events and important dates")
        case .reminders: ("Recordatorios", "Fechas que quieres recordar", "Reminders", "Dates you want to remember")
        case .goals: ("Objetivos", "Metas personales y del hogar", "Goals", "Personal and household goals")
        }
    }

    public var title: String { tr(texts.es, texts.en) }
    public var description: String { tr(texts.esDesc, texts.enDesc) }

    public static func of(_ key: String) -> HomeModule? { HomeModule(rawValue: key) }

    /// Modules that still use the generic record form (Android `LEGACY_MODULES`).
    public static let legacy: [HomeModule] = [.habits, .goals, .avoided]
}

/// A local HomeOS profile. Password material is never included in this model.
public struct HomeUser: Equatable, Sendable {
    public let id: Int64, name: String, email: String, firebaseUid: String?
    public init(id: Int64, name: String, email: String, firebaseUid: String? = nil) {
        self.id = id; self.name = name; self.email = email; self.firebaseUid = firebaseUid
    }
}

/// A generic but typed-by-module item stored in the local `records` table.
public struct HomeRecord: Identifiable, Equatable, Sendable {
    public var id: Int64, module: HomeModule, title: String, details: String, amountMinor: Int64, kind: String, status: String, dueDate: String
    public init(id: Int64 = 0, module: HomeModule, title: String, details: String = "", amountMinor: Int64 = 0, kind: String = "expense",
                status: String = "Pendiente", dueDate: String = "") {
        self.id = id; self.module = module; self.title = title; self.details = details; self.amountMinor = amountMinor
        self.kind = kind; self.status = status; self.dueDate = dueDate
    }
}

/// Ledger totals of the generic finance records, in integer cents.
public struct FinanceSummary: Equatable, Sendable {
    public var incomeMinor: Int64 = 0, expensesMinor: Int64 = 0, savingsMinor: Int64 = 0, avoidedMinor: Int64 = 0
    public init(incomeMinor: Int64 = 0, expensesMinor: Int64 = 0, savingsMinor: Int64 = 0, avoidedMinor: Int64 = 0) {
        self.incomeMinor = incomeMinor; self.expensesMinor = expensesMinor; self.savingsMinor = savingsMinor; self.avoidedMinor = avoidedMinor
    }
    public var balanceMinor: Int64 { incomeMinor - expensesMinor - savingsMinor }
}
