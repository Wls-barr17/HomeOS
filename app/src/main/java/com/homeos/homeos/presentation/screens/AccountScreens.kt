package com.homeos.homeos.presentation.screens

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
    ScreenScaffold("Reportes", onBack = vm.backAction, actions = {
        IconButton(onClick = {
            val r = report ?: return@IconButton
            vm.load({ vm.c.reports.toText(r, vm.c.households.household()?.name ?: "Mi hogar") }) { text ->
                val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_SUBJECT, "Reporte del hogar · ${Dates.showMonth(month)}")
                    .putExtra(Intent.EXTRA_TEXT, text)
                    .putExtra(Intent.EXTRA_EMAIL, arrayOf(session?.email.orEmpty()))
                context.startActivity(Intent.createChooser(send, "Enviar reporte"))
            }
        }) { Icon(Icons.Filled.Share, "Enviar reporte por correo") }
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
                        StatValue("Ingresos", money(r.summary.incomeMinor), StatusColors.success, Modifier.weight(1f))
                        StatValue("Gastos", money(r.summary.expenseMinor), StatusColors.danger, Modifier.weight(1f))
                    }
                    val diff = r.summary.expenseMinor - r.previous.expenseMinor
                    if (r.previous.expenseMinor > 0) Text(
                        (if (diff > 0) "Gastaste ${money(diff)} más" else "Gastaste ${money(-diff)} menos") + " que el mes anterior.",
                        style = MaterialTheme.typography.bodySmall, color = if (diff > 0) StatusColors.danger else StatusColors.success, modifier = Modifier.padding(top = 6.dp))
                }
            }
            if (r.byCategory.isNotEmpty()) {
                item { SectionTitle("Gastos por categoría") }
                val max = r.byCategory.maxOf { it.spentMinor }.coerceAtLeast(1)
                items(r.byCategory) { c ->
                    Column {
                        Row { Text(c.category?.name ?: "Sin categoría", Modifier.weight(1f)); Text(money(c.spentMinor), fontWeight = FontWeight.SemiBold) }
                        LinearProgressIndicator(progress = { c.spentMinor.toFloat() / max }, color = StatusColors.of(c.category?.color),
                            trackColor = MaterialTheme.colorScheme.surfaceVariant, modifier = Modifier.fillMaxWidth().height(8.dp).padding(top = 2.dp), drawStopIndicator = {})
                    }
                }
            }
            if (r.budgets.isNotEmpty()) {
                item { SectionTitle("Presupuesto frente a real") }
                items(r.budgets) { b -> ListRow(b.category?.name ?: "", "${money(b.spentMinor)} de ${money(b.budget.limitMinor)}", "${(b.ratio * 100).toInt()} %", StatusColors.ratio(b.ratio)) }
            }
            item { SectionTitle("Hogar") }
            item {
                HomeCard {
                    Row { StatValue("Compras cerradas", r.shoppingTrips.toString(), modifier = Modifier.weight(1f)); StatValue("Gastado en compras", money(r.shoppingSpentMinor), modifier = Modifier.weight(1f)) }
                    Spacer(Modifier.height(10.dp))
                    Row { StatValue("Tareas completadas", r.tasksCompleted.toString(), modifier = Modifier.weight(1f)); StatValue("Mantenimiento", money(r.repairsSpentMinor), modifier = Modifier.weight(1f)) }
                    Spacer(Modifier.height(10.dp))
                    Row { StatValue("Lavadas", r.laundryLoads.toString(), modifier = Modifier.weight(1f)); StatValue("Comidas preparadas", r.mealsCooked.toString(), modifier = Modifier.weight(1f)) }
                }
            }
            item {
                Text("El día 1 de cada mes recibirás un aviso con el reporte del mes anterior. Usa el botón Compartir para enviarlo por correo.",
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
    ScreenScaffold("Historial", onBack = vm.backAction) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 32.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (entries.isEmpty()) item { EmptyState(Icons.Filled.History, "Sin actividad", "Aquí verás cada cambio y automatización del hogar.") }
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

    ScreenScaffold("Ajustes", onBack = vm.backAction) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 32.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item {
                HomeCard {
                    Text(s.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    Text(s.email, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(if (s.cloud) "Cuenta en la nube (Firebase)" else "Cuenta local en este dispositivo", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelMedium)
                }
            }
            item { SectionTitle("Hogar") }
            item {
                ListRow(household?.name ?: "Mi hogar", "${household?.currency ?: "COP"} · ${household?.timezone ?: "America/Bogota"}", onClick = { rename = true },
                    actions = { Icon(Icons.Filled.Edit, "Editar nombre del hogar") })
            }
            if (s.cloud) {
                item { SectionTitle("Sincronización") }
                item {
                    HomeCard {
                        Text(if (pending == 0L) "Todo sincronizado" else plural(pending, "cambio pendiente", "cambios pendientes") + " de subir", fontWeight = FontWeight.SemiBold)
                        syncError?.let { Text("Último error: $it", color = StatusColors.danger, style = MaterialTheme.typography.bodySmall) }
                        Text("Los cambios se guardan primero en el teléfono y se suben solos cuando hay conexión.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        TextButton(onClick = { vm.syncNow() }, enabled = !vm.working) { Icon(Icons.Filled.Sync, null); Spacer(Modifier.width(6.dp)); Text("Sincronizar ahora") }
                    }
                }
            }
            item { SectionTitle("Moneda") }
            item {
                val current = household?.currency ?: "COP"
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    com.homeos.homeos.core.Money.SUPPORTED.forEach { code ->
                        FilterChip(
                            selected = current == code,
                            onClick = {
                                if (current != code) vm.run("Moneda cambiada a $code.") {
                                    vm.c.households.setCurrency(code)
                                    if (s.cloud) runCatching { vm.c.sync.pushCurrency(code) }
                                }
                            },
                            label = { Text("$code · ${Money.example(code)}") },
                        )
                    }
                }
                Text("Cambia cómo se muestran los valores; no convierte los montos ya registrados.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 4.dp))
            }
            item { SectionTitle("Tema") }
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
            item { SectionTitle("Tarjetas del inicio") }
            items(DashCard.entries) { card -> SwitchRow(card.title, card.name !in hidden, { vm.c.dashboardPrefs.toggle(card.name) }) }
            item { SectionTitle("Notificaciones") }
            item {
                Text(if (vm.c.notifier.canNotify()) "Activadas. Recibirás recordatorios y alertas." else "Desactivadas. Actívalas en los ajustes de Android para recibir recordatorios.",
                    color = if (vm.c.notifier.canNotify()) MaterialTheme.colorScheme.onSurfaceVariant else StatusColors.warning)
            }
            item {
                Spacer(Modifier.height(12.dp))
                OutlinedButton(onClick = { confirmOut = true }, modifier = Modifier.fillMaxWidth()) {
                    Icon(Icons.AutoMirrored.Filled.Logout, null); Spacer(Modifier.width(8.dp)); Text("Cerrar sesión")
                }
            }
        }
    }
    if (rename) {
        var name by remember { mutableStateOf(household?.name.orEmpty()) }
        FormDialog("Nombre del hogar", { rename = false }, onSave = {
            if (name.isBlank()) return@FormDialog "Escribe un nombre."
            vm.run("Hogar actualizado.", { rename = false }) {
                vm.c.households.rename(name)
                if (s.cloud) runCatching { vm.c.sync.pushHouseholdName(name.trim()) }
            }
            null
        }) { TextInput(name, { name = it }, "Nombre") }
    }
    if (confirmOut) ConfirmDialog("Cerrar sesión", if (s.cloud && pending > 0) "Hay $pending cambios sin subir. Se subirán la próxima vez que inicies sesión en este teléfono." else "Tus datos quedan guardados.",
        "Cerrar sesión", { confirmOut = false }) { vm.signOut() }
}

// ───── Registros genéricos (módulos v1 sin pantalla propia) ─────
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
    fun save(r: HomeRecord) = vm.run("Guardado.", { adding = false; editing = null; version++ }) {
        if (user?.firebaseUid != null) vm.c.legacyCloud.saveRecord(user, r) else vm.c.database.saveRecord(user!!.id, r)
    }
    ScreenScaffold(module.title, onBack = vm.backAction, subtitle = module.description, fab = { AddFab { adding = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (records.isEmpty()) item { EmptyState(Icons.Filled.Notes, "Aún no hay registros", "Pulsa “Añadir” para crear el primero.") }
            items(records, key = { it.id }) { r ->
                ListRow(r.title, listOfNotNull(r.status, r.dueDate.ifBlank { null }, r.details.ifBlank { null }).joinToString(" · "),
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
        FormDialog(if (e == null) "Nuevo · ${module.title}" else "Editar", { adding = false; editing = null },
            onDelete = e?.let { rec -> {
                vm.run("Eliminado.", { editing = null; version++ }) {
                    if (user?.firebaseUid != null) vm.c.legacyCloud.deleteRecord(user, module, rec.id) else vm.c.database.deleteRecord(user!!.id, rec.id)
                }
            } },
            onSave = {
                if (title.isBlank()) return@FormDialog "Escribe un título."
                val a = moneyOrNull(amount)
                if (amount.isNotBlank() && a == null) return@FormDialog "El valor no es válido."
                save(HomeRecord(e?.id ?: 0, module, title.trim(), details.trim(), a ?: 0, e?.kind ?: "expense", status, due?.toString().orEmpty()))
                null
            }) {
            TextInput(title, { title = it }, "Título")
            if (module.acceptsAmount) MoneyInput(amount, { amount = it }, "Valor (opcional)")
            Dropdown("Estado", listOf("Activo", "Pendiente", "Pausado", "Completado", "Archivado").map { it to it }, status, { status = it })
            TextInput(details, { details = it }, "Notas", singleLine = false, minLines = 2)
            DateInput(due, { due = it }, "Fecha (opcional)")
        }
    }
}

