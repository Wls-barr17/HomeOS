package com.homeos.homeos.presentation.screens

import com.homeos.homeos.core.tr
import android.content.Intent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Money
import com.homeos.homeos.data.db.T
import com.homeos.homeos.data.service.MonthlyReport
import com.homeos.homeos.domain.*
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.components.*
import com.homeos.homeos.presentation.previewColor
import com.homeos.homeos.presentation.query
import kotlinx.coroutines.launch
import java.time.YearMonth

// ───── Reportes ─────
@Composable
fun ReportsScreen(vm: HomeViewModel) {
    var month by remember { mutableStateOf(YearMonth.now(Dates.zone).let { if (Dates.today().dayOfMonth <= 5) it.minusMonths(1) else it }) }
    val report by vm.query(*vm.c.finance.tables, "shopping_list", "task", "laundry_load", "meal_plan_entry", keys = arrayOf(month), initial = null as MonthlyReport?) { vm.c.reports.build(month) }
    val context = LocalContext.current
    val session by vm.session.collectAsStateWithLifecycle()
    ScreenScaffold(tr("Reportes", "Reports"), onBack = vm.backAction, actions = {
        IconButton(onClick = {
            val r = report ?: return@IconButton
            vm.load({ vm.c.reports.toText(r, vm.c.households.household()?.name ?: tr("Mi hogar", "My home")) }) { text ->
                val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_SUBJECT, tr("Reporte del hogar · ${Dates.showMonth(month)}", "Household report · ${Dates.showMonth(month)}"))
                    .putExtra(Intent.EXTRA_TEXT, text)
                    .putExtra(Intent.EXTRA_EMAIL, arrayOf(session?.email.orEmpty()))
                context.startActivity(Intent.createChooser(send, tr("Enviar reporte", "Send report")))
            }
        }) { Icon(Icons.Filled.Share, tr("Enviar reporte por correo", "Email report")) }
    }) { padding ->
        val r = report
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 0.dp, 16.dp, 32.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item { MonthSelector(month) { month = it } }
            if (r == null) return@LazyColumn
            item {
                HomeCard(highlight = true) {
                    Text("Balance", style = MaterialTheme.typography.labelLarge)
                    Text(money(r.summary.balanceMinor), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
                    Row(Modifier.padding(top = 8.dp)) {
                        StatValue(tr("Ingresos", "Income"), money(r.summary.incomeMinor), StatusColors.success, Modifier.weight(1f))
                        StatValue(tr("Gastos", "Expenses"), money(r.summary.expenseMinor), StatusColors.danger, Modifier.weight(1f))
                    }
                    val diff = r.summary.expenseMinor - r.previous.expenseMinor
                    if (r.previous.expenseMinor > 0) Text(
                        if (diff > 0) tr("Gastaste ${money(diff)} más que el mes anterior.", "You spent ${money(diff)} more than last month.") else tr("Gastaste ${money(-diff)} menos que el mes anterior.", "You spent ${money(-diff)} less than last month."),
                        style = MaterialTheme.typography.bodySmall, color = if (diff > 0) StatusColors.danger else StatusColors.success, modifier = Modifier.padding(top = 6.dp))
                }
            }
            if (r.byCategory.isNotEmpty()) {
                item { SectionTitle(tr("Gastos por categoría", "Spending by category")) }
                val max = r.byCategory.maxOf { it.spentMinor }.coerceAtLeast(1)
                items(r.byCategory) { c ->
                    Column {
                        Row { Text(c.category?.name ?: tr("Sin categoría", "Uncategorized"), Modifier.weight(1f)); Text(money(c.spentMinor), fontWeight = FontWeight.SemiBold) }
                        LinearProgressIndicator(progress = { c.spentMinor.toFloat() / max }, color = StatusColors.of(c.category?.color),
                            trackColor = MaterialTheme.colorScheme.surfaceVariant, modifier = Modifier.fillMaxWidth().height(8.dp).padding(top = 2.dp), drawStopIndicator = {})
                    }
                }
            }
            if (r.budgets.isNotEmpty()) {
                item { SectionTitle(tr("Presupuesto frente a real", "Budget vs. actual")) }
                items(r.budgets) { b -> ListRow(b.category?.name ?: "", tr("${money(b.spentMinor)} de ${money(b.budget.limitMinor)}", "${money(b.spentMinor)} of ${money(b.budget.limitMinor)}"), "${(b.ratio * 100).toInt()} %", StatusColors.ratio(b.ratio)) }
            }
            item { SectionTitle(tr("Hogar", "Household")) }
            item {
                HomeCard {
                    Row { StatValue(tr("Compras cerradas", "Shopping trips"), r.shoppingTrips.toString(), modifier = Modifier.weight(1f)); StatValue(tr("Gastado en compras", "Spent on shopping"), money(r.shoppingSpentMinor), modifier = Modifier.weight(1f)) }
                    Spacer(Modifier.height(10.dp))
                    Row { StatValue(tr("Tareas completadas", "Tasks completed"), r.tasksCompleted.toString(), modifier = Modifier.weight(1f)); StatValue(tr("Mantenimiento", "Maintenance"), money(r.repairsSpentMinor), modifier = Modifier.weight(1f)) }
                    Spacer(Modifier.height(10.dp))
                    Row { StatValue(tr("Lavadas", "Laundry loads"), r.laundryLoads.toString(), modifier = Modifier.weight(1f)); StatValue(tr("Comidas preparadas", "Meals cooked"), r.mealsCooked.toString(), modifier = Modifier.weight(1f)) }
                }
            }
            item {
                Text(tr("El día 1 de cada mes recibirás un aviso con el reporte del mes anterior. Usa el botón Compartir para enviarlo por correo.", "On the 1st of each month you'll get a notification with last month's report. Use the Share button to email it."),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

// ───── Historial ─────
@Composable
fun ActivityScreen(vm: HomeViewModel) {
    val entries by vm.query("activity_log", initial = emptyList<ActivityEntry>()) { vm.c.households.activity() }
    val members by vm.query("household", initial = emptyMap<String, String>()) { vm.c.households.members().associate { it.userKey to it.displayName } }
    ScreenScaffold(tr("Historial", "Activity"), onBack = vm.backAction) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 32.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (entries.isEmpty()) item { EmptyState(Icons.Filled.History, tr("Sin actividad", "No activity yet"), tr("Aquí verás cada cambio y automatización del hogar.", "Every change and automation in your household will show up here.")) }
            entries.groupBy { Dates.dateOf(it.createdAt) }.forEach { (day, list) ->
                item { SectionTitle(Dates.showShort(day)) }
                items(list, key = { it.id }) { e ->
                    ListRow(e.summary, listOfNotNull(Dates.timeOf(e.createdAt).toString().take(5), T.ENTITY_LABELS[e.entityType], e.actorKey?.let(members::get)).joinToString(" · "),
                        dot = when (e.action) { "AUTOMATION" -> StatusColors.of("purple"); "DELETE" -> StatusColors.danger; "CREATE" -> StatusColors.success; else -> StatusColors.info })
                }
            }
        }
    }
}

// ───── Ajustes ─────
@Composable
fun SettingsScreen(vm: HomeViewModel) {
    val session by vm.session.collectAsStateWithLifecycle()
    val appearance by vm.c.appearance.settings.collectAsStateWithLifecycle(AppearanceSettings())
    val hidden by vm.c.dashboardPrefs.hidden.collectAsStateWithLifecycle()
    val household by vm.query("household", initial = null as Household?) { vm.c.households.household() }
    val pending by vm.query("sync_outbox", *com.homeos.homeos.data.db.Schema.SYNCED.map { it.first }.toTypedArray(), initial = 0L) {
        if (session?.cloud == true) vm.c.sync.pendingCount() else 0L
    }
    val syncError by vm.c.lastSyncError.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var rename by remember { mutableStateOf(false) }
    var confirmOut by remember { mutableStateOf(false) }
    val s = session ?: return

    ScreenScaffold(tr("Ajustes", "Settings"), onBack = vm.backAction) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 32.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item {
                HomeCard {
                    Text(s.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    Text(s.email, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(if (s.cloud) tr("Cuenta en la nube (Firebase)", "Cloud account (Firebase)") else tr("Cuenta local en este dispositivo", "Local account on this device"), color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelMedium)
                }
            }
            item { SectionTitle(tr("Hogar", "Household")) }
            item {
                ListRow(household?.name ?: tr("Mi hogar", "My home"), "${household?.currency ?: "COP"} · ${household?.timezone ?: "America/Bogota"}", onClick = { rename = true },
                    actions = { Icon(Icons.Filled.Edit, tr("Editar nombre del hogar", "Edit household name")) })
            }
            if (s.cloud) {
                item { SectionTitle(tr("Sincronización", "Sync")) }
                item {
                    HomeCard {
                        Text(if (pending == 0L) tr("Todo sincronizado", "All synced") else plural(pending, tr("cambio pendiente", "change"), tr("cambios pendientes", "changes")) + tr(" de subir", " waiting to upload"), fontWeight = FontWeight.SemiBold)
                        syncError?.let { Text(tr("Último error: $it", "Last error: $it"), color = StatusColors.danger, style = MaterialTheme.typography.bodySmall) }
                        Text(tr("Los cambios se guardan primero en el teléfono y se suben solos cuando hay conexión.", "Changes are saved on your phone first and upload automatically when you're online."), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        TextButton(onClick = { vm.syncNow() }, enabled = !vm.working) { Icon(Icons.Filled.Sync, null); Spacer(Modifier.width(6.dp)); Text(tr("Sincronizar ahora", "Sync now")) }
                    }
                }
            }
            item { SectionTitle(tr("Idioma", "Language")) }
            item { com.homeos.homeos.presentation.LanguagePicker(vm) }
            item { SectionTitle(tr("Moneda", "Currency")) }
            item {
                val current = household?.currency ?: "COP"
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    com.homeos.homeos.core.Money.SUPPORTED.forEach { code ->
                        FilterChip(
                            selected = current == code,
                            onClick = {
                                if (current != code) vm.run(tr("Moneda cambiada a $code.", "Currency changed to $code.")) {
                                    vm.c.households.setCurrency(code)
                                    if (s.cloud) runCatching { vm.c.sync.pushCurrency(code) }
                                }
                            },
                            label = { Text("$code · ${Money.example(code)}") },
                        )
                    }
                }
                Text(tr("Cambia cómo se muestran los valores; no convierte los montos ya registrados.", "Changes how amounts are displayed; existing amounts are not converted."),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 4.dp))
            }
            item { SectionTitle(tr("Tema", "Theme")) }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ThemeMode.entries.forEach { m -> FilterChip(selected = appearance.mode == m, onClick = { scope.launch { vm.c.appearance.setMode(m) } }, label = { Text(m.title) }) }
                }
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AccentTheme.entries.forEach { a ->
                        FilterChip(selected = appearance.accent == a, onClick = { scope.launch { vm.c.appearance.setAccent(a) } }, label = { Text(a.title) },
                            leadingIcon = { Surface(color = a.previewColor(), shape = RoundedCornerShape(50), modifier = Modifier.size(12.dp)) {} })
                    }
                }
            }
            item { SectionTitle(tr("Tarjetas del inicio", "Home cards")) }
            items(DashCard.entries) { card -> SwitchRow(card.title, card.name !in hidden, { vm.c.dashboardPrefs.toggle(card.name) }) }
            item { SectionTitle(tr("Notificaciones", "Notifications")) }
            item {
                Text(if (vm.c.notifier.canNotify()) tr("Activadas. Recibirás recordatorios y alertas.", "On. You'll get reminders and alerts.") else tr("Desactivadas. Actívalas en los ajustes de Android para recibir recordatorios.", "Off. Turn them on in Android settings to get reminders."),
                    color = if (vm.c.notifier.canNotify()) MaterialTheme.colorScheme.onSurfaceVariant else StatusColors.warning)
            }
            item {
                Spacer(Modifier.height(12.dp))
                OutlinedButton(onClick = { confirmOut = true }, modifier = Modifier.fillMaxWidth()) {
                    Icon(Icons.AutoMirrored.Filled.Logout, null); Spacer(Modifier.width(8.dp)); Text(tr("Cerrar sesión", "Sign out"))
                }
            }
        }
    }
    if (rename) {
        var name by remember { mutableStateOf(household?.name.orEmpty()) }
        FormDialog(tr("Nombre del hogar", "Household name"), { rename = false }, onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe un nombre.", "Enter a name.")
            vm.run(tr("Hogar actualizado.", "Household updated."), { rename = false }) {
                vm.c.households.rename(name)
                if (s.cloud) runCatching { vm.c.sync.pushHouseholdName(name.trim()) }
            }
            null
        }) { TextInput(name, { name = it }, tr("Nombre", "Name")) }
    }
    if (confirmOut) ConfirmDialog(tr("Cerrar sesión", "Sign out"), if (s.cloud && pending > 0) tr("Hay $pending cambios sin subir. Se subirán la próxima vez que inicies sesión en este teléfono.", "$pending changes haven't been uploaded yet. They'll upload the next time you sign in on this phone.") else tr("Tus datos quedan guardados.", "Your data stays saved."),
        tr("Cerrar sesión", "Sign out"), { confirmOut = false }) { vm.signOut() }
}

