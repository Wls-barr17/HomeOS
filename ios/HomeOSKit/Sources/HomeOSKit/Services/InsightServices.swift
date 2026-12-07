import Foundation

public enum AgendaKind: Int, CaseIterable, Sendable, Labeled {
    case TASK, BILL, MEAL, WASTE, MAINTENANCE, EVENT, LAUNDRY, REMINDER, REPAIR
    public var label: String {
        switch self {
        case .TASK: tr("Tarea", "Task"); case .BILL: tr("Factura", "Bill"); case .MEAL: tr("Comida", "Meal")
        case .WASTE: tr("Residuos", "Waste"); case .MAINTENANCE: tr("Mantenimiento", "Maintenance"); case .EVENT: tr("Evento", "Event")
        case .LAUNDRY: tr("Lavandería", "Laundry"); case .REMINDER: tr("Recordatorio", "Reminder"); case .REPAIR: tr("Reparación", "Repair")
        }
    }
}

public struct AgendaItem: Hashable, Identifiable, Sendable {
    public let date: LocalDate, kind: AgendaKind, title: String, detail: String?, refId: String?
    public init(date: LocalDate, kind: AgendaKind, title: String, detail: String? = nil, refId: String? = nil) {
        self.date = date; self.kind = kind; self.title = title; self.detail = detail; self.refId = refId
    }
    public var id: String { "\(date.iso)|\(kind.rawValue)|\(refId ?? title)" }
}

/// Start and end (inclusive, last millisecond) of a day range in the household time zone.
func dayRangeMs(_ from: LocalDate, _ to: LocalDate) -> (Int64, Int64) {
    (Dates.toMs(from, LocalTime(0, 0)), Dates.toMs(to.plusDays(1), LocalTime(0, 0)) - 1)
}

/// Unified calendar built from every module (no table of its own besides manual events).
public final class CalendarService {
    let store: Store
    let home: HomeService
    public let tables: Set<String> = ["task", "bill", "meal_plan_entry", "waste_schedule", "maintenance_plan", "calendar_event", "laundry_load", "reminder", "repair", "recipe"]

    public init(store: Store, home: HomeService) { self.store = store; self.home = home }

