package com.homeos.homeos.presentation.screens

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Recurrence
import com.homeos.homeos.domain.*
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.components.*
import com.homeos.homeos.presentation.query

/** Asks for POST_NOTIFICATIONS (Android 13+) the first time a screen that schedules reminders is shown. */
@Composable
fun RequestNotificationPermission(vm: HomeViewModel) {
    if (Build.VERSION.SDK_INT < 33 || vm.c.notifier.canNotify()) return
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (!granted) vm.say("Sin permiso de notificaciones no recibirás recordatorios. Puedes activarlo en Ajustes de Android.")
    }
    LaunchedEffect(Unit) { launcher.launch(Manifest.permission.POST_NOTIFICATIONS) }
}

@Composable
fun TasksScreen(vm: HomeViewModel) {
    val t = vm.c.tasks
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val open by vm.query("task", initial = emptyList<HomeTask>()) { t.open() }
    val done by vm.query("task", initial = emptyList<HomeTask>()) { t.done() }
    var editing by remember { mutableStateOf<HomeTask?>(null) }
    var adding by remember { mutableStateOf(false) }
    val today = Dates.today()

    ScreenScaffold("Tareas", onBack = vm.backAction, fab = { AddFab("Tarea") { adding = true } }) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            Tabs(listOf("Pendientes (${open.size})", "Completadas"), tab) { tab = it }
            LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (tab == 0) {
                    if (open.isEmpty()) item { EmptyState(Icons.Filled.TaskAlt, "Todo al día", "Crea tareas del hogar con prioridad, fecha y repetición.") }
                    val groups = open.groupBy { task ->
                        val d = Dates.parseIso(task.dueOn)
                        when { d == null -> "Sin fecha"; d.isBefore(today) -> "Atrasadas"; d == today -> "Hoy"; !d.isAfter(today.plusDays(7)) -> "Esta semana"; else -> "Más adelante" }
                    }
                    listOf("Atrasadas", "Hoy", "Esta semana", "Más adelante", "Sin fecha").forEach { g ->
                        groups[g]?.let { list ->
                            item { SectionTitle(g) }
                            items(list, key = { it.id }) { task -> TaskRow(vm, task) { editing = task } }
                        }
                    }
                } else {
                    items(done, key = { it.id }) { task -> TaskRow(vm, task) { editing = task } }
                }
            }
        }
    }
    if (adding) TaskDialog(vm, null) { adding = false }
    editing?.let { TaskDialog(vm, it) { editing = null } }
}

