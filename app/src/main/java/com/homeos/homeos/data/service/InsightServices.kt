package com.homeos.homeos.data.service

import com.homeos.homeos.core.tr
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Money
import com.homeos.homeos.core.Recurrence
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.*
import java.time.LocalDate
import java.time.YearMonth

enum class AgendaKind(private val es: String, private val en: String) {
    TASK("Tarea", "Task"), BILL("Factura", "Bill"), MEAL("Comida", "Meal"), WASTE("Residuos", "Waste"), MAINTENANCE("Mantenimiento", "Maintenance"),
    EVENT("Evento", "Event"), LAUNDRY("Lavandería", "Laundry"), REMINDER("Recordatorio", "Reminder"), REPAIR("Reparación", "Repair");
    val label: String get() = tr(es, en)
}
data class AgendaItem(val date: LocalDate, val kind: AgendaKind, val title: String, val detail: String? = null, val refId: String? = null)

/** Unified calendar built from every module (no table of its own besides manual events). */
class CalendarService(private val store: Store, private val home: HomeService) {
    val tables = arrayOf("task", "bill", "meal_plan_entry", "waste_schedule", "maintenance_plan", "calendar_event", "laundry_load", "reminder", "repair", "recipe")

    fun agenda(from: LocalDate, to: LocalDate): List<AgendaItem> {
        val out = mutableListOf<AgendaItem>()
        val f = from.toString(); val t = to.toString()
        store.list(T.task, "due_on BETWEEN ? AND ? AND status IN ('TODO','IN_PROGRESS')", listOf(f, t)).forEach {
            out += AgendaItem(LocalDate.parse(it.dueOn), AgendaKind.TASK, it.title, it.dueTime, it.id)
        }
        store.list(T.bill, "active = 1").forEach { b ->
            val first = Dates.parseIso(b.nextDueOn) ?: return@forEach
            val rec = Recurrence.parse(b.recurrenceRule)
            val dates = if (rec == null) listOf(first).filter { !it.isBefore(from) && !it.isAfter(to) } else rec.between(first, from, to)
            dates.forEach { out += AgendaItem(it, AgendaKind.BILL, tr("Pagar ${b.name}", "Pay ${b.name}"), b.expectedAmountMinor?.let(Money::format), b.id) }
        }
        val recipes = store.list(T.recipe).associateBy { it.id }
        store.list(T.meal, "planned_on BETWEEN ? AND ?", listOf(f, t)).forEach {
            out += AgendaItem(LocalDate.parse(it.plannedOn), AgendaKind.MEAL, "${it.slot.label}: ${it.recipeId?.let(recipes::get)?.name ?: it.note}", it.status.label, it.id)
        }
        store.list(T.waste, "active = 1").forEach { w ->
            val anchor = Dates.parseIso(w.anchorOn) ?: return@forEach
            Recurrence.parse(w.recurrenceRule)?.between(anchor, from, to)?.forEach {
                out += AgendaItem(it, AgendaKind.WASTE, tr("Recolección: ${w.wasteType.label}", "Pickup: ${w.wasteType.label}"), w.collectionTime, w.id)
            }
        }
        store.list(T.plan, "active = 1").forEach { p ->
            val first = Dates.parseIso(p.nextDueOn) ?: return@forEach
            (Recurrence.parse(p.recurrenceRule)?.between(first, from, to) ?: emptyList()).forEach {
                out += AgendaItem(it, AgendaKind.MAINTENANCE, p.title, null, p.id)
            }
        }
        store.list(T.repair, "status = 'SCHEDULED' AND scheduled_on BETWEEN ? AND ?", listOf(f, t)).forEach {
            out += AgendaItem(LocalDate.parse(it.scheduledOn), AgendaKind.REPAIR, it.title, it.provider, it.id)
        }
        store.list(T.event).forEach { e ->
            val start = Dates.dateOf(e.startsAt)
            val rec = Recurrence.parse(e.recurrenceRule)
            val dates = if (rec == null) listOf(start).filter { !it.isBefore(from) && !it.isAfter(to) } else rec.between(start, from, to)
            val time = if (e.allDay) tr("Todo el día", "All day") else Dates.timeOf(e.startsAt).toString()
            dates.forEach { out += AgendaItem(it, AgendaKind.EVENT, e.title, listOfNotNull(time, e.location).joinToString(" · "), e.id) }
        }
        val fromMs = Dates.toMs(from, java.time.LocalTime.MIN); val toMs = Dates.toMs(to, java.time.LocalTime.MAX)
        store.list(T.laundry, "started_at BETWEEN ? AND ?", listOf(fromMs, toMs)).forEach {
            out += AgendaItem(Dates.dateOf(it.startedAt), AgendaKind.LAUNDRY, tr("Lavada: ${it.clothingType.label}", "Load: ${it.clothingType.label}"), it.status.label, it.id)
        }
        store.list(T.reminder, "active = 1 AND source_type IS NULL AND remind_at BETWEEN ? AND ?", listOf(fromMs, toMs)).forEach {
            out += AgendaItem(Dates.dateOf(it.remindAt), AgendaKind.REMINDER, it.title, Dates.timeOf(it.remindAt).toString().take(5), it.id)
        }
        return out.sortedWith(compareBy({ it.date }, { it.kind.ordinal }))
    }
}