    public func agenda(_ from: LocalDate, _ to: LocalDate) throws -> [AgendaItem] {
        var out: [AgendaItem] = []
        let f = from.iso, t = to.iso
        for task in try store.list(HomeTask.self, "due_on BETWEEN ? AND ? AND status IN ('TODO','IN_PROGRESS')", [f, t]) {
            if let d = LocalDate.parse(task.dueOn) { out.append(AgendaItem(date: d, kind: .TASK, title: task.title, detail: task.dueTime, refId: task.id)) }
        }
        for b in try store.list(Bill.self, "active = 1") {
            guard let first = LocalDate.parse(b.nextDueOn) else { continue }
            let dates = Recurrence.parse(b.recurrenceRule).map { $0.between(first, from, to) } ?? [first].filter { $0 >= from && $0 <= to }
            for d in dates {
                out.append(AgendaItem(date: d, kind: .BILL, title: tr("Pagar \(b.name)", "Pay \(b.name)"), detail: b.expectedAmountMinor.map { Money.format($0) }, refId: b.id))
            }
        }
        let recipes = Dictionary(try store.list(Recipe.self).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for m in try store.list(MealPlanEntry.self, "planned_on BETWEEN ? AND ?", [f, t]) {
            guard let d = LocalDate.parse(m.plannedOn) else { continue }
            let what = m.recipeId.flatMap { recipes[$0]?.name } ?? m.note ?? ""
            out.append(AgendaItem(date: d, kind: .MEAL, title: "\(m.slot.label): \(what)", detail: m.status.label, refId: m.id))
        }
        for w in try store.list(WasteSchedule.self, "active = 1") {
            guard let anchor = LocalDate.parse(w.anchorOn), let rec = Recurrence.parse(w.recurrenceRule) else { continue }
            for d in rec.between(anchor, from, to) {
                out.append(AgendaItem(date: d, kind: .WASTE, title: tr("Recolección: \(w.wasteType.label)", "Pickup: \(w.wasteType.label)"), detail: w.collectionTime, refId: w.id))
            }
        }
        for p in try store.list(MaintenancePlan.self, "active = 1") {
            guard let first = LocalDate.parse(p.nextDueOn) else { continue }
            for d in Recurrence.parse(p.recurrenceRule)?.between(first, from, to) ?? [] {
                out.append(AgendaItem(date: d, kind: .MAINTENANCE, title: p.title, detail: nil, refId: p.id))
            }
        }
        for r in try store.list(Repair.self, "status = 'SCHEDULED' AND scheduled_on BETWEEN ? AND ?", [f, t]) {
            if let d = LocalDate.parse(r.scheduledOn) { out.append(AgendaItem(date: d, kind: .REPAIR, title: r.title, detail: r.provider, refId: r.id)) }
        }
        for e in try store.list(CalendarEvent.self) {
            let start = Dates.dateOf(e.startsAt)
            let dates = Recurrence.parse(e.recurrenceRule).map { $0.between(start, from, to) } ?? [start].filter { $0 >= from && $0 <= to }
            let time = e.allDay ? tr("Todo el día", "All day") : Dates.timeOf(e.startsAt).description
            let detail = ([time] + [e.location].compactMap { $0 }).joined(separator: " · ")
            for d in dates { out.append(AgendaItem(date: d, kind: .EVENT, title: e.title, detail: detail, refId: e.id)) }
        }
        let (fromMs, toMs) = dayRangeMs(from, to)
        for l in try store.list(LaundryLoad.self, "started_at BETWEEN ? AND ?", [fromMs, toMs]) {
            out.append(AgendaItem(date: Dates.dateOf(l.startedAt), kind: .LAUNDRY, title: tr("Lavada: \(l.clothingType.label)", "Load: \(l.clothingType.label)"), detail: l.status.label, refId: l.id))
        }
        for r in try store.list(Reminder.self, "active = 1 AND source_type IS NULL AND remind_at BETWEEN ? AND ?", [fromMs, toMs]) {
            out.append(AgendaItem(date: Dates.dateOf(r.remindAt), kind: .REMINDER, title: r.title, detail: String(Dates.timeOf(r.remindAt).description.prefix(5)), refId: r.id))
        }
        // Stable sort by date, then kind.
        return out.enumerated().sorted { a, b in
            if a.element.date != b.element.date { return a.element.date < b.element.date }
            if a.element.kind != b.element.kind { return a.element.kind.rawValue < b.element.kind.rawValue }
            return a.offset < b.offset
        }.map(\.element)
    }
}

public struct DashboardAlert: Equatable, Identifiable, Sendable {
    public let title: String, detail: String, severity: Int, target: String
    public var id: String { target + "|" + title }
}

public struct DashboardData: Equatable, Sendable {
    public var month = MonthSummary()
    public var budgetUsed: Double?
    public var budgets: [BudgetUsage] = []
    public var upcoming: [AgendaItem] = []
    public var alerts: [DashboardAlert] = []
    public var openTasks = 0
    public var pendingShopping = 0
    public var balances: [AccountBalance] = []
    public init() {}
}

public final class DashboardService {
    let store: Store, finance: FinanceService, inventory: InventoryService, tasks: TaskService
    let calendar: CalendarService, maintenance: MaintenanceService, documents: DocumentService
    public let tables: Set<String>

    public init(store: Store, finance: FinanceService, inventory: InventoryService, tasks: TaskService, calendar: CalendarService,
                maintenance: MaintenanceService, documents: DocumentService) {
        self.store = store; self.finance = finance; self.inventory = inventory; self.tasks = tasks
        self.calendar = calendar; self.maintenance = maintenance; self.documents = documents
        tables = finance.tables.union(inventory.tables).union(calendar.tables).union(["shopping_item", "shopping_list", "asset", "document"])
    }

