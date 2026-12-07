package com.homeos.homeos.presentation.screens

import com.homeos.homeos.core.tr
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import com.homeos.homeos.presentation.components.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Money
import com.homeos.homeos.core.Recurrence
import com.homeos.homeos.data.service.*
import com.homeos.homeos.domain.*
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.query
import java.time.YearMonth

@Composable
fun MonthSelector(month: YearMonth, onChange: (YearMonth) -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = { onChange(month.minusMonths(1)) }) { Icon(Icons.Filled.ChevronLeft, tr("Mes anterior", "Previous month")) }
        Text(Dates.showMonth(month), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        IconButton(onClick = { onChange(month.plusMonths(1)) }) { Icon(Icons.Filled.ChevronRight, tr("Mes siguiente", "Next month")) }
    }
}

@Composable
fun FinanceScreen(vm: HomeViewModel) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var month by remember { mutableStateOf(YearMonth.now(Dates.zone)) }
    var dialog by remember { mutableStateOf<Any?>(null) }   // "txn:EXPENSE" / Txn / "budget" / Budget / "bill" / Bill / …
    val f = vm.c.finance
    val tabs = listOf(tr("Movimientos", "Transactions"), tr("Presupuestos", "Budgets"), tr("Facturas", "Bills"), tr("Cuentas", "Accounts"), tr("Metas", "Goals"), tr("Categorías", "Categories"))

    ScreenScaffold(tr("Finanzas", "Finance"), onBack = vm.backAction, fab = {
        when (tab) {
            0 -> AddFab(tr("Movimiento", "Transaction")) { dialog = "txn" }
            1 -> AddFab(tr("Presupuesto", "Budget")) { dialog = "budget" }
            2 -> AddFab(tr("Factura", "Bill")) { dialog = "bill" }
            3 -> AddFab(tr("Cuenta", "Account")) { dialog = "account" }
            4 -> AddFab(tr("Meta", "Goal")) { dialog = "goal" }
            5 -> AddFab(tr("Categoría", "Category")) { dialog = "category" }
        }
    }) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            com.homeos.homeos.presentation.components.Tabs(tabs, tab) { tab = it }
            if (tab <= 1) MonthSelector(month) { month = it }
            when (tab) {
                0 -> TransactionsTab(vm, month) { dialog = it }
                1 -> BudgetsTab(vm, month) { dialog = it }
                2 -> BillsTab(vm) { dialog = it }
                3 -> AccountsTab(vm) { dialog = it }
                4 -> GoalsTab(vm) { dialog = it }
                5 -> CategoriesTab(vm) { dialog = it }
            }
        }
    }

    val close = { dialog = null }
    when (val d = dialog) {
        "txn" -> TxnDialog(vm, null, TxnType.EXPENSE, close)
        is Txn -> TxnDialog(vm, d, d.type, close)
        "budget" -> BudgetDialog(vm, month.toString(), null, close)
        is BudgetUsage -> BudgetDialog(vm, month.toString(), d, close)
        "bill" -> BillDialog(vm, null, close)
        is Bill -> BillDialog(vm, d, close)
        is PayBill -> PayBillDialog(vm, d.bill, close)
        "account" -> AccountDialog(vm, null, close)
        is Account -> AccountDialog(vm, d, close)
        "goal" -> GoalDialog(vm, null, close)
        is SavingsGoal -> GoalDialog(vm, d, close)
        "category" -> CategoryDialog(vm, null, close)
        is Category -> CategoryDialog(vm, d, close)
    }
}

private data class PayBill(val bill: Bill)

