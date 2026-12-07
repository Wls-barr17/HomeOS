package com.homeos.homeos.presentation.screens

import com.homeos.homeos.core.tr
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
        if (!granted) vm.say(tr("Sin permiso de notificaciones no recibirás recordatorios. Puedes activarlo en Ajustes de Android.", "Without notification permission you won't get reminders. You can turn it on in Android settings."))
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

    ScreenScaffold(tr("Tareas", "Tasks"), onBack = vm.backAction, fab = { AddFab(tr("Tarea", "Task")) { adding = true } }) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            Tabs(listOf(tr("Pendientes (${open.size})", "To do (${open.size})"), tr("Completadas", "Done")), tab) { tab = it }
            LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (tab == 0) {
                    if (open.isEmpty()) item { EmptyState(Icons.Filled.TaskAlt, tr("Todo al día", "All caught up"), tr("Crea tareas del hogar con prioridad, fecha y repetición.", "Create household tasks with priority, due date and repeat.")) }
                    val groups = open.groupBy { task ->
                        val d = Dates.parseIso(task.dueOn)
                        when { d == null -> NO_DATE; d.isBefore(today) -> OVERDUE; d == today -> TODAY; !d.isAfter(today.plusDays(7)) -> THIS_WEEK; else -> LATER }
                    }
                    listOf(OVERDUE, TODAY, THIS_WEEK, LATER, NO_DATE).forEach { g ->
                        groups[g]?.let { list ->
                            item { SectionTitle(taskGroupLabel(g)) }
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

// Due-date groups: stable keys, localized only when shown.
private const val OVERDUE = "overdue"
private const val TODAY = "today"
private const val THIS_WEEK = "week"
private const val LATER = "later"
private const val NO_DATE = "none"

private fun taskGroupLabel(g: String) = when (g) {
    OVERDUE -> tr("Atrasadas", "Overdue"); TODAY -> tr("Hoy", "Today"); THIS_WEEK -> tr("Esta semana", "This week")
    LATER -> tr("Más adelante", "Later"); else -> tr("Sin fecha", "No date")
}

@Composable
private fun TaskRow(vm: HomeViewModel, task: HomeTask, onClick: () -> Unit) {
    val closed = task.status == TaskStatus.DONE || task.status == TaskStatus.CANCELLED
    val overdue = !closed && Dates.parseIso(task.dueOn)?.isBefore(Dates.today()) == true
    Card(onClick = onClick, colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Row(Modifier.padding(horizontal = 6.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = closed, onCheckedChange = { checked ->
                vm.run(null) {
                    if (checked) { val next = vm.c.tasks.complete(task.id); next?.let { vm.say(tr("Hecha. Próxima: ${Dates.showIso(it.dueOn)}", "Done. Next: ${Dates.showIso(it.dueOn)}")) } } else vm.c.tasks.reopen(task.id)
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
                Priority.URGENT -> Pill(tr("Urgente", "Urgent"), StatusColors.danger)
                Priority.HIGH -> Pill(tr("Alta", "High"), StatusColors.warning)
                else -> {}
            }
            if (task.recurrenceRule != null) Icon(Icons.Filled.Repeat, tr("Recurrente", "Repeats"), Modifier.padding(horizontal = 6.dp).size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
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
    FormDialog(if (existing == null) tr("Nueva tarea", "New task") else tr("Editar tarea", "Edit task"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Tarea eliminada.", "Task deleted."), onDismiss) { vm.c.tasks.delete(it.id) } } },
        onSave = {
            if (title.isBlank()) return@FormDialog tr("Escribe el título.", "Enter a title.")
            if (time.isNotBlank() && Dates.parseTime(time) == null) return@FormDialog tr("La hora debe tener el formato HH:MM (por ejemplo 18:30).", "Time must be in HH:MM format (for example 18:30).")
            if (rule != null && due == null) return@FormDialog tr("Una tarea recurrente necesita fecha.", "A repeating task needs a due date.")
            val task = (existing ?: HomeTask(householdId = vm.c.store.hid, title = title)).copy(
                title = title.trim(), description = description.ifBlank { null }, area = area.ifBlank { null }, priority = priority,
                status = status, dueOn = due?.toString(), dueTime = Dates.parseTime(time)?.toString(), recurrenceRule = pin(rule, due))
            vm.run(tr("Tarea guardada.", "Task saved."), onDismiss) {
                if (status == TaskStatus.DONE && existing?.status != TaskStatus.DONE) { vm.c.tasks.save(task.copy(status = TaskStatus.TODO), remind); vm.c.tasks.complete(task.id) }
                else vm.c.tasks.save(task, remind)
            }
            null
        }) {
        TextInput(title, { title = it }, tr("Título", "Title"))
        TextInput(description, { description = it }, tr("Descripción (opcional)", "Description (optional)"), singleLine = false, minLines = 2)
        TextInput(area, { area = it }, tr("Área o ambiente (Cocina, Baño…)", "Area or room (Kitchen, Bathroom…)"))
        Dropdown(tr("Prioridad", "Priority"), Priority.entries.map { it to it.label }, priority, { priority = it })
        if (existing != null) Dropdown(tr("Estado", "Status"), TaskStatus.entries.map { it to it.label }, status, { status = it })
        DateInput(due, { due = it }, tr("Fecha límite", "Due date"))
        TimeInput(time, { time = it })
        RecurrenceInput(rule, { rule = it }, due)
        SwitchRow(tr("Recordarme", "Remind me"), remind, { remind = it }, tr("Notificación el día de la tarea (a la hora indicada o a las 9:00)", "Notification on the due date (at the set time or 9:00)"))
    }
}

@Composable
fun RemindersScreen(vm: HomeViewModel) {
    RequestNotificationPermission(vm)
    val all by vm.query("reminder", initial = emptyList<Reminder>()) { vm.c.reminders.all() }
    var editing by remember { mutableStateOf<Reminder?>(null) }
    var adding by remember { mutableStateOf(false) }
    ScreenScaffold(tr("Recordatorios", "Reminders"), onBack = vm.backAction, fab = { AddFab(tr("Recordatorio", "Reminder")) { adding = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (!vm.c.notifier.canNotify()) item { HomeCard { Text(tr("Las notificaciones están desactivadas para la app. Actívalas en Ajustes de Android para recibir recordatorios.", "Notifications are off for this app. Turn them on in Android settings to get reminders."), color = StatusColors.warning) } }
            if (all.isEmpty()) item { EmptyState(Icons.Filled.NotificationsActive, tr("Sin recordatorios", "No reminders"), tr("Crea avisos sueltos o rutinas. Las facturas, tareas, residuos y mantenimientos crean los suyos automáticamente.", "Create one-off or recurring reminders. Bills, tasks, waste pickup and maintenance create their own automatically.")) }
            val (active, inactive) = all.partition { it.active }
            if (active.isNotEmpty()) item { SectionTitle(tr("Activos", "Active")) }
            items(active, key = { it.id }) { r -> ReminderRow(r) { editing = r } }
            if (inactive.isNotEmpty()) item { SectionTitle(tr("Pasados o pausados", "Past or paused")) }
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
    SourceType.BILL -> tr("Factura", "Bill"); SourceType.TASK -> tr("Tarea", "Task"); SourceType.INVENTORY -> tr("Inventario", "Inventory"); SourceType.WASTE -> tr("Residuos", "Waste")
    SourceType.MAINTENANCE -> tr("Mantenimiento", "Maintenance"); SourceType.LAUNDRY -> tr("Lavandería", "Laundry"); SourceType.EVENT -> tr("Evento", "Event"); SourceType.REPAIR -> tr("Reparación", "Repair"); SourceType.MEAL -> tr("Comida", "Meal")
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
    FormDialog(if (existing == null) tr("Nuevo recordatorio", "New reminder") else tr("Recordatorio", "Reminder"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Recordatorio eliminado.", "Reminder deleted."), onDismiss) { vm.c.reminders.delete(it.id) } } },
        onSave = {
            if (title.isBlank()) return@FormDialog tr("Escribe el título.", "Enter a title.")
            val t = Dates.parseTime(time) ?: return@FormDialog tr("La hora debe tener el formato HH:MM.", "Time must be in HH:MM format.")
            val r = (existing ?: Reminder(householdId = vm.c.store.hid, title = title, remindAt = 0)).copy(
                title = title.trim(), body = body.ifBlank { null }, remindAt = Dates.toMs(date, t), recurrenceRule = pin(rule, date), active = active)
            vm.run(tr("Recordatorio guardado.", "Reminder saved."), onDismiss) { vm.c.reminders.save(r) }
            null
        }) {
        if (derived) Text(tr("Creado automáticamente desde ${sourceLabel(existing!!.sourceType!!).lowercase()}. Si cambias la fuente, este aviso se actualizará.", "Created automatically from a ${sourceLabel(existing!!.sourceType!!).lowercase()}. If you change the source, this reminder updates too."),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        TextInput(title, { title = it }, tr("Título", "Title"))
        TextInput(body, { body = it }, tr("Detalle (opcional)", "Details (optional)"))
        DateInput(date, { date = it ?: date }, tr("Fecha", "Date"), clearable = false)
        TimeInput(time, { time = it }, tr("Hora (HH:MM)", "Time (HH:MM)"))
        RecurrenceInput(rule, { rule = it }, date)
        SwitchRow(tr("Activo", "Active"), active, { active = it })
    }
}