    public func load() throws -> DashboardData {
        let month = Dates.month()
        let budgets = try finance.budgetUsage(month)
        let totalLimit = budgets.reduce(Int64(0)) { $0 + $1.budget.limitMinor }
        var alerts: [DashboardAlert] = []
        for b in try finance.overdueBills() {
            alerts.append(DashboardAlert(title: tr("Factura vencida: \(b.name)", "Overdue bill: \(b.name)"),
                                         detail: tr("Venció el \(Dates.showIso(b.nextDueOn))", "Was due \(Dates.showIso(b.nextDueOn))"), severity: 3, target: "finance"))
        }
        for u in budgets where u.ratio >= 1 {
            let name = u.category?.name ?? ""
            alerts.append(DashboardAlert(title: tr("Presupuesto excedido: \(name)", "Budget exceeded: \(name)"),
                                         detail: tr("\(Money.format(u.spentMinor)) de \(Money.format(u.budget.limitMinor))", "\(Money.format(u.spentMinor)) of \(Money.format(u.budget.limitMinor))"),
                                         severity: 3, target: "finance"))
        }
        for u in budgets where u.ratio >= 0.8 && u.ratio <= 0.9999 {
            let name = u.category?.name ?? "", p = percent(u.ratio), left = Money.format(u.budget.limitMinor - u.spentMinor)
            alerts.append(DashboardAlert(title: tr("Presupuesto al \(p) %: \(name)", "Budget at \(p)%: \(name)"),
                                         detail: tr("Quedan \(left)", "\(left) left"), severity: 2, target: "finance"))
        }
        let low = try inventory.lowStock()
        if !low.isEmpty {
            alerts.append(DashboardAlert(title: tr("Bajo inventario (\(low.count))", "Low stock (\(low.count))"),
                                         detail: low.prefix(4).map { $0.product.name }.joined(separator: ", "), severity: 2, target: "inventory"))
        }
        let expiring = try inventory.expiring()
        if !expiring.isEmpty {
            alerts.append(DashboardAlert(title: tr("Por vencer (\(expiring.count))", "Expiring soon (\(expiring.count))"),
                                         detail: expiring.prefix(4).map { "\($0.product.name) (\(Dates.showIso($0.item.expiresOn)))" }.joined(separator: ", "),
                                         severity: 2, target: "inventory"))
        }
        let overdue = try tasks.overdue()
        if !overdue.isEmpty {
            alerts.append(DashboardAlert(title: tr("Tareas atrasadas (\(overdue.count))", "Overdue tasks (\(overdue.count))"),
                                         detail: overdue.prefix(3).map(\.title).joined(separator: ", "), severity: 2, target: "tasks"))
        }
        for a in try maintenance.warrantiesExpiring() {
            alerts.append(DashboardAlert(title: tr("Garantía por vencer: \(a.name)", "Warranty expiring: \(a.name)"),
                                         detail: tr("Hasta el \(Dates.showIso(a.warrantyUntil))", "Until \(Dates.showIso(a.warrantyUntil))"), severity: 1, target: "maintenance"))
        }
        for d in try documents.expiring() {
            alerts.append(DashboardAlert(title: tr("Documento por vencer: \(d.title)", "Document expiring: \(d.title)"),
                                         detail: tr("Vence el \(Dates.showIso(d.expiresOn))", "Expires \(Dates.showIso(d.expiresOn))"), severity: 1, target: "documents"))
        }
        let today = Dates.today()
        var data = DashboardData()
        data.month = try finance.monthSummary(month)
        data.budgetUsed = totalLimit > 0 ? Double(budgets.reduce(Int64(0)) { $0 + $1.spentMinor }) / Double(totalLimit) : nil
        data.budgets = Array(budgets.prefix(4))
        data.upcoming = Array(try calendar.agenda(today, today.plusDays(7)).prefix(12))
        // Stable sort, highest severity first.
        data.alerts = alerts.enumerated().sorted { $0.element.severity != $1.element.severity ? $0.element.severity > $1.element.severity : $0.offset < $1.offset }.map(\.element)
        data.openTasks = try tasks.open().count
        data.pendingShopping = Int(try store.scalar(
            "SELECT COUNT(*) FROM shopping_item i JOIN shopping_list l ON l.id = i.list_id WHERE i.household_id = ? AND i.deleted_at IS NULL AND l.deleted_at IS NULL AND l.status = 'ACTIVE' AND i.status = 'PENDING'",
            [try store.hid]))
        data.balances = try finance.balances()
        return data
    }
}

public struct MonthlyReport: Equatable, Sendable {
    public let month: YearMonth, summary: MonthSummary, previous: MonthSummary
    public let byCategory: [CategorySpend], budgets: [BudgetUsage]
    public let shoppingTrips: Int, shoppingSpentMinor: Int64, tasksCompleted: Int, repairsSpentMinor: Int64
    public let laundryLoads: Int, mealsCooked: Int
}

public final class ReportService {
    let store: Store, finance: FinanceService, tasks: TaskService