data class Alert(val title: String, val detail: String, val severity: Int, val target: String)
data class DashboardData(
    val month: MonthSummary = MonthSummary(),
    val budgetUsed: Float? = null,
    val budgets: List<BudgetUsage> = emptyList(),
    val upcoming: List<AgendaItem> = emptyList(),
    val alerts: List<Alert> = emptyList(),
    val openTasks: Int = 0,
    val pendingShopping: Int = 0,
    val balances: List<AccountBalance> = emptyList(),
)

class DashboardService(
    private val store: Store, private val finance: FinanceService, private val inventory: InventoryService,
    private val tasks: TaskService, private val calendar: CalendarService, private val maintenance: MaintenanceService,
    private val documents: DocumentService,
) {
    val tables = (finance.tables + inventory.tables + calendar.tables + arrayOf("shopping_item", "asset", "document")).distinct().toTypedArray()

    fun load(): DashboardData {
        val month = Dates.month()
        val budgets = finance.budgetUsage(month)
        val totalLimit = budgets.sumOf { it.budget.limitMinor }
        val alerts = mutableListOf<Alert>()
        finance.overdueBills().forEach { alerts += Alert(tr("Factura vencida: ${it.name}", "Overdue bill: ${it.name}"), tr("Venció el ${Dates.showIso(it.nextDueOn)}", "Was due ${Dates.showIso(it.nextDueOn)}"), 3, "finance") }
        budgets.filter { it.ratio >= 1f }.forEach { alerts += Alert(tr("Presupuesto excedido: ${it.category?.name}", "Budget exceeded: ${it.category?.name}"), tr("${Money.format(it.spentMinor)} de ${Money.format(it.budget.limitMinor)}", "${Money.format(it.spentMinor)} of ${Money.format(it.budget.limitMinor)}"), 3, "finance") }
        budgets.filter { it.ratio in 0.8f..0.9999f }.forEach { alerts += Alert(tr("Presupuesto al ${(it.ratio * 100).toInt()} %: ${it.category?.name}", "Budget at ${(it.ratio * 100).toInt()}%: ${it.category?.name}"), tr("Quedan ${Money.format(it.budget.limitMinor - it.spentMinor)}", "${Money.format(it.budget.limitMinor - it.spentMinor)} left"), 2, "finance") }
        inventory.lowStock().let { if (it.isNotEmpty()) alerts += Alert(tr("Bajo inventario (${it.size})", "Low stock (${it.size})"), it.take(4).joinToString(", ") { r -> r.product.name }, 2, "inventory") }
        inventory.expiring().let { if (it.isNotEmpty()) alerts += Alert(tr("Por vencer (${it.size})", "Expiring soon (${it.size})"), it.take(4).joinToString(", ") { r -> "${r.product.name} (${Dates.showIso(r.item.expiresOn)})" }, 2, "inventory") }
        tasks.overdue().let { if (it.isNotEmpty()) alerts += Alert(tr("Tareas atrasadas (${it.size})", "Overdue tasks (${it.size})"), it.take(3).joinToString(", ") { t -> t.title }, 2, "tasks") }
        maintenance.warrantiesExpiring().forEach { alerts += Alert(tr("Garantía por vencer: ${it.name}", "Warranty expiring: ${it.name}"), tr("Hasta el ${Dates.showIso(it.warrantyUntil)}", "Until ${Dates.showIso(it.warrantyUntil)}"), 1, "maintenance") }
        documents.expiring().forEach { alerts += Alert(tr("Documento por vencer: ${it.title}", "Document expiring: ${it.title}"), tr("Vence el ${Dates.showIso(it.expiresOn)}", "Expires ${Dates.showIso(it.expiresOn)}"), 1, "documents") }
        val today = Dates.today()
        return DashboardData(
            month = finance.monthSummary(month),
            budgetUsed = if (totalLimit > 0) budgets.sumOf { it.spentMinor }.toFloat() / totalLimit else null,
            budgets = budgets.take(4),
            upcoming = calendar.agenda(today, today.plusDays(7)).take(12),
            alerts = alerts.sortedByDescending { it.severity },
            openTasks = tasks.open().size,
            pendingShopping = store.longQuery("SELECT COUNT(*) FROM shopping_item i JOIN shopping_list l ON l.id = i.list_id WHERE i.household_id = ? AND i.deleted_at IS NULL AND l.deleted_at IS NULL AND l.status = 'ACTIVE' AND i.status = 'PENDING'", store.hid).toInt(),
            balances = finance.balances(),
        )
    }
}