@Composable
private fun TransactionsTab(vm: HomeViewModel, month: YearMonth, open: (Any) -> Unit) {
    val f = vm.c.finance
    val txns by vm.query(*f.tables, keys = arrayOf(month), initial = emptyList<Txn>()) { f.transactions(month.toString()) }
    val summary by vm.query(*f.tables, keys = arrayOf(month), initial = MonthSummary()) { f.monthSummary(month.toString()) }
    val cats by vm.query("category", initial = emptyMap<String, Category>()) { f.allCategories().associateBy { it.id } }
    val accounts by vm.query("account", initial = emptyMap<String, Account>()) { f.accounts(true).associateBy { it.id } }
    LazyColumn(contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item {
            HomeCard {
                Row {
                    StatValue(tr("Ingresos", "Income"), money(summary.incomeMinor), StatusColors.success, Modifier.weight(1f))
                    StatValue(tr("Gastos", "Expenses"), money(summary.expenseMinor), StatusColors.danger, Modifier.weight(1f))
                    StatValue("Balance", money(summary.balanceMinor), modifier = Modifier.weight(1f))
                }
            }
        }
        if (txns.isEmpty()) item { EmptyState(Icons.Filled.ReceiptLong, tr("Sin movimientos este mes", "No transactions this month"), tr("Registra gastos e ingresos con el botón “Movimiento”.", "Log expenses and income with the “Transaction” button.")) }
        items(txns, key = { it.id }) { t ->
            val cat = t.categoryId?.let(cats::get)
            val subtitle = listOfNotNull(Dates.showIso(t.occurredOn),
                if (t.type == TxnType.TRANSFER) "${accounts[t.accountId]?.name} → ${t.toAccountId?.let(accounts::get)?.name}" else cat?.name,
                accounts[t.accountId]?.name.takeIf { t.type != TxnType.TRANSFER },
                t.billId?.let { tr("Factura", "Bill") }, t.shoppingListId?.let { tr("Compra", "Purchase") }, t.sourceType?.let { tr("Automático", "Automatic") }).joinToString(" · ")
            ListRow(
                t.description ?: cat?.name ?: t.type.label, subtitle,
                trailing = (if (t.type == TxnType.EXPENSE) "−" else if (t.type == TxnType.INCOME) "+" else "") + money(t.amountMinor),
                trailingColor = when (t.type) { TxnType.EXPENSE -> StatusColors.danger; TxnType.INCOME -> StatusColors.success; else -> null },
                dot = StatusColors.of(cat?.color), onClick = { open(t) },
            )
        }
    }
}


@Composable
private fun BudgetsTab(vm: HomeViewModel, month: YearMonth, open: (Any) -> Unit) {
    val f = vm.c.finance
    val usage by vm.query(*f.tables, keys = arrayOf(month), initial = emptyList<BudgetUsage>()) { f.budgetUsage(month.toString()) }
    val spend by vm.query(*f.tables, keys = arrayOf(month), initial = emptyList<CategorySpend>()) { f.spentByCategory(month.toString()) }
    LazyColumn(contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (usage.isEmpty()) item {
            EmptyState(Icons.Filled.Savings, tr("Sin presupuestos para este mes", "No budgets for this month"), tr("Define un límite por categoría. Te avisaremos al llegar al 80 % y al 100 %.", "Set a limit per category. We'll let you know at 80% and 100%."))
            TextButton(onClick = { vm.run(tr("Presupuestos copiados del mes anterior.", "Budgets copied from last month.")) { if (f.copyBudgetsFromPrevious(month.toString()) == 0) error(tr("El mes anterior no tiene presupuestos.", "Last month has no budgets.")) } }) {
                Text(tr("Copiar presupuestos del mes anterior", "Copy budgets from last month"))
            }
        } else {
            val limit = usage.sumOf { it.budget.limitMinor }; val spent = usage.sumOf { it.spentMinor }
            item {
                HomeCard(highlight = true) {
                    Text(tr("Total presupuestado", "Total budgeted"), style = MaterialTheme.typography.labelLarge)
                    Text(tr("${money(spent)} de ${money(limit)}", "${money(spent)} of ${money(limit)}"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.height(6.dp)); RatioBar(if (limit == 0L) 0f else spent.toFloat() / limit)
                }
            }
        }
        items(usage, key = { it.budget.id }) { u ->
            HomeCard(onClick = { open(u) }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(u.category?.name ?: tr("Categoría", "Category"), Modifier.weight(1f), fontWeight = FontWeight.SemiBold)
                    Pill("${(u.ratio * 100).toInt()} %", StatusColors.ratio(u.ratio))
                }
                Text(tr("${money(u.spentMinor)} de ${money(u.budget.limitMinor)} · quedan ${money((u.budget.limitMinor - u.spentMinor).coerceAtLeast(0))}", "${money(u.spentMinor)} of ${money(u.budget.limitMinor)} · ${money((u.budget.limitMinor - u.spentMinor).coerceAtLeast(0))} left"),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(6.dp)); RatioBar(u.ratio)
            }
        }
        val unbudgeted = spend.filter { s -> usage.none { it.budget.categoryId == s.category?.id } }
        if (unbudgeted.isNotEmpty()) {
            item { SectionTitle(tr("Gastos sin presupuesto", "Unbudgeted expenses")) }
            items(unbudgeted) { s -> ListRow(s.category?.name ?: tr("Sin categoría", "Uncategorized"), null, money(s.spentMinor), dot = StatusColors.of(s.category?.color)) }
        }
    }
}

