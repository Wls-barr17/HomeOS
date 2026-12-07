package com.homeos.homeos.presentation.screens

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
        IconButton(onClick = { onChange(month.minusMonths(1)) }) { Icon(Icons.Filled.ChevronLeft, "Mes anterior") }
        Text(Dates.showMonth(month), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        IconButton(onClick = { onChange(month.plusMonths(1)) }) { Icon(Icons.Filled.ChevronRight, "Mes siguiente") }
    }
}

@Composable
fun FinanceScreen(vm: HomeViewModel) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var month by remember { mutableStateOf(YearMonth.now(Dates.zone)) }
    var dialog by remember { mutableStateOf<Any?>(null) }   // "txn:EXPENSE" / Txn / "budget" / Budget / "bill" / Bill / …
    val f = vm.c.finance
    val tabs = listOf("Movimientos", "Presupuestos", "Facturas", "Cuentas", "Metas", "Categorías")

    ScreenScaffold("Finanzas", onBack = vm.backAction, fab = {
        when (tab) {
            0 -> AddFab("Movimiento") { dialog = "txn" }
            1 -> AddFab("Presupuesto") { dialog = "budget" }
            2 -> AddFab("Factura") { dialog = "bill" }
            3 -> AddFab("Cuenta") { dialog = "account" }
            4 -> AddFab("Meta") { dialog = "goal" }
            5 -> AddFab("Categoría") { dialog = "category" }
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
                    StatValue("Ingresos", money(summary.incomeMinor), StatusColors.success, Modifier.weight(1f))
                    StatValue("Gastos", money(summary.expenseMinor), StatusColors.danger, Modifier.weight(1f))
                    StatValue("Balance", money(summary.balanceMinor), modifier = Modifier.weight(1f))
                }
            }
        }
        if (txns.isEmpty()) item { EmptyState(Icons.Filled.ReceiptLong, "Sin movimientos este mes", "Registra gastos e ingresos con el botón “Movimiento”.") }
        items(txns, key = { it.id }) { t ->
            val cat = t.categoryId?.let(cats::get)
            val subtitle = listOfNotNull(Dates.showIso(t.occurredOn),
                if (t.type == TxnType.TRANSFER) "${accounts[t.accountId]?.name} → ${t.toAccountId?.let(accounts::get)?.name}" else cat?.name,
                accounts[t.accountId]?.name.takeIf { t.type != TxnType.TRANSFER },
                t.billId?.let { "Factura" }, t.shoppingListId?.let { "Compra" }, t.sourceType?.let { "Automático" }).joinToString(" · ")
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
            EmptyState(Icons.Filled.Savings, "Sin presupuestos para este mes", "Define un límite por categoría. Te avisaremos al llegar al 80 % y al 100 %.")
            TextButton(onClick = { vm.run("Presupuestos copiados del mes anterior.") { if (f.copyBudgetsFromPrevious(month.toString()) == 0) error("El mes anterior no tiene presupuestos.") } }) {
                Text("Copiar presupuestos del mes anterior")
            }
        } else {
            val limit = usage.sumOf { it.budget.limitMinor }; val spent = usage.sumOf { it.spentMinor }
            item {
                HomeCard(highlight = true) {
                    Text("Total presupuestado", style = MaterialTheme.typography.labelLarge)
                    Text("${money(spent)} de ${money(limit)}", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.height(6.dp)); RatioBar(if (limit == 0L) 0f else spent.toFloat() / limit)
                }
            }
        }
        items(usage, key = { it.budget.id }) { u ->
            HomeCard(onClick = { open(u) }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(u.category?.name ?: "Categoría", Modifier.weight(1f), fontWeight = FontWeight.SemiBold)
                    Pill("${(u.ratio * 100).toInt()} %", StatusColors.ratio(u.ratio))
                }
                Text("${money(u.spentMinor)} de ${money(u.budget.limitMinor)} · quedan ${money((u.budget.limitMinor - u.spentMinor).coerceAtLeast(0))}",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(6.dp)); RatioBar(u.ratio)
            }
        }
        val unbudgeted = spend.filter { s -> usage.none { it.budget.categoryId == s.category?.id } }
        if (unbudgeted.isNotEmpty()) {
            item { SectionTitle("Gastos sin presupuesto") }
            items(unbudgeted) { s -> ListRow(s.category?.name ?: "Sin categoría", null, money(s.spentMinor), dot = StatusColors.of(s.category?.color)) }
        }
    }
}