@Composable
private fun TaskRow(vm: HomeViewModel, task: HomeTask, onClick: () -> Unit) {
    val closed = task.status == TaskStatus.DONE || task.status == TaskStatus.CANCELLED
    val overdue = !closed && Dates.parseIso(task.dueOn)?.isBefore(Dates.today()) == true
    Card(onClick = onClick, colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Row(Modifier.padding(horizontal = 6.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = closed, onCheckedChange = { checked ->
                vm.run(null) {
                    if (checked) { val next = vm.c.tasks.complete(task.id); next?.let { vm.say("Hecha. Próxima: ${Dates.showIso(it.dueOn)}") } } else vm.c.tasks.reopen(task.id)
                }
            })
            Column(Modifier.weight(1f).padding(vertical = 6.dp)) {
                Text(task.title, style = MaterialTheme.typography.titleSmall, textDecoration = if (closed) TextDecoration.LineThrough else null)
                val detail = listOfNotNull(
                    task.dueOn?.let { Dates.showIso(it) + (task.dueTime?.let { t -> " $t" } ?: "") },
                    task.area, task.status.takeIf { it == TaskStatus.IN_PROGRESS }?.label,
                    task.recurrenceRule?.let { Recurrence.describe(it) },
                ).joinToString(" · ")
                if (detail.isNotBlank()) Text(detail, style = MaterialTheme.typography.bodySmall, color = if (overdue) StatusColors.danger else MaterialTheme.colorScheme.onSurfaceVariant)
            }
            when (task.priority) {
                Priority.URGENT -> Pill("Urgente", StatusColors.danger)
                Priority.HIGH -> Pill("Alta", StatusColors.warning)
                else -> {}
            }
            if (task.recurrenceRule != null) Icon(Icons.Filled.Repeat, "Recurrente", Modifier.padding(horizontal = 6.dp).size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
fun TaskDialog(vm: HomeViewModel, existing: HomeTask?, onDismiss: () -> Unit) {
    RequestNotificationPermission(vm)
    var title by remember { mutableStateOf(existing?.title.orEmpty()) }
    var description by remember { mutableStateOf(existing?.description.orEmpty()) }
    var area by remember { mutableStateOf(existing?.area.orEmpty()) }
    var priority by remember { mutableStateOf(existing?.priority ?: Priority.NORMAL) }
    var status by remember { mutableStateOf(existing?.status ?: TaskStatus.TODO) }
    var due by remember { mutableStateOf(Dates.parseIso(existing?.dueOn) ?: if (existing == null) Dates.today() else null) }
    var time by remember { mutableStateOf(existing?.dueTime.orEmpty()) }
    var rule by remember { mutableStateOf(existing?.recurrenceRule) }
    var remind by remember { mutableStateOf(false) }
    LaunchedEffect(existing?.id) { existing?.let { e -> vm.load({ vm.c.tasks.hasReminder(e.id) }) { remind = it } } }
    FormDialog(if (existing == null) "Nueva tarea" else "Editar tarea", onDismiss,
        onDelete = existing?.let { { vm.run("Tarea eliminada.", onDismiss) { vm.c.tasks.delete(it.id) } } },
        onSave = {
            if (title.isBlank()) return@FormDialog "Escribe el título."
            if (time.isNotBlank() && Dates.parseTime(time) == null) return@FormDialog "La hora debe tener el formato HH:MM (por ejemplo 18:30)."
            if (rule != null && due == null) return@FormDialog "Una tarea recurrente necesita fecha."
            val task = (existing ?: HomeTask(householdId = vm.c.store.hid, title = title)).copy(
                title = title.trim(), description = description.ifBlank { null }, area = area.ifBlank { null }, priority = priority,
                status = status, dueOn = due?.toString(), dueTime = Dates.parseTime(time)?.toString(), recurrenceRule = pin(rule, due))
            vm.run("Tarea guardada.", onDismiss) {
                if (status == TaskStatus.DONE && existing?.status != TaskStatus.DONE) { vm.c.tasks.save(task.copy(status = TaskStatus.TODO), remind); vm.c.tasks.complete(task.id) }
                else vm.c.tasks.save(task, remind)
            }
            null
        }) {
        TextInput(title, { title = it }, "Título")
        TextInput(description, { description = it }, "Descripción (opcional)", singleLine = false, minLines = 2)
        TextInput(area, { area = it }, "Área o ambiente (Cocina, Baño…)")
        Dropdown("Prioridad", Priority.entries.map { it to it.label }, priority, { priority = it })
        if (existing != null) Dropdown("Estado", TaskStatus.entries.map { it to it.label }, status, { status = it })
        DateInput(due, { due = it }, "Fecha límite")
        TimeInput(time, { time = it })
        RecurrenceInput(rule, { rule = it }, due)
        SwitchRow("Recordarme", remind, { remind = it }, "Notificación el día de la tarea (a la hora indicada o a las 9:00)")
    }
}

@Composable
fun RemindersScreen(vm: HomeViewModel) {
    RequestNotificationPermission(vm)
    val all by vm.query("reminder", initial = emptyList<Reminder>()) { vm.c.reminders.all() }
    var editing by remember { mutableStateOf<Reminder?>(null) }
    var adding by remember { mutableStateOf(false) }
    ScreenScaffold("Recordatorios", onBack = vm.backAction, fab = { AddFab("Recordatorio") { adding = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (!vm.c.notifier.canNotify()) item { HomeCard { Text("Las notificaciones están desactivadas para la app. Actívalas en Ajustes de Android para recibir recordatorios.", color = StatusColors.warning) } }
            if (all.isEmpty()) item { EmptyState(Icons.Filled.NotificationsActive, "Sin recordatorios", "Crea avisos sueltos o rutinas. Las facturas, tareas, residuos y mantenimientos crean los suyos automáticamente.") }
            val (active, inactive) = all.partition { it.active }
            if (active.isNotEmpty()) item { SectionTitle("Activos") }
            items(active, key = { it.id }) { r -> ReminderRow(r) { editing = r } }
            if (inactive.isNotEmpty()) item { SectionTitle("Pasados o pausados") }
            items(inactive, key = { it.id }) { r -> ReminderRow(r) { editing = r } }
        }
    }
    if (adding) ReminderDialog(vm, null) { adding = false }
    editing?.let { ReminderDialog(vm, it) { editing = null } }
}

@Composable
private fun ReminderRow(r: Reminder, onClick: () -> Unit) {
    ListRow(
        r.title,
        listOfNotNull(Dates.showDateTime(r.remindAt), r.recurrenceRule?.let { Recurrence.describe(it) }, r.sourceType?.let { sourceLabel(it) }, r.body).joinToString(" · "),
        dot = if (r.active) StatusColors.of(if (r.sourceType == null) "pink" else "blue") else StatusColors.muted, muted = !r.active, onClick = onClick,
    )
}

fun sourceLabel(s: SourceType) = when (s) {
    SourceType.BILL -> "Factura"; SourceType.TASK -> "Tarea"; SourceType.INVENTORY -> "Inventario"; SourceType.WASTE -> "Residuos"
    SourceType.MAINTENANCE -> "Mantenimiento"; SourceType.LAUNDRY -> "Lavandería"; SourceType.EVENT -> "Evento"; SourceType.REPAIR -> "Reparación"; SourceType.MEAL -> "Comida"
}

@Composable
private fun ReminderDialog(vm: HomeViewModel, existing: Reminder?, onDismiss: () -> Unit) {
    val derived = existing?.sourceType != null
    var title by remember { mutableStateOf(existing?.title.orEmpty()) }
    var body by remember { mutableStateOf(existing?.body.orEmpty()) }
    var date by remember { mutableStateOf(existing?.let { Dates.dateOf(it.remindAt) } ?: Dates.today()) }
    var time by remember { mutableStateOf(existing?.let { Dates.timeOf(it.remindAt).toString().take(5) } ?: "09:00") }
    var rule by remember { mutableStateOf(existing?.recurrenceRule) }
    var active by remember { mutableStateOf(existing?.active ?: true) }
    FormDialog(if (existing == null) "Nuevo recordatorio" else "Recordatorio", onDismiss,
        onDelete = existing?.let { { vm.run("Recordatorio eliminado.", onDismiss) { vm.c.reminders.delete(it.id) } } },
        onSave = {
            if (title.isBlank()) return@FormDialog "Escribe el título."
            val t = Dates.parseTime(time) ?: return@FormDialog "La hora debe tener el formato HH:MM."
            val r = (existing ?: Reminder(householdId = vm.c.store.hid, title = title, remindAt = 0)).copy(
                title = title.trim(), body = body.ifBlank { null }, remindAt = Dates.toMs(date, t), recurrenceRule = pin(rule, date), active = active)
            vm.run("Recordatorio guardado.", onDismiss) { vm.c.reminders.save(r) }
            null
        }) {
        if (derived) Text("Creado automáticamente desde ${sourceLabel(existing!!.sourceType!!).lowercase()}. Si cambias la fuente, este aviso se actualizará.",
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        TextInput(title, { title = it }, "Título")
        TextInput(body, { body = it }, "Detalle (opcional)")
        DateInput(date, { date = it ?: date }, "Fecha", clearable = false)
        TimeInput(time, { time = it }, "Hora (HH:MM)")
        RecurrenceInput(rule, { rule = it }, date)
        SwitchRow("Activo", active, { active = it })
    }
}