@Composable
private fun BillsTab(vm: HomeViewModel, open: (Any) -> Unit) {
    val f = vm.c.finance
    val bills by vm.query(*f.tables, initial = emptyList<Bill>()) { f.bills(activeOnly = false) }
    val today = Dates.today()
    LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (bills.isEmpty()) item { EmptyState(Icons.Filled.Receipt, tr("Sin facturas", "No bills yet"), tr("Agrega servicios, arriendo o suscripciones. Recibirás un recordatorio antes del vencimiento.", "Add utilities, rent or subscriptions. You'll get a reminder before each due date.")) }
        items(bills, key = { it.id }) { b ->
            val due = Dates.parseIso(b.nextDueOn)
            val overdue = b.active && due != null && due.isBefore(today)
            ListRow(
                b.name,
                listOfNotNull(if (b.active) tr("Vence ${Dates.show(due)}", "Due ${Dates.show(due)}") else tr("Inactiva", "Inactive"), Recurrence.describe(b.recurrenceRule).takeIf { b.recurrenceRule != null }, b.payee).joinToString(" · "),
                trailing = b.expectedAmountMinor?.let(::money), muted = !b.active,
                dot = when { !b.active -> StatusColors.muted; overdue -> StatusColors.danger; due != null && !due.isAfter(today.plusDays(5)) -> StatusColors.warning; else -> StatusColors.success },
                onClick = { open(b) },
                actions = { if (b.active) TextButton(onClick = { open(PayBill(b)) }) { Text(tr("Pagar", "Pay")) } },
            )
        }
    }
}

@Composable
private fun AccountsTab(vm: HomeViewModel, open: (Any) -> Unit) {
    val f = vm.c.finance
    val balances by vm.query(*f.tables, initial = emptyList<AccountBalance>()) { f.balances() }
    LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item {
            HomeCard(highlight = true) {
                Text(tr("Saldo total", "Total balance"), style = MaterialTheme.typography.labelLarge)
                Text(money(balances.sumOf { it.balanceMinor }), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
            }
        }
        items(balances, key = { it.account.id }) { b ->
            ListRow(b.account.name, b.account.type.label, money(b.balanceMinor), if (b.balanceMinor < 0) StatusColors.danger else null, onClick = { open(b.account) })
        }
    }
}

@Composable
private fun GoalsTab(vm: HomeViewModel, open: (Any) -> Unit) {
    val f = vm.c.finance
    val goals by vm.query(*f.tables, initial = emptyList<GoalProgress>()) { f.goalProgress() }
    LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (goals.isEmpty()) item { EmptyState(Icons.Filled.Flag, tr("Sin metas de ahorro", "No savings goals yet"), tr("Crea una meta y vincúlala a una cuenta de ahorro: el avance es el saldo de esa cuenta.", "Create a goal and link it to a savings account: progress is that account's balance.")) }
        items(goals, key = { it.goal.id }) { g ->
            HomeCard(onClick = { open(g.goal) }) {
                Row { Text(g.goal.name, Modifier.weight(1f), fontWeight = FontWeight.SemiBold); Text("${(g.ratio * 100).toInt()} %") }
                Text(tr("${money(g.savedMinor)} de ${money(g.goal.targetMinor)}", "${money(g.savedMinor)} of ${money(g.goal.targetMinor)}") + (g.goal.targetDate?.let { tr(" · para el ${Dates.showIso(it)}", " · by ${Dates.showIso(it)}") } ?: ""),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(6.dp))
                LinearProgressIndicator(progress = { g.ratio }, modifier = Modifier.fillMaxWidth().height(8.dp), drawStopIndicator = {})
            }
        }
    }
}

