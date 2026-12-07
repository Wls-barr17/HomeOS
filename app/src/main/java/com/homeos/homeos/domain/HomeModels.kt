package com.homeos.homeos.domain

import com.homeos.homeos.core.tr

/** v1 modules; those without a dedicated screen keep the generic record form. */
enum class HomeModule(
    val key: String,
    private val titleEs: String,
    private val descriptionEs: String,
    val acceptsAmount: Boolean = false,
) {
    FINANCE("finance", "Finanzas", "Movimientos, ingresos y gastos", true),
    BUDGETS("budgets", "Presupuestos", "Límites y planificación", true),
    SAVINGS("savings", "Ahorros", "Ahorro y metas financieras", true),
    AVOIDED("avoided", "Gastos evitados", "Ahorros por decisiones del hogar", true),
    CATEGORIES("categories", "Categorías", "Organiza tu información"),
    REPORTS("reports", "Informes", "Resumen de tu actividad"),
    LAUNDRY("laundry", "Lavandería", "Servicios y gastos de lavado", true),
    GROCERIES("groceries", "Supermercado", "Productos y listas del mercado", true),
    HOME_SHOPPING("home_shopping", "Compras del hogar", "Ideas y compras por ambiente", true),
    INVENTORY("inventory", "Inventario", "Objetos y existencias del hogar"),
    PANTRY("pantry", "Despensa", "Productos y fechas de vencimiento"),
    MAINTENANCE("maintenance", "Mantenimiento", "Reparaciones y cuidados"),
    TASKS("tasks", "Tareas", "Pendientes del hogar y personales"),
    HABITS("habits", "Hábitos", "Rutinas y seguimiento"),
    SUBSCRIPTIONS("subscriptions", "Suscripciones", "Servicios y pagos recurrentes", true),
    PAYMENTS("payments", "Pagos", "Historial de pagos", true),
    CALENDAR("calendar", "Calendario", "Eventos y fechas importantes"),
    REMINDERS("reminders", "Recordatorios", "Fechas que quieres recordar"),
    GOALS("goals", "Objetivos", "Metas personales y del hogar"),
    ;

    val title: String get() = tr(titleEs, ENGLISH.getValue(key).first)
    val description: String get() = tr(descriptionEs, ENGLISH.getValue(key).second)

    private companion object {
        val ENGLISH = mapOf(
        "finance" to ("Finance" to "Transactions, income and expenses"),
        "budgets" to ("Budgets" to "Limits and planning"),
        "savings" to ("Savings" to "Savings and financial goals"),
        "avoided" to ("Avoided expenses" to "Money saved by household decisions"),
        "categories" to ("Categories" to "Organize your information"),
        "reports" to ("Reports" to "Summary of your activity"),
        "laundry" to ("Laundry" to "Laundry services and costs"),
        "groceries" to ("Groceries" to "Grocery products and lists"),
        "home_shopping" to ("Home shopping" to "Ideas and purchases by room"),
        "inventory" to ("Inventory" to "Household items and stock"),
        "pantry" to ("Pantry" to "Products and expiry dates"),
        "maintenance" to ("Maintenance" to "Repairs and upkeep"),
        "tasks" to ("Tasks" to "Household and personal to-dos"),
        "habits" to ("Habits" to "Routines and tracking"),
        "subscriptions" to ("Subscriptions" to "Recurring services and payments"),
        "payments" to ("Payments" to "Payment history"),
        "calendar" to ("Calendar" to "Events and important dates"),
        "reminders" to ("Reminders" to "Dates you want to remember"),
        "goals" to ("Goals" to "Personal and household goals"),
        )
    }
}

/** A local HomeOS profile. Password material is never included in this model. */
data class HomeUser(val id: Long, val name: String, val email: String, val firebaseUid: String? = null)

/** A generic but typed-by-module item stored in the local database. */
data class HomeRecord(
    val id: Long = 0,
    val module: HomeModule,
    val title: String,
    val details: String,
    val amountMinor: Long = 0,
    val kind: String = "expense",
    val status: String = "Pendiente",
    val dueDate: String = "",
)

/** Ledger totals use integer cents; the UI formats them in the household currency. */
data class FinanceSummary(
    val incomeMinor: Long = 0,
    val expensesMinor: Long = 0,
    val savingsMinor: Long = 0,
    val avoidedMinor: Long = 0,
) {
    val balanceMinor: Long get() = incomeMinor - expensesMinor - savingsMinor
}
