package com.homeos.homeos.domain

/** Ecosystems and editable sections available from the HOMEOS dashboard. */
enum class HomeModule(
    val key: String,
    val title: String,
    val description: String,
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
}

/** A local HOMEOS profile. Password material is never included in this model. */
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

/** Ledger totals use integer cents; the UI formats them as COP. */
data class FinanceSummary(
    val incomeMinor: Long = 0,
    val expensesMinor: Long = 0,
    val savingsMinor: Long = 0,
    val avoidedMinor: Long = 0,
) {
    val balanceMinor: Long get() = incomeMinor - expensesMinor - savingsMinor
}