@Composable
private fun CategoriesTab(vm: HomeViewModel, open: (Any) -> Unit) {
    val f = vm.c.finance
    val cats by vm.query("category", initial = emptyList<Category>()) { f.categories() }
    LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        CategoryKind.entries.forEach { kind ->
            item { SectionTitle(if (kind == CategoryKind.EXPENSE) tr("Gastos", "Expenses") else tr("Ingresos", "Income")) }
            items(cats.filter { it.kind == kind }, key = { it.id }) { c -> ListRow(c.name, null, dot = StatusColors.of(c.color), onClick = { open(c) }) }
        }
    }
}

// ───── Dialogs ─────

@Composable
fun TxnDialog(vm: HomeViewModel, existing: Txn?, initialType: TxnType, onDismiss: () -> Unit) {
    val f = vm.c.finance
    val accounts by vm.query("account", initial = emptyList<Account>()) { f.accounts() }
    val cats by vm.query("category", initial = emptyList<Category>()) { f.categories() }
    var type by remember { mutableStateOf(existing?.type ?: initialType) }
    var amount by remember { mutableStateOf(Money.editable(existing?.amountMinor)) }
    var description by remember { mutableStateOf(existing?.description.orEmpty()) }
    var merchant by remember { mutableStateOf(existing?.merchant.orEmpty()) }
    var date by remember { mutableStateOf(Dates.parseIso(existing?.occurredOn) ?: Dates.today()) }
    var accountId by remember { mutableStateOf(existing?.accountId) }
    var toAccountId by remember { mutableStateOf(existing?.toAccountId) }
    var categoryId by remember { mutableStateOf(existing?.categoryId) }
    var tax by remember { mutableStateOf(existing?.taxDeductible ?: false) }
    var confirmDelete by remember { mutableStateOf(false) }
    val kind = if (type == TxnType.INCOME) CategoryKind.INCOME else CategoryKind.EXPENSE
    val kindCats = cats.filter { it.kind == kind }
    LaunchedEffect(accounts) { if (accountId == null) accountId = accounts.firstOrNull()?.id }
    LaunchedEffect(type, cats) { if (categoryId == null || kindCats.none { it.id == categoryId }) categoryId = (Defaults.OTHER_EXPENSE.firstIn(kindCats) { it.name } ?: Defaults.OTHER_INCOME.firstIn(kindCats) { it.name })?.id ?: kindCats.firstOrNull()?.id }

    FormDialog(if (existing == null) tr("Nuevo movimiento", "New transaction") else tr("Editar movimiento", "Edit transaction"), onDismiss, onDelete = existing?.let { { confirmDelete = true } }, onSave = {
        val minor = parseRequiredMoney(amount) ?: return@FormDialog tr("Escribe un valor válido mayor que cero.", "Enter a valid amount greater than zero.")
        val acc = accountId ?: return@FormDialog tr("Elige una cuenta.", "Choose an account.")
        val t = (existing ?: Txn(householdId = vm.c.store.hid, type = type, amountMinor = minor, accountId = acc, occurredOn = date.toString()))
            .copy(type = type, amountMinor = minor, accountId = acc, toAccountId = toAccountId, categoryId = categoryId, occurredOn = date.toString(),
                description = description.ifBlank { null }, merchant = merchant.ifBlank { null }, taxDeductible = tax)
        vm.run(tr("Movimiento guardado.", "Transaction saved."), onDismiss) { f.saveTransaction(t) }
        null
    }) {
        Dropdown(tr("Tipo", "Type"), TxnType.entries.map { it to it.label }, type, { type = it })
        MoneyInput(amount, { amount = it })
        if (type == TxnType.TRANSFER) {
            Dropdown(tr("Desde", "From"), accounts.map { it.id to it.name }, accountId, { accountId = it })
            Dropdown(tr("Hacia", "To"), accounts.map { it.id to it.name }, toAccountId, { toAccountId = it })
        } else {
            Dropdown(tr("Categoría", "Category"), kindCats.map { it.id to it.name }, categoryId, { categoryId = it })
            Dropdown(tr("Cuenta", "Account"), accounts.map { it.id to it.name }, accountId, { accountId = it })
        }
        TextInput(description, { description = it }, tr("Descripción", "Description"))
        if (type == TxnType.EXPENSE) TextInput(merchant, { merchant = it }, tr("Comercio o proveedor (opcional)", "Merchant or vendor (optional)"))
        DateInput(date, { date = it ?: Dates.today() }, tr("Fecha", "Date"), clearable = false)
        if (type == TxnType.EXPENSE) SwitchRow(tr("Deducible de impuestos", "Tax deductible"), tax, { tax = it }, tr("Para tu declaración de renta", "For your tax return"))
    }
    if (confirmDelete && existing != null) ConfirmDialog(tr("Eliminar movimiento", "Delete transaction"), tr("Se eliminará “${existing.description ?: existing.type.label}”.", "“${existing.description ?: existing.type.label}” will be deleted."), onDismiss = { confirmDelete = false }) {
        vm.run(tr("Movimiento eliminado.", "Transaction deleted."), onDismiss) { f.deleteTransaction(existing.id) }
    }
}