    public init(store: Store, finance: FinanceService, tasks: TaskService) { self.store = store; self.finance = finance; self.tasks = tasks }

    public func build(_ month: YearMonth) throws -> MonthlyReport {
        let m = month.description
        let (fromMs, toMs) = dayRangeMs(month.first, month.last)
        let hid = try store.hid
        return MonthlyReport(
            month: month,
            summary: try finance.monthSummary(m),
            previous: try finance.monthSummary(month.plus(-1).description),
            byCategory: try finance.spentByCategory(m),
            budgets: try finance.budgetUsage(m),
            shoppingTrips: try store.list(ShoppingList.self, "status = 'COMPLETED' AND completed_at BETWEEN ? AND ?", [fromMs, toMs]).count,
            shoppingSpentMinor: try store.scalar("SELECT SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND shopping_list_id IS NOT NULL AND substr(occurred_on,1,7) = ?", [hid, m]),
            tasksCompleted: try tasks.completedIn(m),
            repairsSpentMinor: try store.scalar("SELECT SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND source_type IN ('REPAIR','MAINTENANCE') AND substr(occurred_on,1,7) = ?", [hid, m]),
            laundryLoads: try store.list(LaundryLoad.self, "started_at BETWEEN ? AND ?", [fromMs, toMs]).count,
            mealsCooked: try store.list(MealPlanEntry.self, "status = 'COOKED' AND substr(planned_on,1,7) = ?", [m]).count)
    }

    public func toText(_ r: MonthlyReport, householdName: String) -> String {
        var s = ""
        func line(_ x: String = "") { s += x + "\n" }
        let month = Dates.showMonth(r.month)
        line(tr("Reporte mensual · \(householdName) · \(month)", "Monthly report · \(householdName) · \(month)"))
        line()
        line(tr("FINANZAS", "FINANCES"))
        line(tr("Ingresos: \(Money.format(r.summary.incomeMinor))", "Income: \(Money.format(r.summary.incomeMinor))"))
        line(tr("Gastos: \(Money.format(r.summary.expenseMinor))", "Expenses: \(Money.format(r.summary.expenseMinor))"))
        line(tr("Balance: \(Money.format(r.summary.balanceMinor))", "Balance: \(Money.format(r.summary.balanceMinor))"))
        let diff = r.summary.expenseMinor - r.previous.expenseMinor
        let diffText = (diff >= 0 ? "+" : "−") + Money.format(diff >= 0 ? diff : -diff)
        line(tr("Gastos frente al mes anterior: \(diffText)", "Expenses vs. last month: \(diffText)"))
        line()
        if !r.byCategory.isEmpty {
            line(tr("GASTOS POR CATEGORÍA", "EXPENSES BY CATEGORY"))
            for c in r.byCategory { line("• \(c.category?.name ?? tr("Sin categoría", "Uncategorized")): \(Money.format(c.spentMinor))") }
            line()
        }
        if !r.budgets.isEmpty {
            line(tr("PRESUPUESTOS", "BUDGETS"))
            for b in r.budgets {
                let name = b.category?.name ?? "", spent = Money.format(b.spentMinor), limit = Money.format(b.budget.limitMinor), p = percent(b.ratio)
                line(tr("• \(name): \(spent) de \(limit) (\(p) %)", "• \(name): \(spent) of \(limit) (\(p)%)"))
            }
            line()
        }
        line(tr("HOGAR", "HOUSEHOLD"))
        line(tr("Compras cerradas: \(r.shoppingTrips) (\(Money.format(r.shoppingSpentMinor)))", "Shopping trips: \(r.shoppingTrips) (\(Money.format(r.shoppingSpentMinor)))"))
        line(tr("Tareas completadas: \(r.tasksCompleted)", "Tasks completed: \(r.tasksCompleted)"))
        line(tr("Mantenimiento y reparaciones: \(Money.format(r.repairsSpentMinor))", "Maintenance & repairs: \(Money.format(r.repairsSpentMinor))"))
        line(tr("Lavadas: \(r.laundryLoads)", "Laundry loads: \(r.laundryLoads)"))
        line(tr("Comidas preparadas: \(r.mealsCooked)", "Meals cooked: \(r.mealsCooked)"))
        line()
        line(tr("Generado por HomeOS.", "Generated by HomeOS."))
        return s
    }
}
