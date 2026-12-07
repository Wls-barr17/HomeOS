import SwiftUI
import HomeOSKit

/// Top-level modules (Android's `Route.Top`). The first five are the bottom tabs; the rest live under "More".
enum TopRoute: String, CaseIterable, Identifiable, Hashable {
    case dashboard, finance, shopping, tasks, more
    case inventory, meals, calendar, reminders, laundry, waste, maintenance, documents, reports, activity, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: tr("Inicio", "Home")
        case .finance: tr("Finanzas", "Finance")
        case .shopping: tr("Compras", "Shopping")
        case .tasks: tr("Tareas", "Tasks")
        case .more: tr("Más", "More")
        case .inventory: tr("Inventario", "Inventory")
        case .meals: tr("Comidas", "Meals")
        case .calendar: tr("Calendario", "Calendar")
        case .reminders: tr("Recordatorios", "Reminders")
        case .laundry: tr("Lavandería", "Laundry")
        case .waste: tr("Residuos", "Waste")
        case .maintenance: tr("Mantenimiento", "Maintenance")
        case .documents: tr("Documentos", "Documents")
        case .reports: tr("Reportes", "Reports")
        case .activity: tr("Historial", "History")
        case .settings: tr("Ajustes", "Settings")
        }
    }

    var description: String {
        switch self {
        case .dashboard: tr("Resumen del hogar", "Household overview")
        case .finance: tr("Movimientos, presupuestos, facturas", "Transactions, budgets, bills")
        case .shopping: tr("Listas de mercado", "Grocery lists")
        case .tasks: tr("Pendientes y rutinas", "To-dos and routines")
        case .more: tr("Todos los módulos", "All modules")
        case .inventory: tr("Existencias, vencimientos y alertas", "Stock, expiry dates and alerts")
        case .meals: tr("Plan semanal y recetas", "Weekly plan and recipes")
        case .calendar: tr("Todo lo programado", "Everything scheduled")
        case .reminders: tr("Avisos y rutinas", "Alerts and routines")
        case .laundry: tr("Lavadas y ciclos", "Loads and cycles")
        case .waste: tr("Horarios de recolección", "Collection schedules")
        case .maintenance: tr("Activos, reparaciones y preventivo", "Assets, repairs and preventive care")
        case .documents: tr("Facturas, garantías y contratos", "Invoices, warranties and contracts")
        case .reports: tr("Resumen mensual", "Monthly summary")
        case .activity: tr("Actividad del hogar", "Household activity")
        case .settings: tr("Hogar, apariencia y sincronización", "Household, appearance and sync")
        }
    }

    /// SF Symbol equivalent of the Android Material icon.
    var icon: String {
        switch self {
        case .dashboard: "house.fill"                       // Home
        case .finance: "wallet.bifold.fill"                 // AccountBalanceWallet
        case .shopping: "cart.fill"                         // ShoppingCart
        case .tasks: "checkmark.circle"                     // TaskAlt
        case .more: "square.grid.3x3.fill"                  // Apps
        case .inventory: "shippingbox.fill"                 // Inventory2
        case .meals: "fork.knife"                           // Restaurant
        case .calendar: "calendar"                          // CalendarMonth
        case .reminders: "bell.badge.fill"                  // NotificationsActive
        case .laundry: "washer.fill"                        // LocalLaundryService
        case .waste: "trash.fill"                           // Delete
        case .maintenance: "wrench.and.screwdriver.fill"    // Build
        case .documents: "doc.text.fill"                    // Description
        case .reports: "chart.bar.xaxis"                    // Assessment
        case .activity: "clock.arrow.circlepath"            // History
        case .settings: "gearshape.fill"                    // Settings
        }
    }

    /// Bottom-bar tab for this route, if it is one.
    var tab: HomeTab? { HomeTab(rawValue: rawValue) }

    /// Notification/deep-link targets, as on Android (`Route.fromTarget`).
    static func fromTarget(_ target: String?) -> TopRoute? {
        switch target {
        case "finance": .finance
        case "inventory": .inventory
        case "tasks": .tasks
        case "reports": .reports
        case "maintenance": .maintenance
        case "documents": .documents
        case "waste": .waste
        case "laundry": .laundry
        case "reminders": .reminders
        case "shopping": .shopping
        default: nil
        }
    }
}

/// Bottom-bar tabs (Android's `Route.BOTTOM`).
enum HomeTab: String, CaseIterable, Identifiable, Hashable {
    case dashboard, finance, shopping, tasks, more
    var id: String { rawValue }
    var route: TopRoute { TopRoute(rawValue: rawValue) ?? .dashboard }
}

/// Anything that can be pushed on a tab's `NavigationStack`.
enum Route: Hashable {
    case top(TopRoute)
    case shoppingList(id: String)
    case recipe(id: String)
    /// v1 module records without a dedicated screen ("habits", "goals", "avoided"…).
    case legacy(module: String)
}

/// v1 modules kept visible under "Other records" (Android's LEGACY_MODULES).
enum LegacyModule: String, CaseIterable, Identifiable {
    case habits, goals, avoided
    var id: String { rawValue }
    var title: String {
        switch self {
        case .habits: tr("Hábitos", "Habits")
        case .goals: tr("Objetivos", "Goals")
        case .avoided: tr("Gastos evitados", "Avoided expenses")
        }
    }
    var description: String {
        switch self {
        case .habits: tr("Rutinas y seguimiento", "Routines and tracking")
        case .goals: tr("Metas personales y del hogar", "Personal and household goals")
        case .avoided: tr("Ahorros por decisiones del hogar", "Money saved by household decisions")
        }
    }
    var icon: String {
        switch self { case .habits: "repeat"; case .goals: "target"; case .avoided: "banknote" }
    }
}

/// Maps a route to its screen. Screens live in `Screens/`, one file each.
struct RouteDestination: View {
    let route: Route

    var body: some View {
        switch route {
        case .top(let top): TopDestination(route: top)
        case .shoppingList(let id): ShoppingListScreen(listId: id)
        case .recipe(let id): RecipeScreen(recipeId: id)
        case .legacy(let module): RecordsScreen(module: module)
        }
    }
}

struct TopDestination: View {
    let route: TopRoute

    var body: some View {
        switch route {
        case .dashboard: DashboardScreen()
        case .finance: FinanceScreen()
        case .shopping: ShoppingScreen()
        case .tasks: TasksScreen()
        case .more: MoreScreen()
        case .inventory: InventoryScreen()
        case .meals: MealsScreen()
        case .calendar: CalendarScreen()
        case .reminders: RemindersScreen()
        case .laundry: LaundryScreen()
        case .waste: WasteScreen()
        case .maintenance: MaintenanceScreen()
        case .documents: DocumentsScreen()
        case .reports: ReportsScreen()
        case .activity: ActivityScreen()
        case .settings: SettingsScreen()
        }
    }
}