@Composable
private fun BudgetDialog(vm: HomeViewModel, month: String, existing: BudgetUsage?, onDismiss: () -> Unit) {
    val f = vm.c.finance
    val cats by vm.query("category", initial = emptyList<Category>()) { f.categories(CategoryKind.EXPENSE) }
    var categoryId by remember { mutableStateOf(existing?.budget?.categoryId) }
    var limit by remember { mutableStateOf(Money.editable(existing?.budget?.limitMinor)) }
    LaunchedEffect(cats) { if (categoryId == null) categoryId = cats.firstOrNull()?.id }
    FormDialog(if (existing == null) tr("Nuevo presupuesto", "New budget") else tr("Editar presupuesto", "Edit budget"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Presupuesto eliminado.", "Budget deleted."), onDismiss) { f.deleteBudget(it.budget.id) } } },
        onSave = {
            val minor = Money.parse(limit) ?: return@FormDialog tr("Escribe un límite válido.", "Enter a valid limit.")
            val cat = categoryId ?: return@FormDialog tr("Elige una categoría.", "Choose a category.")
            vm.run(tr("Presupuesto guardado.", "Budget saved."), onDismiss) { f.saveBudget(cat, month, minor) }
            null
        }) {
        Text(tr("Mes: ${Dates.showMonth(YearMonth.parse(month))}", "Month: ${Dates.showMonth(YearMonth.parse(month))}"), color = MaterialTheme.colorScheme.onSurfaceVariant)
        Dropdown(tr("Categoría", "Category"), cats.map { it.id to it.name }, categoryId, { categoryId = it })
        MoneyInput(limit, { limit = it }, tr("Límite mensual (${com.homeos.homeos.core.Money.currency})", "Monthly limit (${com.homeos.homeos.core.Money.currency})"))
    }
}

@Composable
private fun BillDialog(vm: HomeViewModel, existing: Bill?, onDismiss: () -> Unit) {
    val f = vm.c.finance
    val cats by vm.query("category", initial = emptyList<Category>()) { f.categories(CategoryKind.EXPENSE) }
    val accounts by vm.query("account", initial = emptyList<Account>()) { f.accounts() }
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var payee by remember { mutableStateOf(existing?.payee.orEmpty()) }
    var amount by remember { mutableStateOf(Money.editable(existing?.expectedAmountMinor)) }
    var due by remember { mutableStateOf(Dates.parseIso(existing?.nextDueOn) ?: Dates.today().plusDays(7)) }
    var rule by remember { mutableStateOf(existing?.recurrenceRule ?: "FREQ=MONTHLY") }
    var categoryId by remember { mutableStateOf(existing?.categoryId) }
    var accountId by remember { mutableStateOf(existing?.accountId) }
    var days by remember { mutableStateOf((existing?.remindDaysBefore ?: 2).toString()) }
    var active by remember { mutableStateOf(existing?.active ?: true) }
    var autopay by remember { mutableStateOf(existing?.autopay ?: false) }
    LaunchedEffect(cats) { if (categoryId == null) categoryId = Defaults.UTILITIES.firstIn(cats) { it.name }?.id ?: cats.firstOrNull()?.id }
    FormDialog(if (existing == null) tr("Nueva factura", "New bill") else tr("Editar factura", "Edit bill"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Factura eliminada.", "Bill deleted."), onDismiss) { f.deleteBill(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe el nombre de la factura.", "Enter the bill name.")
            val minor = moneyOrNull(amount)
            if (amount.isNotBlank() && minor == null) return@FormDialog tr("El valor no es válido.", "The amount isn't valid.")
            val b = (existing ?: Bill(householdId = vm.c.store.hid, name = name, nextDueOn = due.toString())).copy(
                name = name.trim(), payee = payee.ifBlank { null }, expectedAmountMinor = minor, nextDueOn = due.toString(),
                recurrenceRule = pin(rule, due), categoryId = categoryId, accountId = accountId, remindDaysBefore = days.toIntOrNull() ?: 2,
                active = active, autopay = autopay)
            vm.run(tr("Factura guardada.", "Bill saved."), onDismiss) { f.saveBill(b) }
            null
        }) {
        TextInput(name, { name = it }, tr("Nombre (Energía, Arriendo, Netflix…)", "Name (Electricity, Rent, Netflix…)"))
        TextInput(payee, { payee = it }, tr("Empresa o beneficiario (opcional)", "Company or payee (optional)"))
        MoneyInput(amount, { amount = it }, tr("Valor estimado (${com.homeos.homeos.core.Money.currency})", "Estimated amount (${com.homeos.homeos.core.Money.currency})"))
        DateInput(due, { due = it ?: due }, tr("Próximo vencimiento", "Next due date"), clearable = false)
        RecurrenceInput(rule, { rule = it ?: "" }, due)
        Dropdown(tr("Categoría", "Category"), cats.map { it.id to it.name }, categoryId, { categoryId = it })
        Dropdown(tr("Cuenta de pago", "Pay from account"), listOf<Pair<String?, String>>(null to tr("Sin definir", "Not set")) + accounts.map { it.id to it.name }, accountId, { accountId = it })
        NumberInput(days, { days = it }, tr("Avisarme días antes", "Remind me days before"))
        SwitchRow(tr("Débito automático", "Autopay"), autopay, { autopay = it })
        SwitchRow(tr("Activa", "Active"), active, { active = it })
    }
}

