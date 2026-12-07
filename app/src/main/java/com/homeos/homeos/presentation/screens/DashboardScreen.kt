package com.homeos.homeos.presentation.screens

import com.homeos.homeos.core.tr
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.homeos.homeos.core.Dates
import com.homeos.homeos.data.service.DashboardData
import com.homeos.homeos.domain.TxnType
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.Route
import com.homeos.homeos.presentation.components.*
import com.homeos.homeos.presentation.query

/** Dashboard cards the user can hide in Ajustes. */
enum class DashCard(private val es: String, private val en: String) {
    FINANCE("Resumen del mes", "Monthly summary"), ALERTS("Alertas", "Alerts"), ACTIONS("Acciones rápidas", "Quick actions"),
    UPCOMING("Próximos 7 días", "Next 7 days"), BUDGETS("Presupuestos", "Budgets"), ACCOUNTS("Cuentas", "Accounts");

    val title: String get() = tr(es, en)
}

@Composable
fun DashboardScreen(vm: HomeViewModel) {
    val data by vm.query(*vm.c.dashboard.tables, initial = DashboardData()) { vm.c.dashboard.load() }
    val session by vm.session.collectAsStateWithLifecycle()
    val hidden by vm.c.dashboardPrefs.hidden.collectAsStateWithLifecycle()
    var dialog by remember { mutableStateOf<String?>(null) }

    ScreenScaffold(tr("Hola, ${session?.name?.substringBefore(' ') ?: ""}", "Hi, ${session?.name?.substringBefore(' ') ?: ""}"), subtitle = Dates.showShort(Dates.today()), actions = {
        IconButton(onClick = { vm.go(Route.Top.SETTINGS) }) { Icon(Icons.Filled.Settings, tr("Ajustes", "Settings")) }
    }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 32.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (DashCard.FINANCE.name !in hidden) item {
                HomeCard(highlight = true, onClick = { vm.tab(Route.Top.FINANCE) }) {
                    Text(tr("Balance de ${Dates.showMonth(java.time.YearMonth.now(Dates.zone))}", "${Dates.showMonth(java.time.YearMonth.now(Dates.zone))} balance"), style = MaterialTheme.typography.labelLarge)
                    Text(money(data.month.balanceMinor), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold,
                        color = if (data.month.balanceMinor < 0) StatusColors.danger else MaterialTheme.colorScheme.onPrimaryContainer)
                    Spacer(Modifier.height(8.dp))
                    Row(Modifier.fillMaxWidth()) {
                        StatValue(tr("Ingresos", "Income"), money(data.month.incomeMinor), StatusColors.success, Modifier.weight(1f))
                        StatValue(tr("Gastos", "Expenses"), money(data.month.expenseMinor), StatusColors.danger, Modifier.weight(1f))
                    }
                    data.budgetUsed?.let {
                        Spacer(Modifier.height(10.dp))
                        Text(tr("Presupuesto usado: ${(it * 100).toInt()} %", "Budget used: ${(it * 100).toInt()}%"), style = MaterialTheme.typography.labelMedium)
                        Spacer(Modifier.height(4.dp)); RatioBar(it)
                    }
                }
            }
            if (DashCard.ACTIONS.name !in hidden) item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                    QuickAction(tr("Gasto", "Expense"), Icons.Filled.RemoveCircleOutline, Modifier.weight(1f)) { dialog = "expense" }
                    QuickAction(tr("Ingreso", "Income"), Icons.Filled.AddCircleOutline, Modifier.weight(1f)) { dialog = "income" }
                    QuickAction(tr("Compra", "Shopping"), Icons.Filled.AddShoppingCart, Modifier.weight(1f)) { dialog = "shopping" }
                    QuickAction(tr("Tarea", "Task"), Icons.Filled.AddTask, Modifier.weight(1f)) { dialog = "task" }
                }
            }
            if (DashCard.ALERTS.name !in hidden && data.alerts.isNotEmpty()) {
                item { SectionTitle(tr("Alertas", "Alerts")) }
                items(data.alerts) { a ->
                    ListRow(a.title, a.detail, dot = when (a.severity) { 3 -> StatusColors.danger; 2 -> StatusColors.warning; else -> StatusColors.info },
                        onClick = { Route.fromTarget(a.target)?.let { r -> if (r in Route.BOTTOM) vm.tab(r as Route.Top) else vm.go(r) } })
                }
            }
            if (DashCard.UPCOMING.name !in hidden) {
                item { SectionTitle(tr("Próximos 7 días", "Next 7 days"), action = { TextButton(onClick = { vm.go(Route.Top.CALENDAR) }) { Text(tr("Calendario", "Calendar")) } }) }
                if (data.upcoming.isEmpty()) item { Text(tr("Nada programado. ¡Buen momento para planear la semana!", "Nothing scheduled. A great time to plan your week!"), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                items(data.upcoming) { a -> ListRow(a.title, listOfNotNull(Dates.showShort(a.date), a.kind.label, a.detail).joinToString(" · "), dot = agendaColor(a.kind)) }
            }
            if (DashCard.BUDGETS.name !in hidden && data.budgets.isNotEmpty()) {
                item { SectionTitle(tr("Presupuestos", "Budgets")) }
                items(data.budgets) { b ->
                    HomeCard {
                        Row { Text(b.category?.name ?: tr("Categoría", "Category"), Modifier.weight(1f), fontWeight = FontWeight.SemiBold); Text("${money(b.spentMinor)} / ${money(b.budget.limitMinor)}", style = MaterialTheme.typography.bodySmall) }
                        Spacer(Modifier.height(6.dp)); RatioBar(b.ratio)
                    }
                }
            }
            if (DashCard.ACCOUNTS.name !in hidden && data.balances.isNotEmpty()) {
                item { SectionTitle(tr("Cuentas", "Accounts")) }
                items(data.balances) { b -> ListRow(b.account.name, b.account.type.label, money(b.balanceMinor), if (b.balanceMinor < 0) StatusColors.danger else null) }
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AssistChip(onClick = { vm.tab(Route.Top.TASKS) }, label = { Text(plural(data.openTasks, tr("tarea abierta", "open task"), tr("tareas abiertas", "open tasks"))) }, leadingIcon = { Icon(Icons.Filled.TaskAlt, null) })
                    AssistChip(onClick = { vm.tab(Route.Top.SHOPPING) }, label = { Text(tr("${data.pendingShopping} por comprar", "${data.pendingShopping} to buy")) }, leadingIcon = { Icon(Icons.Filled.ShoppingCart, null) })
                }
            }
        }
    }

    when (dialog) {
        "expense" -> TxnDialog(vm, null, TxnType.EXPENSE) { dialog = null }
        "income" -> TxnDialog(vm, null, TxnType.INCOME) { dialog = null }
        "shopping" -> QuickShoppingDialog(vm) { dialog = null }
        "task" -> TaskDialog(vm, null) { dialog = null }
    }
}