data class MonthlyReport(
    val month: YearMonth, val summary: MonthSummary, val previous: MonthSummary,
    val byCategory: List<CategorySpend>, val budgets: List<BudgetUsage>,
    val shoppingTrips: Int, val shoppingSpentMinor: Long, val tasksCompleted: Int, val repairsSpentMinor: Long,
    val laundryLoads: Int, val mealsCooked: Int,
)

class ReportService(private val store: Store, private val finance: FinanceService, private val tasks: TaskService) {
    fun build(month: YearMonth): MonthlyReport {
        val m = month.toString()
        val fromMs = Dates.toMs(month.atDay(1), java.time.LocalTime.MIN); val toMs = Dates.toMs(month.atEndOfMonth(), java.time.LocalTime.MAX)
        return MonthlyReport(
            month = month,
            summary = finance.monthSummary(m),
            previous = finance.monthSummary(month.minusMonths(1).toString()),
            byCategory = finance.spentByCategory(m),
            budgets = finance.budgetUsage(m),
            shoppingTrips = store.list(T.list, "status = 'COMPLETED' AND completed_at BETWEEN ? AND ?", listOf(fromMs, toMs)).size,
            shoppingSpentMinor = store.longQuery("SELECT SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND shopping_list_id IS NOT NULL AND substr(occurred_on,1,7) = ?", store.hid, m),
            tasksCompleted = tasks.completedIn(m),
            repairsSpentMinor = store.longQuery("SELECT SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND source_type IN ('REPAIR','MAINTENANCE') AND substr(occurred_on,1,7) = ?", store.hid, m),
            laundryLoads = store.list(T.laundry, "started_at BETWEEN ? AND ?", listOf(fromMs, toMs)).size,
            mealsCooked = store.list(T.meal, "status = 'COOKED' AND substr(planned_on,1,7) = ?", listOf(m)).size,
        )
    }

    fun toText(r: MonthlyReport, householdName: String): String = buildString {
        appendLine(tr("Reporte mensual · $householdName · ${Dates.showMonth(r.month)}", "Monthly report · $householdName · ${Dates.showMonth(r.month)}"))
        appendLine()
        appendLine(tr("FINANZAS", "FINANCES"))
        appendLine(tr("Ingresos: ${Money.format(r.summary.incomeMinor)}", "Income: ${Money.format(r.summary.incomeMinor)}"))
        appendLine(tr("Gastos: ${Money.format(r.summary.expenseMinor)}", "Expenses: ${Money.format(r.summary.expenseMinor)}"))
        appendLine(tr("Balance: ${Money.format(r.summary.balanceMinor)}", "Balance: ${Money.format(r.summary.balanceMinor)}"))
        val diff = r.summary.expenseMinor - r.previous.expenseMinor
        val diffText = "${if (diff >= 0) "+" else "−"}${Money.format(kotlin.math.abs(diff))}"
        appendLine(tr("Gastos frente al mes anterior: $diffText", "Expenses vs. last month: $diffText"))
        appendLine()
        if (r.byCategory.isNotEmpty()) {
            appendLine(tr("GASTOS POR CATEGORÍA", "EXPENSES BY CATEGORY"))
            r.byCategory.forEach { appendLine("• ${it.category?.name ?: tr("Sin categoría", "Uncategorized")}: ${Money.format(it.spentMinor)}") }
            appendLine()
        }
        if (r.budgets.isNotEmpty()) {
            appendLine(tr("PRESUPUESTOS", "BUDGETS"))
            r.budgets.forEach { appendLine(tr("• ${it.category?.name}: ${Money.format(it.spentMinor)} de ${Money.format(it.budget.limitMinor)} (${(it.ratio * 100).toInt()} %)", "• ${it.category?.name}: ${Money.format(it.spentMinor)} of ${Money.format(it.budget.limitMinor)} (${(it.ratio * 100).toInt()}%)")) }
            appendLine()
        }
        appendLine(tr("HOGAR", "HOUSEHOLD"))
        appendLine(tr("Compras cerradas: ${r.shoppingTrips} (${Money.format(r.shoppingSpentMinor)})", "Shopping trips: ${r.shoppingTrips} (${Money.format(r.shoppingSpentMinor)})"))
        appendLine(tr("Tareas completadas: ${r.tasksCompleted}", "Tasks completed: ${r.tasksCompleted}"))
        appendLine(tr("Mantenimiento y reparaciones: ${Money.format(r.repairsSpentMinor)}", "Maintenance & repairs: ${Money.format(r.repairsSpentMinor)}"))
        appendLine(tr("Lavadas: ${r.laundryLoads}", "Laundry loads: ${r.laundryLoads}"))
        appendLine(tr("Comidas preparadas: ${r.mealsCooked}", "Meals cooked: ${r.mealsCooked}"))
        appendLine()
        appendLine(tr("Generado por HomeOS.", "Generated by HomeOS."))
    }
}
