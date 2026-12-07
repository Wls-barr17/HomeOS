package com.homeos.homeos.data.service

import com.homeos.homeos.core.tr
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Recurrence
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.*
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth

data class MonthSummary(val incomeMinor: Long = 0, val expenseMinor: Long = 0) { val balanceMinor get() = incomeMinor - expenseMinor }
data class BudgetUsage(val budget: Budget, val category: Category?, val spentMinor: Long) {
    val ratio: Float get() = if (budget.limitMinor == 0L) 0f else spentMinor.toFloat() / budget.limitMinor
}
data class AccountBalance(val account: Account, val balanceMinor: Long)
data class GoalProgress(val goal: SavingsGoal, val savedMinor: Long) {
    val ratio: Float get() = (savedMinor.toFloat() / goal.targetMinor).coerceIn(0f, 1f)
}
data class CategorySpend(val category: Category?, val spentMinor: Long)

class FinanceService(private val store: Store, private val reminders: ReminderService, private val alerts: (String, String) -> Unit = { _, _ -> }) {
    val tables = arrayOf("fin_transaction", "account", "category", "budget", "bill", "savings_goal")

    fun accounts(includeArchived: Boolean = false) = store.list(T.account, if (includeArchived) null else "archived = 0", order = "name")
    fun categories(kind: CategoryKind? = null) = store.list(T.category, if (kind == null) "archived = 0" else "archived = 0 AND kind = '${kind.name}'", order = "name")
    /** Including archived ones, so old movements keep their label. */
    fun allCategories() = store.list(T.category, order = "name")
    fun transactions(month: String) = store.list(T.txn, "substr(occurred_on, 1, 7) = ?", listOf(month), "occurred_on DESC, created_at DESC")
    fun bills(activeOnly: Boolean = true) = store.list(T.bill, if (activeOnly) "active = 1" else null, order = "next_due_on")
    fun goals() = store.list(T.goal, order = "name")

    fun monthSummary(month: String): MonthSummary {
        var income = 0L; var expense = 0L
        store.query(
            "SELECT type, SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND substr(occurred_on,1,7) = ? GROUP BY type",
            listOf(store.hid, month),
        ) { it.getString(0) to it.getLong(1) }.forEach { (t, v) -> if (t == "INCOME") income = v else if (t == "EXPENSE") expense = v }
        return MonthSummary(income, expense)
    }

    fun spentByCategory(month: String): List<CategorySpend> {
        val cats = categories().associateBy { it.id }
        return store.query(
            """SELECT category_id, SUM(amount_minor) s FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL
               AND type = 'EXPENSE' AND substr(occurred_on,1,7) = ? GROUP BY category_id ORDER BY s DESC""",
            listOf(store.hid, month),
        ) { CategorySpend(it.getString(0)?.let(cats::get), it.getLong(1)) }
    }

    fun budgetUsage(month: String): List<BudgetUsage> {
        val cats = categories().associateBy { it.id }
        val spent = spentByCategory(month).associate { it.category?.id to it.spentMinor }
        return store.list(T.budget, "month = ?", listOf(month)).map { BudgetUsage(it, cats[it.categoryId], spent[it.categoryId] ?: 0L) }
            .sortedByDescending { it.ratio }
    }

    fun balances(): List<AccountBalance> = accounts().map { a ->
        val inflow = store.longQuery(
            "SELECT SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND ((type = 'INCOME' AND account_id = ?) OR (type = 'TRANSFER' AND to_account_id = ?))",
            store.hid, a.id, a.id,
        )
        val outflow = store.longQuery(
            "SELECT SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND type IN ('EXPENSE','TRANSFER') AND account_id = ?",
            store.hid, a.id,
        )
        AccountBalance(a, a.openingBalanceMinor + inflow - outflow)
    }

    fun goalProgress(): List<GoalProgress> {
        val bal = balances().associate { it.account.id to it.balanceMinor }
        return goals().map { g -> GoalProgress(g, g.accountId?.let { bal[it] } ?: 0L) }
    }

    // ───── Writes ─────
    fun saveAccount(a: Account) = store.save(T.account, a)
    fun saveCategory(c: Category) = store.save(T.category, c)
    fun saveGoal(g: SavingsGoal) = store.save(T.goal, g)
    fun deleteGoal(id: String) = store.softDelete("savings_goal", id)

    fun deleteCategory(id: String) = store.tx {
        // Categories stay referenced by history: archive instead of deleting when used.
        val used = store.longQuery("SELECT COUNT(*) FROM fin_transaction WHERE category_id = ? AND deleted_at IS NULL", id) > 0
        val c = store.get(T.category, id) ?: return@tx
        if (used) store.save(T.category, c.copy(archived = true), tr("Categoría archivada: ${c.name}", "Category archived: ${c.name}")) else store.softDelete("category", id)
    }

    fun archiveAccount(id: String) = store.tx { store.get(T.account, id)?.let { store.save(T.account, it.copy(archived = true), tr("Cuenta archivada: ${it.name}", "Account archived: ${it.name}")) } }

    /** Saves a movement and checks the category budget (A5). */
    fun saveTransaction(t: Txn): Txn = store.tx {
        require(t.amountMinor > 0) { tr("El valor debe ser mayor que cero.", "The amount must be greater than zero.") }
        if (t.type == TxnType.TRANSFER) require(t.toAccountId != null && t.toAccountId != t.accountId) { tr("Elige una cuenta de destino diferente.", "Choose a different destination account.") }
        else require(t.categoryId != null) { tr("Elige una categoría.", "Choose a category.") }
        val saved = store.save(T.txn, if (t.type == TxnType.TRANSFER) t.copy(categoryId = null) else t.copy(toAccountId = null))
        if (t.type == TxnType.EXPENSE) checkBudget(t.categoryId!!, t.occurredOn.take(7))
        saved
    }