@Composable
private fun QuickAction(text: String, icon: androidx.compose.ui.graphics.vector.ImageVector, modifier: Modifier, onClick: () -> Unit) {
    FilledTonalButton(onClick = onClick, modifier = modifier.height(64.dp), contentPadding = PaddingValues(4.dp)) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(icon, null); Text(text, style = MaterialTheme.typography.labelSmall)
        }
    }
}

fun agendaColor(kind: com.homeos.homeos.data.service.AgendaKind) = when (kind) {
    com.homeos.homeos.data.service.AgendaKind.BILL -> StatusColors.warning
    com.homeos.homeos.data.service.AgendaKind.TASK -> StatusColors.info
    com.homeos.homeos.data.service.AgendaKind.MEAL -> StatusColors.success
    com.homeos.homeos.data.service.AgendaKind.WASTE -> StatusColors.of("teal")
    com.homeos.homeos.data.service.AgendaKind.MAINTENANCE, com.homeos.homeos.data.service.AgendaKind.REPAIR -> StatusColors.of("brown")
    com.homeos.homeos.data.service.AgendaKind.EVENT -> StatusColors.of("purple")
    com.homeos.homeos.data.service.AgendaKind.LAUNDRY -> StatusColors.of("cyan")
    com.homeos.homeos.data.service.AgendaKind.REMINDER -> StatusColors.of("pink")
}