// ───── Registros genéricos (módulos v1 sin pantalla propia) ─────
/** Display label for a v1 record status; the stored value stays in Spanish. */
private fun legacyStatusLabel(s: String) = when (s) {
    "Activo" -> tr("Activo", "Active"); "Pendiente" -> tr("Pendiente", "Pending"); "Pausado" -> tr("Pausado", "Paused")
    "Completado" -> tr("Completado", "Completed"); "Archivado" -> tr("Archivado", "Archived"); else -> s
}

@Composable
fun LegacyModuleScreen(vm: HomeViewModel, module: HomeModule) {
    var records by remember { mutableStateOf<List<HomeRecord>>(emptyList()) }
    var editing by remember { mutableStateOf<HomeRecord?>(null) }
    var adding by remember { mutableStateOf(false) }
    var version by remember { mutableIntStateOf(0) }
    val user = vm.c.auth.legacyUser()
    LaunchedEffect(version) {
        vm.load({ if (user?.firebaseUid != null) vm.c.legacyCloud.records(user, module) else vm.c.database.records(user?.id ?: -1, module) }) { records = it }
    }
    fun save(r: HomeRecord) = vm.run(tr("Guardado.", "Saved."), { adding = false; editing = null; version++ }) {
        if (user?.firebaseUid != null) vm.c.legacyCloud.saveRecord(user, r) else vm.c.database.saveRecord(user!!.id, r)
    }
    ScreenScaffold(module.title, onBack = vm.backAction, subtitle = module.description, fab = { AddFab { adding = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (records.isEmpty()) item { EmptyState(Icons.Filled.Notes, tr("Aún no hay registros", "No records yet"), tr("Pulsa “Añadir” para crear el primero.", "Tap “Add” to create the first one.")) }
            items(records, key = { it.id }) { r ->
                ListRow(r.title, listOfNotNull(legacyStatusLabel(r.status), r.dueDate.ifBlank { null }, r.details.ifBlank { null }).joinToString(" · "),
                    trailing = r.amountMinor.takeIf { module.acceptsAmount && it > 0 }?.let(Money::format), onClick = { editing = r })
            }
        }
    }
    if (adding || editing != null) {
        val e = editing
        var title by remember(e?.id) { mutableStateOf(e?.title.orEmpty()) }
        var details by remember(e?.id) { mutableStateOf(e?.details.orEmpty()) }
        var amount by remember(e?.id) { mutableStateOf(Money.editable(e?.amountMinor?.takeIf { it > 0 })) }
        var status by remember(e?.id) { mutableStateOf(e?.status ?: "Activo") }
        var due by remember(e?.id) { mutableStateOf(Dates.parseInput(e?.dueDate.orEmpty())) }
        FormDialog(if (e == null) tr("Nuevo · ${module.title}", "New · ${module.title}") else tr("Editar", "Edit"), { adding = false; editing = null },
            onDelete = e?.let { rec -> {
                vm.run(tr("Eliminado.", "Deleted."), { editing = null; version++ }) {
                    if (user?.firebaseUid != null) vm.c.legacyCloud.deleteRecord(user, module, rec.id) else vm.c.database.deleteRecord(user!!.id, rec.id)
                }
            } },
            onSave = {
                if (title.isBlank()) return@FormDialog tr("Escribe un título.", "Enter a title.")
                val a = moneyOrNull(amount)
                if (amount.isNotBlank() && a == null) return@FormDialog tr("El valor no es válido.", "Invalid amount.")
                save(HomeRecord(e?.id ?: 0, module, title.trim(), details.trim(), a ?: 0, e?.kind ?: "expense", status, due?.toString().orEmpty()))
                null
            }) {
            TextInput(title, { title = it }, tr("Título", "Title"))
            if (module.acceptsAmount) MoneyInput(amount, { amount = it }, tr("Valor (opcional)", "Amount (optional)"))
            Dropdown(tr("Estado", "Status"), listOf("Activo", "Pendiente", "Pausado", "Completado", "Archivado").map { it to legacyStatusLabel(it) }, status, { status = it })
            TextInput(details, { details = it }, tr("Notas", "Notes"), singleLine = false, minLines = 2)
            DateInput(due, { due = it }, tr("Fecha (opcional)", "Date (optional)"))
        }
    }
}