    fun deleteTransaction(id: String) = store.softDelete("fin_transaction", id)

    private fun checkBudget(categoryId: String, month: String) {
        val usage = budgetUsage(month).firstOrNull { it.budget.categoryId == categoryId } ?: return
        val name = usage.category?.name ?: tr("la categoría", "this category")
        when {
            usage.ratio >= 1f -> alerts(tr("Presupuesto excedido", "Budget exceeded"), tr("Superaste el presupuesto de $name (${(usage.ratio * 100).toInt()} %).", "You went over the $name budget (${(usage.ratio * 100).toInt()}%)."))
            usage.ratio >= 0.8f -> alerts(tr("Presupuesto al ${(usage.ratio * 100).toInt()} %", "Budget at ${(usage.ratio * 100).toInt()}%"), tr("Vas en el ${(usage.ratio * 100).toInt()} % del presupuesto de $name.", "You've used ${(usage.ratio * 100).toInt()}% of the $name budget."))
        }
    }

    fun saveBudget(categoryId: String, month: String, limitMinor: Long) = store.tx {
        val existing = store.list(T.budget, "month = ? AND category_id = ?", listOf(month, categoryId)).firstOrNull()
        store.save(T.budget, existing?.copy(limitMinor = limitMinor) ?: Budget(householdId = store.hid, month = month, categoryId = categoryId, limitMinor = limitMinor))
    }

    fun deleteBudget(id: String) = store.softDelete("budget", id)

    /** Copies last month's budgets into [month] when it has none. */
    fun copyBudgetsFromPrevious(month: String): Int = store.tx {
        if (store.list(T.budget, "month = ?", listOf(month)).isNotEmpty()) return@tx 0
        val prev = YearMonth.parse(month).minusMonths(1).toString()
        val list = store.list(T.budget, "month = ?", listOf(prev))
        list.forEach { store.save(T.budget, Budget(householdId = store.hid, month = month, categoryId = it.categoryId, limitMinor = it.limitMinor)) }
        list.size
    }

    // ───── Bills (A3) ─────
    fun saveBill(b: Bill): Bill = store.tx {
        val saved = store.save(T.bill, b)
        syncBillReminder(saved)
        saved
    }

    fun deleteBill(id: String) = store.tx {
        store.softDelete("bill", id)
        reminders.removeFor(SourceType.BILL, id)
    }

    private fun syncBillReminder(b: Bill) {
        val due = Dates.parseIso(b.nextDueOn) ?: return
        if (!b.active) { reminders.removeFor(SourceType.BILL, b.id); return }
        val at = Dates.toMs(due.minusDays(b.remindDaysBefore.toLong()), LocalTime.of(9, 0))
        val amount = b.expectedAmountMinor?.let { tr(" por ", " for ") + com.homeos.homeos.core.Money.format(it) } ?: ""
        reminders.upsertFor(SourceType.BILL, b.id, tr("Pagar ${b.name}", "Pay ${b.name}"), tr("Vence el ${Dates.show(due)}$amount.", "Due ${Dates.show(due)}$amount."), at)
    }

    /** Registers the payment of the current occurrence and advances the bill. */
    fun payBill(billId: String, amountMinor: Long, paidOn: LocalDate, accountId: String): Txn = store.tx {
        val bill = store.get(T.bill, billId) ?: error(tr("La factura no existe.", "This bill no longer exists."))
        val already = store.list(T.txn, "bill_id = ? AND bill_due_on = ?", listOf(bill.id, bill.nextDueOn)).isNotEmpty()
        require(!already) { tr("Esta ocurrencia de la factura ya fue pagada.", "This bill has already been paid for this period.") }
        val categoryId = bill.categoryId ?: Defaults.UTILITIES.firstIn(categories(CategoryKind.EXPENSE)) { it.name }?.id
            ?: categories(CategoryKind.EXPENSE).first().id
        val txn = saveTransaction(
            Txn(householdId = store.hid, type = TxnType.EXPENSE, amountMinor = amountMinor, accountId = accountId, categoryId = categoryId,
                occurredOn = paidOn.toString(), description = tr("Pago ${bill.name}", "${bill.name} payment"), merchant = bill.payee, billId = bill.id, billDueOn = bill.nextDueOn),
        )
        val rec = Recurrence.parse(bill.recurrenceRule)
        val due = Dates.parseIso(bill.nextDueOn)!!
        val next = if (rec == null) bill.copy(active = false) else bill.copy(nextDueOn = rec.nextAfter(due, due).toString())
        store.save(T.bill, next, tr("Factura pagada: ${bill.name}", "Bill paid: ${bill.name}"))
        syncBillReminder(next)
        store.logAutomation("bill", bill.id, tr("Pago de ${bill.name} registrado como gasto", "${bill.name} payment recorded as an expense") + if (rec != null) tr("; próximo vencimiento ${next.nextDueOn}", "; next due ${next.nextDueOn}") else "")
        txn
    }

    fun overdueBills(): List<Bill> = store.list(T.bill, "active = 1 AND next_due_on < ?", listOf(Dates.today().toString()), "next_due_on")
}