@Composable
private fun BillsTab(vm: HomeViewModel, open: (Any) -> Unit) {
    val f = vm.c.finance
    val bills by vm.query(*f.tables, initial = emptyList<Bill>()) { f.bills(activeOnly = false) }
    val today = Dates.today()
    LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (bills.isEmpty()) item { EmptyState(Icons.Filled.Receipt, "Sin facturas", "Agrega servicios, arriendo o suscripciones. Recibirás un recordatorio antes del vencimiento.") }
        items(bills, key = { it.id }) { b ->
            val due = Dates.parseIso(b.nextDueOn)
            val overdue = b.active && due != null && due.isBefore(today)
            ListRow(
                b.name,
                listOfNotNull(if (b.active) "Vence ${Dates.show(due)}" else "Inactiva", Recurrence.describe(b.recurrenceRule).takeIf { b.recurrenceRule != null }, b.payee).joinToString(" · "),
                trailing = b.expectedAmountMinor?.let(::money), muted = !b.active,
                dot = when { !b.active -> StatusColors.muted; overdue -> StatusColors.danger; due != null && !due.isAfter(today.plusDays(5)) -> StatusColors.warning; else -> StatusColors.success },
                onClick = { open(b) },
                actions = { if (b.active) TextButton(onClick = { open(PayBill(b)) }) { Text("Pagar") } },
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
                Text("Saldo total", style = MaterialTheme.typography.labelLarge)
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
        if (goals.isEmpty()) item { EmptyState(Icons.Filled.Flag, "Sin metas de ahorro", "Crea una meta y vincúlala a una cuenta de ahorro: el avance es el saldo de esa cuenta.") }
        items(goals, key = { it.goal.id }) { g ->
            HomeCard(onClick = { open(g.goal) }) {
                Row { Text(g.goal.name, Modifier.weight(1f), fontWeight = FontWeight.SemiBold); Text("${(g.ratio * 100).toInt()} %") }
                Text("${money(g.savedMinor)} de ${money(g.goal.targetMinor)}" + (g.goal.targetDate?.let { " · para el ${Dates.showIso(it)}" } ?: ""),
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
            item { SectionTitle(if (kind == CategoryKind.EXPENSE) "Gastos" else "Ingresos") }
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
    LaunchedEffect(type, cats) { if (categoryId == null || kindCats.none { it.id == categoryId }) categoryId = kindCats.firstOrNull { it.name == "Otros" || it.name == "Otros ingresos" }?.id ?: kindCats.firstOrNull()?.id }

    FormDialog(if (existing == null) "Nuevo movimiento" else "Editar movimiento", onDismiss, onDelete = existing?.let { { confirmDelete = true } }, onSave = {
        val minor = parseRequiredMoney(amount) ?: return@FormDialog "Escribe un valor válido mayor que cero."
        val acc = accountId ?: return@FormDialog "Elige una cuenta."
        val t = (existing ?: Txn(householdId = vm.c.store.hid, type = type, amountMinor = minor, accountId = acc, occurredOn = date.toString()))
            .copy(type = type, amountMinor = minor, accountId = acc, toAccountId = toAccountId, categoryId = categoryId, occurredOn = date.toString(),
                description = description.ifBlank { null }, merchant = merchant.ifBlank { null }, taxDeductible = tax)
        vm.run("Movimiento guardado.", onDismiss) { f.saveTransaction(t) }
        null
    }) {
        Dropdown("Tipo", TxnType.entries.map { it to it.label }, type, { type = it })
        MoneyInput(amount, { amount = it })
        if (type == TxnType.TRANSFER) {
            Dropdown("Desde", accounts.map { it.id to it.name }, accountId, { accountId = it })
            Dropdown("Hacia", accounts.map { it.id to it.name }, toAccountId, { toAccountId = it })
        } else {
            Dropdown("Categoría", kindCats.map { it.id to it.name }, categoryId, { categoryId = it })
            Dropdown("Cuenta", accounts.map { it.id to it.name }, accountId, { accountId = it })
        }
        TextInput(description, { description = it }, "Descripción")
        if (type == TxnType.EXPENSE) TextInput(merchant, { merchant = it }, "Comercio o proveedor (opcional)")
        DateInput(date, { date = it ?: Dates.today() }, "Fecha", clearable = false)
        if (type == TxnType.EXPENSE) SwitchRow("Deducible de impuestos", tax, { tax = it }, "Para tu declaración de renta")
    }
    if (confirmDelete && existing != null) ConfirmDialog("Eliminar movimiento", "Se eliminará “${existing.description ?: existing.type.label}”.", onDismiss = { confirmDelete = false }) {
        vm.run("Movimiento eliminado.", onDismiss) { f.deleteTransaction(existing.id) }
    }
}

@Composable
private fun BudgetDialog(vm: HomeViewModel, month: String, existing: BudgetUsage?, onDismiss: () -> Unit) {
    val f = vm.c.finance
    val cats by vm.query("category", initial = emptyList<Category>()) { f.categories(CategoryKind.EXPENSE) }
    var categoryId by remember { mutableStateOf(existing?.budget?.categoryId) }
    var limit by remember { mutableStateOf(Money.editable(existing?.budget?.limitMinor)) }
    LaunchedEffect(cats) { if (categoryId == null) categoryId = cats.firstOrNull()?.id }
    FormDialog(if (existing == null) "Nuevo presupuesto" else "Editar presupuesto", onDismiss,
        onDelete = existing?.let { { vm.run("Presupuesto eliminado.", onDismiss) { f.deleteBudget(it.budget.id) } } },
        onSave = {
            val minor = Money.parse(limit) ?: return@FormDialog "Escribe un límite válido."
            val cat = categoryId ?: return@FormDialog "Elige una categoría."
            vm.run("Presupuesto guardado.", onDismiss) { f.saveBudget(cat, month, minor) }
            null
        }) {
        Text("Mes: ${Dates.showMonth(YearMonth.parse(month))}", color = MaterialTheme.colorScheme.onSurfaceVariant)
        Dropdown("Categoría", cats.map { it.id to it.name }, categoryId, { categoryId = it })
        MoneyInput(limit, { limit = it }, "Límite mensual (${com.homeos.homeos.core.Money.currency})")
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
    LaunchedEffect(cats) { if (categoryId == null) categoryId = cats.firstOrNull { it.name == "Servicios públicos" }?.id ?: cats.firstOrNull()?.id }
    FormDialog(if (existing == null) "Nueva factura" else "Editar factura", onDismiss,
        onDelete = existing?.let { { vm.run("Factura eliminada.", onDismiss) { f.deleteBill(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog "Escribe el nombre de la factura."
            val minor = moneyOrNull(amount)
            if (amount.isNotBlank() && minor == null) return@FormDialog "El valor no es válido."
            val b = (existing ?: Bill(householdId = vm.c.store.hid, name = name, nextDueOn = due.toString())).copy(
                name = name.trim(), payee = payee.ifBlank { null }, expectedAmountMinor = minor, nextDueOn = due.toString(),
                recurrenceRule = pin(rule, due), categoryId = categoryId, accountId = accountId, remindDaysBefore = days.toIntOrNull() ?: 2,
                active = active, autopay = autopay)
            vm.run("Factura guardada.", onDismiss) { f.saveBill(b) }
            null
        }) {
        TextInput(name, { name = it }, "Nombre (Energía, Arriendo, Netflix…)")
        TextInput(payee, { payee = it }, "Empresa o beneficiario (opcional)")
        MoneyInput(amount, { amount = it }, "Valor estimado (${com.homeos.homeos.core.Money.currency})")
        DateInput(due, { due = it ?: due }, "Próximo vencimiento", clearable = false)
        RecurrenceInput(rule, { rule = it ?: "" }, due)
        Dropdown("Categoría", cats.map { it.id to it.name }, categoryId, { categoryId = it })
        Dropdown("Cuenta de pago", listOf<Pair<String?, String>>(null to "Sin definir") + accounts.map { it.id to it.name }, accountId, { accountId = it })
        NumberInput(days, { days = it }, "Avisarme días antes")
        SwitchRow("Débito automático", autopay, { autopay = it })
        SwitchRow("Activa", active, { active = it })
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
    FormDialog("Pagar ${bill.name}", onDismiss, saveLabel = "Registrar pago", onSave = {
        val minor = parseRequiredMoney(amount) ?: return@FormDialog "Escribe el valor pagado."
        val acc = accountId ?: return@FormDialog "Elige la cuenta."
        vm.run("Pago registrado y próximo vencimiento actualizado.", onDismiss) { f.payBill(bill.id, minor, date, acc) }
        null
    }) {
        Text("Vencimiento: ${Dates.showIso(bill.nextDueOn)}. Se creará un gasto y la factura pasará a su próxima fecha.", color = MaterialTheme.colorScheme.onSurfaceVariant)
        MoneyInput(amount, { amount = it }, "Valor pagado (${com.homeos.homeos.core.Money.currency})")
        DateInput(date, { date = it ?: date }, "Fecha de pago", clearable = false)
        Dropdown("Cuenta", accounts.map { it.id to it.name }, accountId, { accountId = it })
    }
}

@Composable
private fun AccountDialog(vm: HomeViewModel, existing: Account?, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var type by remember { mutableStateOf(existing?.type ?: AccountType.BANK) }
    var opening by remember { mutableStateOf(Money.editable(existing?.openingBalanceMinor)) }
    FormDialog(if (existing == null) "Nueva cuenta" else "Editar cuenta", onDismiss,
        onDelete = existing?.let { { vm.run("Cuenta archivada.", onDismiss) { vm.c.finance.archiveAccount(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog "Escribe el nombre de la cuenta."
            val minor = if (opening.isBlank()) 0L else Money.parse(opening) ?: return@FormDialog "El saldo inicial no es válido."
            val a = (existing ?: Account(householdId = vm.c.store.hid, name = name)).copy(name = name.trim(), type = type, openingBalanceMinor = minor)
            vm.run("Cuenta guardada.", onDismiss) { vm.c.finance.saveAccount(a) }
            null
        }) {
        TextInput(name, { name = it }, "Nombre")
        Dropdown("Tipo", AccountType.entries.map { it to it.label }, type, { type = it })
        MoneyInput(opening, { opening = it }, "Saldo inicial (${com.homeos.homeos.core.Money.currency})")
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
    FormDialog(if (existing == null) "Nueva meta de ahorro" else "Editar meta", onDismiss,
        onDelete = existing?.let { { vm.run("Meta eliminada.", onDismiss) { vm.c.finance.deleteGoal(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog "Escribe el nombre de la meta."
            val minor = parseRequiredMoney(target) ?: return@FormDialog "Escribe el valor objetivo."
            val g = (existing ?: SavingsGoal(householdId = vm.c.store.hid, name = name, targetMinor = minor)).copy(name = name.trim(), targetMinor = minor, targetDate = date?.toString(), accountId = accountId)
            vm.run("Meta guardada.", onDismiss) { vm.c.finance.saveGoal(g) }
            null
        }) {
        TextInput(name, { name = it }, "Nombre (Vacaciones, Fondo de emergencia…)")
        MoneyInput(target, { target = it }, "Valor objetivo (${com.homeos.homeos.core.Money.currency})")
        DateInput(date, { date = it }, "Fecha objetivo (opcional)")
        Dropdown("Cuenta vinculada", listOf<Pair<String?, String>>(null to "Ninguna") + accounts.map { it.id to it.name }, accountId, { accountId = it })
    }
}

@Composable
private fun CategoryDialog(vm: HomeViewModel, existing: Category?, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var kind by remember { mutableStateOf(existing?.kind ?: CategoryKind.EXPENSE) }
    var color by remember { mutableStateOf(existing?.color ?: "green") }
    FormDialog(if (existing == null) "Nueva categoría" else "Editar categoría", onDismiss,
        onDelete = existing?.let { { vm.run("Categoría eliminada o archivada.", onDismiss) { vm.c.finance.deleteCategory(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog "Escribe el nombre."
            val c = (existing ?: Category(householdId = vm.c.store.hid, name = name, kind = kind)).copy(name = name.trim(), kind = kind, color = color)
            vm.run("Categoría guardada.", onDismiss) { vm.c.finance.saveCategory(c) }
            null
        }) {
        TextInput(name, { name = it }, "Nombre")
        if (existing == null) Dropdown("Tipo", CategoryKind.entries.map { it to it.label }, kind, { kind = it })
        Dropdown("Color", StatusColors.names.map { it to it.replaceFirstChar { c -> c.uppercase() } }, color, { color = it })
    }
}