@Composable
private fun PayBillDialog(vm: HomeViewModel, bill: Bill, onDismiss: () -> Unit) {
    val f = vm.c.finance
    val accounts by vm.query("account", initial = emptyList<Account>()) { f.accounts() }
    var amount by remember { mutableStateOf(Money.editable(bill.expectedAmountMinor)) }
    var date by remember { mutableStateOf(Dates.today()) }
    var accountId by remember { mutableStateOf(bill.accountId) }
    LaunchedEffect(accounts) { if (accountId == null) accountId = accounts.firstOrNull()?.id }
    FormDialog(tr("Pagar ${bill.name}", "Pay ${bill.name}"), onDismiss, saveLabel = tr("Registrar pago", "Record payment"), onSave = {
        val minor = parseRequiredMoney(amount) ?: return@FormDialog tr("Escribe el valor pagado.", "Enter the amount paid.")
        val acc = accountId ?: return@FormDialog tr("Elige la cuenta.", "Choose the account.")
        vm.run(tr("Pago registrado y próximo vencimiento actualizado.", "Payment recorded and next due date updated."), onDismiss) { f.payBill(bill.id, minor, date, acc) }
        null
    }) {
        Text(tr("Vencimiento: ${Dates.showIso(bill.nextDueOn)}. Se creará un gasto y la factura pasará a su próxima fecha.", "Due: ${Dates.showIso(bill.nextDueOn)}. An expense will be created and the bill will move to its next due date."), color = MaterialTheme.colorScheme.onSurfaceVariant)
        MoneyInput(amount, { amount = it }, tr("Valor pagado (${com.homeos.homeos.core.Money.currency})", "Amount paid (${com.homeos.homeos.core.Money.currency})"))
        DateInput(date, { date = it ?: date }, tr("Fecha de pago", "Payment date"), clearable = false)
        Dropdown(tr("Cuenta", "Account"), accounts.map { it.id to it.name }, accountId, { accountId = it })
    }
}

