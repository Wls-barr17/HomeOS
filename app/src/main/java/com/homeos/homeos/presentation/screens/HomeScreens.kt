package com.homeos.homeos.presentation.screens

import com.homeos.homeos.core.tr
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Money
import com.homeos.homeos.core.Recurrence
import com.homeos.homeos.data.service.AgendaItem
import com.homeos.homeos.domain.*
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.components.*
import com.homeos.homeos.presentation.query
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth

// ───── Calendario ─────
@Composable
fun CalendarScreen(vm: HomeViewModel) {
    val cal = vm.c.calendar
    var month by remember { mutableStateOf(YearMonth.now(Dates.zone)) }
    var selected by remember { mutableStateOf(Dates.today()) }
    var newEvent by remember { mutableStateOf(false) }
    var editEvent by remember { mutableStateOf<CalendarEvent?>(null) }
    val agenda by vm.query(*cal.tables, keys = arrayOf(month), initial = emptyList<AgendaItem>()) { cal.agenda(month.atDay(1), month.atEndOfMonth()) }
    val byDay = agenda.groupBy { it.date }

    ScreenScaffold(tr("Calendario", "Calendar"), onBack = vm.backAction, fab = { AddFab(tr("Evento", "Event")) { newEvent = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(12.dp, 0.dp, 12.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            item { MonthSelector(month) { month = it; selected = if (YearMonth.from(Dates.today()) == it) Dates.today() else it.atDay(1) } }
            item {
                Row(Modifier.fillMaxWidth()) {
                    Dates.weekdayInitials.forEach { Text(it, Modifier.weight(1f), textAlign = TextAlign.Center, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                }
            }
            item {
                val first = month.atDay(1)
                val offset = first.dayOfWeek.value - 1
                val cells = (0 until offset).map<Int, LocalDate?> { null } + (1..month.lengthOfMonth()).map { month.atDay(it) }
                Column {
                    cells.chunked(7).forEach { week ->
                        Row(Modifier.fillMaxWidth()) {
                            week.forEach { day ->
                                Box(Modifier.weight(1f).aspectRatio(1f).padding(2.dp)
                                    .background(if (day == selected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surface, RoundedCornerShape(10.dp))
                                    .then(if (day != null) Modifier.clickable { selected = day } else Modifier), contentAlignment = Alignment.Center) {
                                    if (day != null) Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                        Text(day.dayOfMonth.toString(), fontWeight = if (day == Dates.today()) FontWeight.Bold else FontWeight.Normal,
                                            color = if (day == Dates.today()) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface)
                                        Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                                            byDay[day].orEmpty().map { it.kind }.distinct().take(4).forEach { k -> Box(Modifier.size(5.dp).background(agendaColor(k), CircleShape)) }
                                        }
                                    }
                                }
                            }
                            repeat(7 - week.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                }
            }
            item { SectionTitle(Dates.showShort(selected)) }
            val items = byDay[selected].orEmpty()
            if (items.isEmpty()) item { Text(tr("Nada programado este día.", "Nothing scheduled for this day."), color = MaterialTheme.colorScheme.onSurfaceVariant) }
            items(items) { a ->
                ListRow(a.title, listOfNotNull(a.kind.label, a.detail).joinToString(" · "), dot = agendaColor(a.kind), onClick = if (a.kind == com.homeos.homeos.data.service.AgendaKind.EVENT) {
                    { vm.load({ vm.c.home.events().firstOrNull { it.id == a.refId } }) { editEvent = it } }
                } else null)
            }
        }
    }
    if (newEvent) EventDialog(vm, null, selected) { newEvent = false }
    editEvent?.let { EventDialog(vm, it, selected) { editEvent = null } }
}

@Composable
private fun EventDialog(vm: HomeViewModel, existing: CalendarEvent?, day: LocalDate, onDismiss: () -> Unit) {
    RequestNotificationPermission(vm)
    var title by remember { mutableStateOf(existing?.title.orEmpty()) }
    var location by remember { mutableStateOf(existing?.location.orEmpty()) }
    var description by remember { mutableStateOf(existing?.description.orEmpty()) }
    var date by remember { mutableStateOf(existing?.let { Dates.dateOf(it.startsAt) } ?: day) }
    var time by remember { mutableStateOf(existing?.let { Dates.timeOf(it.startsAt).toString().take(5) } ?: "") }
    var rule by remember { mutableStateOf(existing?.recurrenceRule) }
    var remind by remember { mutableStateOf(existing == null) }
    FormDialog(if (existing == null) tr("Nuevo evento", "New event") else tr("Editar evento", "Edit event"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Evento eliminado.", "Event deleted."), onDismiss) { vm.c.home.deleteEvent(it.id) } } },
        onSave = {
            if (title.isBlank()) return@FormDialog tr("Escribe el título.", "Enter a title.")
            val t = if (time.isBlank()) null else Dates.parseTime(time) ?: return@FormDialog tr("La hora debe tener el formato HH:MM.", "Time must be in HH:MM format.")
            val e = (existing ?: CalendarEvent(householdId = vm.c.store.hid, title = title, startsAt = 0)).copy(title = title.trim(), location = location.ifBlank { null },
                description = description.ifBlank { null }, startsAt = Dates.toMs(date, t ?: java.time.LocalTime.of(9, 0)), allDay = t == null, recurrenceRule = pin(rule, date))
            vm.run(tr("Evento guardado.", "Event saved."), onDismiss) { vm.c.home.saveEvent(e, if (remind) (if (t == null) 0 else 60) else null) }
            null
        }) {
        TextInput(title, { title = it }, tr("Título", "Title"))
        DateInput(date, { date = it ?: date }, tr("Fecha", "Date"), clearable = false)
        TimeInput(time, { time = it }, tr("Hora (vacío = todo el día)", "Time (empty = all day)"))
        TextInput(location, { location = it }, tr("Lugar (opcional)", "Location (optional)"))
        TextInput(description, { description = it }, tr("Notas (opcional)", "Notes (optional)"))
        RecurrenceInput(rule, { rule = it }, date)
        SwitchRow(tr("Recordarme", "Remind me"), remind, { remind = it }, tr("Una hora antes (o a las 9:00 si es todo el día)", "One hour before (or at 9:00 if all day)"))
    }
}

// ───── Lavandería ─────
@Composable
fun LaundryScreen(vm: HomeViewModel) {
    RequestNotificationPermission(vm)
    val loads by vm.query("laundry_load", initial = emptyList<LaundryLoad>()) { vm.c.home.loads() }
    var editing by remember { mutableStateOf<LaundryLoad?>(null) }
    var adding by remember { mutableStateOf(false) }
    ScreenScaffold(tr("Lavandería", "Laundry"), onBack = vm.backAction, fab = { AddFab(tr("Lavada", "Load")) { adding = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            val active = loads.filter { it.status != LaundryStatus.DONE }
            val monthCount = loads.count { Dates.month(Dates.dateOf(it.startedAt)) == Dates.month() }
            item {
                HomeCard(highlight = true) {
                    Row {
                        StatValue(tr("En curso", "In progress"), active.size.toString(), modifier = Modifier.weight(1f))
                        StatValue(tr("Este mes", "This month"), monthCount.toString(), modifier = Modifier.weight(1f))
                        StatValue(tr("Gasto del mes", "Spent this month"), money(loads.filter { Dates.month(Dates.dateOf(it.startedAt)) == Dates.month() }.sumOf { it.costMinor ?: 0 }), modifier = Modifier.weight(1f))
                    }
                }
            }
            if (loads.isEmpty()) item { EmptyState(Icons.Filled.LocalLaundryService, tr("Sin lavadas registradas", "No loads logged yet"), tr("Registra cada lavada con su tipo de ropa y ciclo. Si indicas la duración, te avisamos cuando termine.", "Log each load with its clothing type and cycle. Add the duration and we'll let you know when it's done.")) }
            items(loads, key = { it.id }) { l ->
                ListRow(
                    "${l.clothingType.label}${l.cycle?.let { " · $it" } ?: ""}",
                    listOfNotNull(Dates.showDateTime(l.startedAt), l.temperatureC?.let { "$it °C" }, l.cycleMinutes?.let { "$it min" }, l.notes).joinToString(" · "),
                    trailing = l.status.label,
                    trailingColor = when (l.status) { LaundryStatus.WASHING -> StatusColors.info; LaundryStatus.DRYING -> StatusColors.warning; LaundryStatus.DONE -> StatusColors.success },
                    onClick = { editing = l },
                    actions = { if (l.status != LaundryStatus.DONE) TextButton(onClick = { vm.run(null) { vm.c.home.advanceLoad(l) } }) { Text(if (l.status == LaundryStatus.WASHING) tr("A secar", "To dryer") else tr("Lista", "Done")) } },
                )
            }
        }
    }
    if (adding) LaundryDialog(vm, null) { adding = false }
    editing?.let { LaundryDialog(vm, it) { editing = null } }
}

@Composable
private fun LaundryDialog(vm: HomeViewModel, existing: LaundryLoad?, onDismiss: () -> Unit) {
    var type by remember { mutableStateOf(existing?.clothingType ?: ClothingType.MIXED) }
    var cycle by remember { mutableStateOf(existing?.cycle.orEmpty()) }
    var temp by remember { mutableStateOf(existing?.temperatureC?.toString().orEmpty()) }
    var minutes by remember { mutableStateOf(existing?.cycleMinutes?.toString() ?: "60") }
    var cost by remember { mutableStateOf(Money.editable(existing?.costMinor)) }
    var notes by remember { mutableStateOf(existing?.notes.orEmpty()) }
    var status by remember { mutableStateOf(existing?.status ?: LaundryStatus.WASHING) }
    FormDialog(if (existing == null) tr("Nueva lavada", "New load") else tr("Editar lavada", "Edit load"), onDismiss,
        onDelete = existing?.let { { vm.run(null, onDismiss) { vm.c.home.deleteLoad(it.id) } } },
        onSave = {
            val c = moneyOrNull(cost)
            if (cost.isNotBlank() && c == null) return@FormDialog tr("El costo no es válido.", "The cost isn't valid.")
            val l = (existing ?: LaundryLoad(householdId = vm.c.store.hid, startedAt = Dates.nowMs(), clothingType = type)).copy(
                clothingType = type, cycle = cycle.ifBlank { null }, temperatureC = temp.toIntOrNull(), cycleMinutes = minutes.toIntOrNull(),
                costMinor = c, notes = notes.ifBlank { null }, status = status, finishedAt = if (status == LaundryStatus.DONE) existing?.finishedAt ?: Dates.nowMs() else null)
            vm.run(tr("Lavada guardada.", "Load saved."), onDismiss) { vm.c.home.saveLoad(l) }
            null
        }) {
        Dropdown(tr("Tipo de ropa", "Clothing type"), ClothingType.entries.map { it to it.label }, type, { type = it })
        TextInput(cycle, { cycle = it }, tr("Ciclo (Normal, Delicado, Rápido…)", "Cycle (Normal, Delicate, Quick…)"))
        NumberInput(temp, { temp = it }, tr("Temperatura °C (opcional)", "Temperature °C (optional)"))
        NumberInput(minutes, { minutes = it }, tr("Duración del ciclo en minutos (aviso al terminar)", "Cycle length in minutes (alert when done)"))
        MoneyInput(cost, { cost = it }, tr("Costo (lavandería externa, opcional)", "Cost (laundromat, optional)"))
        TextInput(notes, { notes = it }, tr("Notas", "Notes"))
        if (existing != null) Dropdown(tr("Estado", "Status"), LaundryStatus.entries.map { it to it.label }, status, { status = it })
    }
}

// ───── Residuos ─────
@Composable
fun WasteScreen(vm: HomeViewModel) {
    RequestNotificationPermission(vm)
    val schedules by vm.query("waste_schedule", initial = emptyList<WasteSchedule>()) { vm.c.home.wasteSchedules() }
    var editing by remember { mutableStateOf<WasteSchedule?>(null) }
    var adding by remember { mutableStateOf(false) }
    ScreenScaffold(tr("Gestión de residuos", "Waste management"), onBack = vm.backAction, fab = { AddFab(tr("Horario", "Schedule")) { adding = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (schedules.isEmpty()) item { EmptyState(Icons.Filled.Delete, tr("Sin horarios de recolección", "No pickup schedules yet"), tr("Registra cuándo pasa el camión de ordinarios, aprovechables u orgánicos y te recordaremos sacar la basura.", "Add when the trash, recycling or organics truck comes by and we'll remind you to take the bins out.")) }
            items(schedules, key = { it.id }) { w ->
                val next = vm.c.home.nextCollection(w)
                ListRow(w.wasteType.label, listOfNotNull(Recurrence.describe(w.recurrenceRule), w.collectionTime?.let { tr("a las $it", "at $it") }, next?.let { tr("Próxima: ${Dates.showShort(it)}", "Next: ${Dates.showShort(it)}") }, w.notes).joinToString(" · "),
                    dot = if (w.active) wasteColor(w.wasteType) else StatusColors.muted, muted = !w.active, onClick = { editing = w })
            }
        }
    }
    if (adding) WasteDialog(vm, null) { adding = false }
    editing?.let { WasteDialog(vm, it) { editing = null } }
}

private fun wasteColor(t: WasteType) = when (t) {
    WasteType.GENERAL -> StatusColors.muted; WasteType.RECYCLABLE -> StatusColors.of("blue"); WasteType.ORGANIC -> StatusColors.success
    WasteType.HAZARDOUS -> StatusColors.danger; WasteType.BULKY -> StatusColors.of("orange")
}

@Composable
private fun WasteDialog(vm: HomeViewModel, existing: WasteSchedule?, onDismiss: () -> Unit) {
    var type by remember { mutableStateOf(existing?.wasteType ?: WasteType.GENERAL) }
    var anchor by remember { mutableStateOf(Dates.parseIso(existing?.anchorOn) ?: Dates.today()) }
    var days by remember { mutableStateOf(Recurrence.parse(existing?.recurrenceRule)?.byDay ?: setOf(anchor.dayOfWeek)) }
    var weekly by remember { mutableStateOf(Recurrence.parse(existing?.recurrenceRule)?.freq != Recurrence.Freq.MONTHLY) }
    var interval by remember { mutableStateOf((Recurrence.parse(existing?.recurrenceRule)?.interval ?: 1).toString()) }
    var time by remember { mutableStateOf(existing?.collectionTime ?: "07:00") }
    var before by remember { mutableStateOf((existing?.remindMinutesBefore ?: 60).toString()) }
    var notes by remember { mutableStateOf(existing?.notes.orEmpty()) }
    var active by remember { mutableStateOf(existing?.active ?: true) }
    FormDialog(if (existing == null) tr("Horario de recolección", "Pickup schedule") else tr("Editar horario", "Edit schedule"), onDismiss,
        onDelete = existing?.let { { vm.run(null, onDismiss) { vm.c.home.deleteWaste(it.id) } } },
        onSave = {
            val t = Dates.parseTime(time) ?: return@FormDialog tr("La hora debe tener el formato HH:MM.", "Time must be in HH:MM format.")
            if (weekly && days.isEmpty()) return@FormDialog tr("Elige al menos un día.", "Choose at least one day.")
            val n = interval.toIntOrNull()?.coerceAtLeast(1) ?: 1
            val rule = if (weekly) Recurrence(Recurrence.Freq.WEEKLY, n, days).toRule() else Recurrence(Recurrence.Freq.MONTHLY, n, byMonthDay = anchor.dayOfMonth).toRule()
            val w = (existing ?: WasteSchedule(householdId = vm.c.store.hid, wasteType = type, recurrenceRule = rule, anchorOn = anchor.toString())).copy(
                wasteType = type, recurrenceRule = rule, anchorOn = anchor.toString(), collectionTime = t.toString(), remindMinutesBefore = before.toIntOrNull() ?: 60,
                notes = notes.ifBlank { null }, active = active)
            vm.run(tr("Horario guardado.", "Schedule saved."), onDismiss) { vm.c.home.saveWaste(w) }
            null
        }) {
        Dropdown(tr("Tipo de residuo", "Waste type"), WasteType.entries.map { it to it.label }, type, { type = it })
        Dropdown(tr("Frecuencia", "Frequency"), listOf(true to tr("Semanal (días fijos)", "Weekly (set days)"), false to tr("Mensual", "Monthly")), weekly, { weekly = it })
        NumberInput(interval, { interval = it }, if (weekly) tr("Cada cuántas semanas", "Every how many weeks") else tr("Cada cuántos meses", "Every how many months"))
        if (weekly) Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            DayOfWeek.entries.forEach { d ->
                FilterChip(selected = d in days, onClick = { days = if (d in days) days - d else days + d }, label = { Text(Recurrence.SHORT.getValue(d).take(2)) })
            }
        }
        DateInput(anchor, { anchor = it ?: anchor }, if (weekly) tr("Desde", "Starting") else tr("Día de la primera recolección", "First pickup date"), clearable = false)
        TimeInput(time, { time = it }, tr("Hora en que pasa (HH:MM)", "Pickup time (HH:MM)"))
        NumberInput(before, { before = it }, tr("Avisarme minutos antes", "Remind me minutes before"))
        TextInput(notes, { notes = it }, tr("Notas (opcional)", "Notes (optional)"))
        SwitchRow(tr("Activo", "Active"), active, { active = it })
    }
}

// ───── Mantenimiento ─────
@Composable
fun MaintenanceScreen(vm: HomeViewModel) {
    RequestNotificationPermission(vm)
    val mt = vm.c.maintenance
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val repairs by vm.query(*mt.tables, initial = emptyList<Repair>()) { mt.repairs() }
    val plans by vm.query(*mt.tables, initial = emptyList<MaintenancePlan>()) { mt.plans() }
    val assets by vm.query(*mt.tables, initial = emptyList<Asset>()) { mt.assets() }
    var dialog by remember { mutableStateOf<Any?>(null) }
    val assetName = assets.associate { it.id to it.name }

    ScreenScaffold(tr("Mantenimiento", "Maintenance"), onBack = vm.backAction, fab = {
        when (tab) { 0 -> AddFab(tr("Reparación", "Repair")) { dialog = "repair" }; 1 -> AddFab(tr("Preventivo", "Preventive")) { dialog = "plan" }; 2 -> AddFab(tr("Activo", "Asset")) { dialog = "asset" } }
    }) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            Tabs(listOf(tr("Reparaciones", "Repairs"), tr("Preventivo", "Preventive"), tr("Activos", "Assets")), tab) { tab = it }
            LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                when (tab) {
                    0 -> {
                        if (repairs.isEmpty()) item { EmptyState(Icons.Filled.Build, tr("Sin reparaciones", "No repairs"), tr("Registra daños, el proveedor y el costo. Al resolverla, el costo se registra como gasto.", "Log damage, the provider and the cost. When it's resolved, the cost is recorded as an expense.")) }
                        items(repairs, key = { it.id }) { r ->
                            ListRow(r.title, listOfNotNull(r.status.label, r.assetId?.let(assetName::get), r.provider, Dates.showIso(r.scheduledOn ?: r.reportedOn)).joinToString(" · "),
                                trailing = r.costMinor?.let(::money), muted = r.status == RepairStatus.RESOLVED || r.status == RepairStatus.CANCELLED,
                                dot = when (r.severity) { Severity.CRITICAL -> StatusColors.danger; Severity.HIGH -> StatusColors.warning; Severity.MEDIUM -> StatusColors.info; Severity.LOW -> StatusColors.muted },
                                onClick = { dialog = r })
                        }
                    }
                    1 -> {
                        if (plans.isEmpty()) item { EmptyState(Icons.Filled.EventRepeat, tr("Sin mantenimiento preventivo", "No preventive maintenance"), tr("Ej.: limpiar filtros del aire cada 3 meses, revisar el calentador cada año.", "E.g. clean the AC filters every 3 months, check the water heater every year.")) }
                        items(plans, key = { it.id }) { p ->
                            val due = Dates.parseIso(p.nextDueOn)
                            ListRow(p.title, listOfNotNull(tr("Próximo: ${Dates.show(due)}", "Next: ${Dates.show(due)}"), Recurrence.describe(p.recurrenceRule), p.assetId?.let(assetName::get)).joinToString(" · "),
                                trailing = p.estimatedCostMinor?.let(::money), muted = !p.active,
                                dot = if (due != null && !due.isAfter(Dates.today())) StatusColors.warning else StatusColors.success, onClick = { dialog = p },
                                actions = { if (p.active) TextButton(onClick = { dialog = "done:" + p.id }) { Text(tr("Hecho", "Done")) } })
                        }
                    }
                    2 -> {
                        if (assets.isEmpty()) item { EmptyState(Icons.Filled.Kitchen, tr("Sin activos", "No assets yet"), tr("Registra electrodomésticos e instalaciones con su garantía para recibir alertas.", "Add appliances and fixtures with their warranty to get alerts.")) }
                        items(assets, key = { it.id }) { a ->
                            val w = Dates.parseIso(a.warrantyUntil)
                            ListRow(a.name, listOfNotNull(a.area, listOfNotNull(a.brand, a.model).joinToString(" ").ifBlank { null },
                                w?.let { (if (it.isBefore(Dates.today())) tr("Garantía vencida ", "Warranty expired ") else tr("Garantía hasta ", "Warranty until ")) + Dates.show(it) }).joinToString(" · "),
                                dot = when { w == null -> StatusColors.muted; w.isBefore(Dates.today()) -> StatusColors.danger; w.isBefore(Dates.today().plusDays(30)) -> StatusColors.warning; else -> StatusColors.success },
                                onClick = { dialog = a })
                        }
                    }
                }
            }
        }
    }
    val close = { dialog = null }
    when (val d = dialog) {
        "repair" -> RepairDialog(vm, null, assets, close)
        is Repair -> RepairDialog(vm, d, assets, close)
        "plan" -> PlanDialog(vm, null, assets, close)
        is MaintenancePlan -> PlanDialog(vm, d, assets, close)
        "asset" -> AssetDialog(vm, null, close)
        is Asset -> AssetDialog(vm, d, close)
        is String -> if (d.startsWith("done:")) PlanDoneDialog(vm, d.removePrefix("done:"), close)
    }
}

@Composable
private fun AccountPicker(vm: HomeViewModel, accountId: String?, onPick: (String?) -> Unit) {
    val accounts by vm.query("account", initial = emptyList<Account>()) { vm.c.finance.accounts() }
    LaunchedEffect(accounts) { if (accountId == null) onPick(accounts.firstOrNull()?.id) }
    Dropdown(tr("Cuenta para el gasto", "Account for the expense"), accounts.map { it.id to it.name }, accountId, onPick)
}

@Composable
private fun RepairDialog(vm: HomeViewModel, existing: Repair?, assets: List<Asset>, onDismiss: () -> Unit) {
    var title by remember { mutableStateOf(existing?.title.orEmpty()) }
    var description by remember { mutableStateOf(existing?.description.orEmpty()) }
    var assetId by remember { mutableStateOf(existing?.assetId) }
    var severity by remember { mutableStateOf(existing?.severity ?: Severity.MEDIUM) }
    var status by remember { mutableStateOf(existing?.status ?: RepairStatus.REPORTED) }
    var scheduled by remember { mutableStateOf(Dates.parseIso(existing?.scheduledOn)) }
    var provider by remember { mutableStateOf(existing?.provider.orEmpty()) }
    var cost by remember { mutableStateOf(Money.editable(existing?.costMinor)) }
    var accountId by remember { mutableStateOf<String?>(null) }
    FormDialog(if (existing == null) tr("Nueva reparación", "New repair") else tr("Editar reparación", "Edit repair"), onDismiss,
        onDelete = existing?.let { { vm.run(null, onDismiss) { vm.c.maintenance.deleteRepair(it.id) } } },
        onSave = {
            if (title.isBlank()) return@FormDialog tr("Describe el daño.", "Describe the damage.")
            val c = moneyOrNull(cost)
            if (cost.isNotBlank() && c == null) return@FormDialog tr("El costo no es válido.", "The cost isn't valid.")
            val r = (existing ?: Repair(householdId = vm.c.store.hid, title = title, reportedOn = Dates.today().toString())).copy(
                title = title.trim(), description = description.ifBlank { null }, assetId = assetId, severity = severity, status = status,
                scheduledOn = scheduled?.toString(), provider = provider.ifBlank { null }, costMinor = c)
            vm.run(if (status == RepairStatus.RESOLVED && c != null) tr("Reparación resuelta; costo registrado como gasto.", "Repair resolved; cost recorded as an expense.") else tr("Reparación guardada.", "Repair saved."), onDismiss) {
                vm.c.maintenance.saveRepair(r, accountId)
            }
            null
        }) {
        TextInput(title, { title = it }, tr("¿Qué se dañó?", "What broke?"))
        TextInput(description, { description = it }, tr("Detalle (opcional)", "Details (optional)"), singleLine = false, minLines = 2)
        Dropdown(tr("Activo", "Asset"), listOf<Pair<String?, String>>(null to tr("Ninguno", "None")) + assets.map { it.id to it.name }, assetId, { assetId = it })
        Dropdown(tr("Gravedad", "Severity"), Severity.entries.map { it to it.label }, severity, { severity = it })
        Dropdown(tr("Estado", "Status"), RepairStatus.entries.map { it to it.label }, status, { status = it })
        DateInput(scheduled, { scheduled = it }, tr("Fecha programada (opcional)", "Scheduled date (optional)"))
        TextInput(provider, { provider = it }, tr("Técnico o proveedor", "Technician or provider"))
        MoneyInput(cost, { cost = it }, tr("Costo (${com.homeos.homeos.core.Money.currency})", "Cost (${com.homeos.homeos.core.Money.currency})"))
        if (status == RepairStatus.RESOLVED) AccountPicker(vm, accountId) { accountId = it }
    }
}

@Composable
private fun PlanDialog(vm: HomeViewModel, existing: MaintenancePlan?, assets: List<Asset>, onDismiss: () -> Unit) {
    var title by remember { mutableStateOf(existing?.title.orEmpty()) }
    var assetId by remember { mutableStateOf(existing?.assetId) }
    var next by remember { mutableStateOf(Dates.parseIso(existing?.nextDueOn) ?: Dates.today().plusMonths(1)) }
    var rule by remember { mutableStateOf<String?>(existing?.recurrenceRule ?: "FREQ=MONTHLY;INTERVAL=3") }
    var cost by remember { mutableStateOf(Money.editable(existing?.estimatedCostMinor)) }
    var active by remember { mutableStateOf(existing?.active ?: true) }
    FormDialog(if (existing == null) tr("Mantenimiento preventivo", "Preventive maintenance") else tr("Editar preventivo", "Edit preventive task"), onDismiss,
        onDelete = existing?.let { { vm.run(null, onDismiss) { vm.c.maintenance.deletePlan(it.id) } } },
        onSave = {
            if (title.isBlank()) return@FormDialog tr("Escribe la actividad.", "Enter the task.")
            val r = rule ?: return@FormDialog tr("Elige cada cuánto se repite.", "Choose how often it repeats.")
            val p = (existing ?: MaintenancePlan(householdId = vm.c.store.hid, title = title, recurrenceRule = r, nextDueOn = next.toString())).copy(
                title = title.trim(), assetId = assetId, recurrenceRule = pin(r, next)!!, nextDueOn = next.toString(), estimatedCostMinor = moneyOrNull(cost), active = active)
            vm.run(tr("Mantenimiento guardado.", "Maintenance saved."), onDismiss) { vm.c.maintenance.savePlan(p) }
            null
        }) {
        TextInput(title, { title = it }, tr("Actividad", "Task"))
        Dropdown(tr("Activo", "Asset"), listOf<Pair<String?, String>>(null to tr("Ninguno", "None")) + assets.map { it.id to it.name }, assetId, { assetId = it })
        DateInput(next, { next = it ?: next }, tr("Próxima fecha", "Next date"), clearable = false)
        RecurrenceInput(rule, { rule = it }, next, allowNone = false)
        MoneyInput(cost, { cost = it }, tr("Costo estimado (opcional)", "Estimated cost (optional)"))
        SwitchRow(tr("Activo", "Active"), active, { active = it })
    }
}

@Composable
private fun PlanDoneDialog(vm: HomeViewModel, planId: String, onDismiss: () -> Unit) {
    var cost by remember { mutableStateOf("") }
    var accountId by remember { mutableStateOf<String?>(null) }
    FormDialog(tr("Mantenimiento realizado", "Maintenance done"), onDismiss, saveLabel = tr("Registrar", "Log"), onSave = {
        val c = moneyOrNull(cost)
        if (cost.isNotBlank() && c == null) return@FormDialog tr("El costo no es válido.", "The cost isn't valid.")
        vm.run(tr("Registrado. Se programó la próxima fecha.", "Logged. The next date has been scheduled."), onDismiss) { vm.c.maintenance.completePlan(planId, c, accountId) }
        null
    }) {
        MoneyInput(cost, { cost = it }, tr("Costo (opcional; se registra como gasto)", "Cost (optional; recorded as an expense)"))
        AccountPicker(vm, accountId) { accountId = it }
    }
}

@Composable
private fun AssetDialog(vm: HomeViewModel, existing: Asset?, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var area by remember { mutableStateOf(existing?.area.orEmpty()) }
    var brand by remember { mutableStateOf(existing?.brand.orEmpty()) }
    var model by remember { mutableStateOf(existing?.model.orEmpty()) }
    var serial by remember { mutableStateOf(existing?.serialNumber.orEmpty()) }
    var purchased by remember { mutableStateOf(Dates.parseIso(existing?.purchasedOn)) }
    var warranty by remember { mutableStateOf(Dates.parseIso(existing?.warrantyUntil)) }
    FormDialog(if (existing == null) tr("Nuevo activo", "New asset") else tr("Editar activo", "Edit asset"), onDismiss,
        onDelete = existing?.let { { vm.run(null, onDismiss) { vm.c.maintenance.deleteAsset(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe el nombre.", "Enter a name.")
            val a = (existing ?: Asset(householdId = vm.c.store.hid, name = name)).copy(name = name.trim(), area = area.ifBlank { null }, brand = brand.ifBlank { null },
                model = model.ifBlank { null }, serialNumber = serial.ifBlank { null }, purchasedOn = purchased?.toString(), warrantyUntil = warranty?.toString())
            vm.run(tr("Activo guardado.", "Asset saved."), onDismiss) { vm.c.maintenance.saveAsset(a) }
            null
        }) {
        TextInput(name, { name = it }, tr("Nombre (Nevera, Lavadora, Calentador…)", "Name (Fridge, Washer, Water heater…)"))
        TextInput(area, { area = it }, tr("Ubicación en la casa", "Location in the home"))
        TextInput(brand, { brand = it }, tr("Marca", "Brand"))
        TextInput(model, { model = it }, tr("Modelo", "Model"))
        TextInput(serial, { serial = it }, tr("Número de serie", "Serial number"))
        DateInput(purchased, { purchased = it }, tr("Fecha de compra", "Purchase date"))
        DateInput(warranty, { warranty = it }, tr("Garantía hasta", "Warranty until"))
    }
}

// ───── Documentos ─────
@Composable
fun DocumentsScreen(vm: HomeViewModel) {
    val docs by vm.query("document", initial = emptyList<HomeDocument>()) { vm.c.documents.documents() }
    var picked by remember { mutableStateOf<android.net.Uri?>(null) }
    var editing by remember { mutableStateOf<HomeDocument?>(null) }
    val context = LocalContext.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> picked = uri }
    ScreenScaffold(tr("Documentos", "Documents"), onBack = vm.backAction, fab = { AddFab(tr("Documento", "Document")) { picker.launch(arrayOf("application/pdf", "image/*")) } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (docs.isEmpty()) item { EmptyState(Icons.Filled.Description, tr("Sin documentos", "No documents yet"), tr("Guarda facturas, garantías, contratos y recibos (PDF o imagen). Te avisamos antes de que venzan.", "Store invoices, warranties, contracts and receipts (PDF or image). We'll remind you before they expire.")) }
            docs.groupBy { it.type }.forEach { (type, list) ->
                item { SectionTitle(type.label) }
                items(list, key = { it.id }) { d ->
                    val exp = Dates.parseIso(d.expiresOn)
                    ListRow(d.title, listOfNotNull(d.fileName, d.issuedOn?.let { tr("Emitido ${Dates.showIso(it)}", "Issued ${Dates.showIso(it)}") }, exp?.let { tr("Vence ${Dates.show(it)}", "Expires ${Dates.show(it)}") }).joinToString(" · "),
                        dot = when { exp == null -> StatusColors.muted; exp.isBefore(Dates.today()) -> StatusColors.danger; exp.isBefore(Dates.today().plusDays(30)) -> StatusColors.warning; else -> StatusColors.success },
                        onClick = { editing = d },
                        actions = {
                            IconButton(onClick = {
                                val f = vm.c.documents.file(d)
                                if (f == null) vm.say(tr("El archivo no está en este dispositivo (solo se sincronizan los datos del documento).", "The file isn't on this device (only the document details are synced)."))
                                else {
                                    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", f)
                                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, d.mimeType).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) }
                                        .onFailure { vm.say(tr("No hay una app para abrir este archivo.", "No app can open this file.")) }
                                }
                            }) { Icon(Icons.Filled.OpenInNew, tr("Abrir ${d.title}", "Open ${d.title}")) }
                        })
                }
            }
        }
    }
    picked?.let { uri -> DocumentDialog(vm, null, uri) { picked = null } }
    editing?.let { DocumentDialog(vm, it, null) { editing = null } }
}

@Composable
private fun DocumentDialog(vm: HomeViewModel, existing: HomeDocument?, uri: android.net.Uri?, onDismiss: () -> Unit) {
    var title by remember { mutableStateOf(existing?.title.orEmpty()) }
    var type by remember { mutableStateOf(existing?.type ?: DocType.INVOICE) }
    var issued by remember { mutableStateOf(Dates.parseIso(existing?.issuedOn)) }
    var expires by remember { mutableStateOf(Dates.parseIso(existing?.expiresOn)) }
    FormDialog(if (existing == null) tr("Guardar documento", "Save document") else tr("Documento", "Document"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Documento eliminado.", "Document deleted."), onDismiss) { vm.c.documents.delete(it) } } },
        onSave = {
            vm.run(tr("Documento guardado.", "Document saved."), onDismiss) {
                if (existing == null) vm.c.documents.import(uri!!, title, type, issued?.toString(), expires?.toString(), null, null)
                else vm.c.documents.save(existing.copy(title = title.ifBlank { existing.fileName }, type = type, issuedOn = issued?.toString(), expiresOn = expires?.toString()))
            }
            null
        }) {
        TextInput(title, { title = it }, tr("Título (vacío = nombre del archivo)", "Title (empty = file name)"))
        Dropdown(tr("Tipo", "Type"), DocType.entries.map { it to it.label }, type, { type = it })
        DateInput(issued, { issued = it }, tr("Fecha de emisión", "Issue date"))
        DateInput(expires, { expires = it }, tr("Vence (garantías, contratos…)", "Expires (warranties, contracts…)"))
    }
}