@Composable
private fun AccountDialog(vm: HomeViewModel, existing: Account?, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var type by remember { mutableStateOf(existing?.type ?: AccountType.BANK) }
    var opening by remember { mutableStateOf(Money.editable(existing?.openingBalanceMinor)) }
    FormDialog(if (existing == null) tr("Nueva cuenta", "New account") else tr("Editar cuenta", "Edit account"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Cuenta archivada.", "Account archived."), onDismiss) { vm.c.finance.archiveAccount(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe el nombre de la cuenta.", "Enter the account name.")
            val minor = if (opening.isBlank()) 0L else Money.parse(opening) ?: return@FormDialog tr("El saldo inicial no es válido.", "The opening balance isn't valid.")
            val a = (existing ?: Account(householdId = vm.c.store.hid, name = name)).copy(name = name.trim(), type = type, openingBalanceMinor = minor)
            vm.run(tr("Cuenta guardada.", "Account saved."), onDismiss) { vm.c.finance.saveAccount(a) }
            null
        }) {
        TextInput(name, { name = it }, tr("Nombre", "Name"))
        Dropdown(tr("Tipo", "Type"), AccountType.entries.map { it to it.label }, type, { type = it })
        MoneyInput(opening, { opening = it }, tr("Saldo inicial (${com.homeos.homeos.core.Money.currency})", "Opening balance (${com.homeos.homeos.core.Money.currency})"))
    }
}

@Composable
private fun GoalDialog(vm: HomeViewModel, existing: SavingsGoal?, onDismiss: () -> Unit) {
    val accounts by vm.query("account", initial = emptyList<Account>()) { vm.c.finance.accounts() }
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var target by remember { mutableStateOf(Money.editable(existing?.targetMinor)) }
    var date by remember { mutableStateOf(Dates.parseIso(existing?.targetDate)) }
    var accountId by remember { mutableStateOf(existing?.accountId) }
    LaunchedEffect(accounts) { if (accountId == null) accountId = accounts.firstOrNull { it.type == AccountType.SAVINGS }?.id }
    FormDialog(if (existing == null) tr("Nueva meta de ahorro", "New savings goal") else tr("Editar meta", "Edit goal"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Meta eliminada.", "Goal deleted."), onDismiss) { vm.c.finance.deleteGoal(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe el nombre de la meta.", "Enter the goal name.")
            val minor = parseRequiredMoney(target) ?: return@FormDialog tr("Escribe el valor objetivo.", "Enter the target amount.")
            val g = (existing ?: SavingsGoal(householdId = vm.c.store.hid, name = name, targetMinor = minor)).copy(name = name.trim(), targetMinor = minor, targetDate = date?.toString(), accountId = accountId)
            vm.run(tr("Meta guardada.", "Goal saved."), onDismiss) { vm.c.finance.saveGoal(g) }
            null
        }) {
        TextInput(name, { name = it }, tr("Nombre (Vacaciones, Fondo de emergencia…)", "Name (Vacation, Emergency fund…)"))
        MoneyInput(target, { target = it }, tr("Valor objetivo (${com.homeos.homeos.core.Money.currency})", "Target amount (${com.homeos.homeos.core.Money.currency})"))
        DateInput(date, { date = it }, tr("Fecha objetivo (opcional)", "Target date (optional)"))
        Dropdown(tr("Cuenta vinculada", "Linked account"), listOf<Pair<String?, String>>(null to tr("Ninguna", "None")) + accounts.map { it.id to it.name }, accountId, { accountId = it })
    }
}

@Composable
private fun CategoryDialog(vm: HomeViewModel, existing: Category?, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var kind by remember { mutableStateOf(existing?.kind ?: CategoryKind.EXPENSE) }
    var color by remember { mutableStateOf(existing?.color ?: "green") }
    FormDialog(if (existing == null) tr("Nueva categoría", "New category") else tr("Editar categoría", "Edit category"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Categoría eliminada o archivada.", "Category deleted or archived."), onDismiss) { vm.c.finance.deleteCategory(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe el nombre.", "Enter a name.")
            val c = (existing ?: Category(householdId = vm.c.store.hid, name = name, kind = kind)).copy(name = name.trim(), kind = kind, color = color)
            vm.run(tr("Categoría guardada.", "Category saved."), onDismiss) { vm.c.finance.saveCategory(c) }
            null
        }) {
        TextInput(name, { name = it }, tr("Nombre", "Name"))
        if (existing == null) Dropdown(tr("Tipo", "Type"), CategoryKind.entries.map { it to it.label }, kind, { kind = it })
        Dropdown("Color", StatusColors.names.map { it to it.replaceFirstChar { c -> c.uppercase() } }, color, { color = it })
    }
}
