package com.homeos.homeos.presentation.components

import com.homeos.homeos.core.tr
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Money
import com.homeos.homeos.core.Qty
import com.homeos.homeos.core.Recurrence
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

// ───── Semantic colors (independent of the accent) ─────
object StatusColors {
    val success = Color(0xFF3FB950)
    val warning = Color(0xFFD29922)
    val danger = Color(0xFFF85149)
    val info = Color(0xFF58A6FF)
    val muted = Color(0xFF8B949E)
    private val palette = mapOf(
        "green" to Color(0xFF3FB950), "blue" to Color(0xFF58A6FF), "purple" to Color(0xFFBC8CFF), "orange" to Color(0xFFF0883E),
        "red" to Color(0xFFF85149), "teal" to Color(0xFF39C5CF), "brown" to Color(0xFFB08800), "pink" to Color(0xFFF778BA),
        "indigo" to Color(0xFF7D8CFF), "cyan" to Color(0xFF56D4DD), "gray" to Color(0xFF8B949E),
    )
    val names = palette.keys.toList()
    fun of(name: String?): Color = palette[name] ?: muted
    fun ratio(r: Float): Color = when { r >= 1f -> danger; r >= 0.8f -> warning; else -> success }
}

// ───── Layout ─────
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ScreenScaffold(
    title: String,
    onBack: (() -> Unit)? = null,
    subtitle: String? = null,
    actions: @Composable RowScope.() -> Unit = {},
    fab: (@Composable () -> Unit)? = null,
    content: @Composable (PaddingValues) -> Unit,
) {
    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                title = {
                    Column {
                        Text(title, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        subtitle?.let { Text(it, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    }
                },
                navigationIcon = { if (onBack != null) IconButton(onClick = onBack) { Icon(Icons.Filled.ChevronLeft, tr("Volver", "Back")) } },
                actions = actions,
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
        floatingActionButton = { fab?.invoke() },
        content = content,
    )
}

@Composable
fun AddFab(text: String = tr("Añadir", "Add"), icon: ImageVector = Icons.Filled.Add, onClick: () -> Unit) {
    ExtendedFloatingActionButton(onClick = onClick, icon = { Icon(icon, null) }, text = { Text(text) })
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, action: (@Composable () -> Unit)? = null) {
    Row(modifier.fillMaxWidth().padding(top = 12.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        action?.invoke()
    }
}

@Composable
fun EmptyState(icon: ImageVector, title: String, body: String, modifier: Modifier = Modifier) {
    Card(shape = RoundedCornerShape(20.dp), modifier = modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(icon, null, tint = MaterialTheme.colorScheme.primary)
            Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(body, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
fun HomeCard(modifier: Modifier = Modifier, onClick: (() -> Unit)? = null, highlight: Boolean = false, content: @Composable ColumnScope.() -> Unit) {
    val colors = CardDefaults.cardColors(containerColor = if (highlight) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surface)
    val shape = RoundedCornerShape(18.dp)
    if (onClick != null) Card(onClick = onClick, shape = shape, colors = colors, modifier = modifier.fillMaxWidth()) { Column(Modifier.padding(16.dp), content = content) }
    else Card(shape = shape, colors = colors, modifier = modifier.fillMaxWidth()) { Column(Modifier.padding(16.dp), content = content) }
}

/** Standard list row: leading dot, title/subtitle, trailing text and optional actions. */
@Composable
fun ListRow(
    title: String,
    subtitle: String? = null,
    trailing: String? = null,
    trailingColor: Color? = null,
    dot: Color? = null,
    muted: Boolean = false,
    onClick: (() -> Unit)? = null,
    leading: (@Composable () -> Unit)? = null,
    actions: (@Composable RowScope.() -> Unit)? = null,
) {
    Card(
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        modifier = Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier),
    ) {
        Row(Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            leading?.invoke()
            if (dot != null) Box(Modifier.size(10.dp).background(dot, CircleShape))
            Column(Modifier.weight(1f).padding(start = if (dot != null || leading != null) 12.dp else 0.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold,
                    color = if (muted) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface, maxLines = 2, overflow = TextOverflow.Ellipsis)
                subtitle?.takeIf { it.isNotBlank() }?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 3, overflow = TextOverflow.Ellipsis) }
            }
            trailing?.let { Text(it, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, color = trailingColor ?: MaterialTheme.colorScheme.onSurface, modifier = Modifier.padding(start = 8.dp)) }
            actions?.invoke(this)
        }
    }
}

@Composable
fun RatioBar(ratio: Float, modifier: Modifier = Modifier) {
    LinearProgressIndicator(
        progress = { ratio.coerceIn(0f, 1f) },
        color = StatusColors.ratio(ratio),
        trackColor = MaterialTheme.colorScheme.surfaceVariant,
        modifier = modifier.fillMaxWidth().height(8.dp),
        drawStopIndicator = {},
    )
}

@Composable
fun StatValue(label: String, value: String, color: Color? = null, modifier: Modifier = Modifier) {
    Column(modifier.padding(end = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        // Long amounts (US$ 1,234,567.00) shrink to fit one line instead of wrapping the symbol apart.
        Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = color ?: MaterialTheme.colorScheme.onSurface,
            maxLines = 1, softWrap = false,
            autoSize = androidx.compose.foundation.text.TextAutoSize.StepBased(minFontSize = 10.sp, maxFontSize = MaterialTheme.typography.titleMedium.fontSize))
    }
}

@Composable
fun Pill(text: String, color: Color = MaterialTheme.colorScheme.primary) {
    Surface(color = color.copy(alpha = .16f), shape = RoundedCornerShape(50)) {
        Text(text, color = color, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp))
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Tabs(titles: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    PrimaryScrollableTabRow(selectedTabIndex = selected, edgePadding = 12.dp, containerColor = MaterialTheme.colorScheme.background) {
        titles.forEachIndexed { i, t -> Tab(selected = i == selected, onClick = { onSelect(i) }, text = { Text(t) }) }
    }
}

@Composable
fun ConfirmDialog(title: String, text: String, confirm: String = tr("Eliminar", "Delete"), onDismiss: () -> Unit, onConfirm: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) }, text = { Text(text) },
        confirmButton = { Button(onClick = { onConfirm(); onDismiss() }) { Text(confirm) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tr("Cancelar", "Cancel")) } },
    )
}

// ───── Forms ─────

/** Dialog with a scrollable form. [onSave] returns an error message or null on success. */
@Composable
fun FormDialog(
    title: String,
    onDismiss: () -> Unit,
    onSave: () -> String?,
    saveLabel: String = tr("Guardar", "Save"),
    onDelete: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    var error by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(title, modifier = Modifier.weight(1f))
                IconButton(onClick = onDismiss) { Icon(Icons.Filled.Close, tr("Cerrar", "Close")) }
            }
        },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                content()
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = { Button(onClick = { error = onSave() }) { Text(saveLabel) } },
        dismissButton = {
            if (onDelete != null) TextButton(onClick = onDelete, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) { Text(tr("Eliminar", "Delete")) }
            else TextButton(onClick = onDismiss) { Text(tr("Cancelar", "Cancel")) }
        },
    )
}

@Composable
fun TextInput(value: String, onChange: (String) -> Unit, label: String, singleLine: Boolean = true, keyboard: KeyboardType = KeyboardType.Text, minLines: Int = 1) {
    OutlinedTextField(value, onChange, label = { Text(label) }, singleLine = singleLine, minLines = minLines,
        keyboardOptions = KeyboardOptions(keyboardType = keyboard), modifier = Modifier.fillMaxWidth())
}

@Composable
fun MoneyInput(value: String, onChange: (String) -> Unit, label: String = tr("Valor (${com.homeos.homeos.core.Money.currency})", "Amount (${com.homeos.homeos.core.Money.currency})")) =
    TextInput(value, onChange, label, keyboard = KeyboardType.Decimal)

@Composable
fun NumberInput(value: String, onChange: (String) -> Unit, label: String) =
    TextInput(value, { s -> onChange(s.filter { it.isDigit() }) }, label, keyboard = KeyboardType.Number)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DateInput(value: LocalDate?, onChange: (LocalDate?) -> Unit, label: String, clearable: Boolean = true) {
    var open by remember { mutableStateOf(false) }
    OutlinedTextField(
        value = value?.let { Dates.show(it) } ?: "",
        onValueChange = {},
        readOnly = true,
        label = { Text(label) },
        trailingIcon = {
            Row {
                if (clearable && value != null) IconButton(onClick = { onChange(null) }) { Icon(Icons.Filled.Close, tr("Quitar fecha", "Clear date")) }
                IconButton(onClick = { open = true }) { Icon(Icons.Filled.CalendarMonth, tr("Elegir fecha", "Pick date")) }
            }
        },
        modifier = Modifier.fillMaxWidth().clickable { open = true },
    )
    if (open) {
        val state = rememberDatePickerState(initialSelectedDateMillis = (value ?: Dates.today()).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { open = false },
            confirmButton = {
                TextButton(onClick = {
                    state.selectedDateMillis?.let { onChange(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()) }
                    open = false
                }) { Text(tr("Aceptar", "OK")) }
            },
            dismissButton = { TextButton(onClick = { open = false }) { Text(tr("Cancelar", "Cancel")) } },
        ) { DatePicker(state = state) }
    }
}

@Composable
fun TimeInput(value: String, onChange: (String) -> Unit, label: String = tr("Hora (HH:MM, opcional)", "Time (HH:MM, optional)")) =
    TextInput(value, { s -> onChange(s.filter { it.isDigit() || it == ':' }.take(5)) }, label, keyboard = KeyboardType.Number)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun <T> Dropdown(label: String, options: List<Pair<T, String>>, selected: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    var expanded by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(expanded = expanded, onExpandedChange = { expanded = it }, modifier = modifier) {
        OutlinedTextField(
            value = options.firstOrNull { it.first == selected }?.second ?: "",
            onValueChange = {}, readOnly = true, label = { Text(label) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded) },
            modifier = Modifier.menuAnchor(ExposedDropdownMenuAnchorType.PrimaryNotEditable).fillMaxWidth(),
        )
        ExposedDropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            options.forEach { (v, text) -> DropdownMenuItem(text = { Text(text) }, onClick = { onSelect(v); expanded = false }) }
        }
    }
}

/** Recurrence presets; monthly rules are pinned to the day of [anchor] to avoid drift (31st → 28th → 28th…). */
@Composable
fun RecurrenceInput(value: String?, onChange: (String?) -> Unit, anchor: LocalDate?, label: String = tr("Repetición", "Repeat"), allowNone: Boolean = true) {
    val presets = Recurrence.PRESETS.filter { allowNone || it.first != null }
    val base = value?.split(';')?.filterNot { it.startsWith("BYMONTHDAY") }?.joinToString(";")
    val options = presets.map { it.first to it.second }.let { if (base != null && presets.none { it.first == base }) it + (base to Recurrence.describe(value)) else it }
    Dropdown(label, options, base, { picked -> onChange(pin(picked, anchor)) })
}

fun pin(rule: String?, anchor: LocalDate?): String? {
    if (rule == null) return null
    val r = Recurrence.parse(rule) ?: return rule
    return if (r.freq == Recurrence.Freq.MONTHLY && anchor != null) r.copy(byMonthDay = anchor.dayOfMonth).toRule() else r.copy(byMonthDay = null).toRule()
}

@Composable
fun QtyInput(qty: String, onQty: (String) -> Unit, unit: String, onUnit: (String) -> Unit, label: String = tr("Cantidad", "Quantity")) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        OutlinedTextField(qty, { onQty(it.filter { c -> c.isDigit() || c == ',' || c == '.' }) }, label = { Text(label) }, singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f))
        Dropdown(tr("Unidad", "Unit"), Qty.UNITS.map { it to Qty.unitLabel(it) }.let { if (unit in Qty.UNITS) it else it + (unit to Qty.unitLabel(unit)) }, unit, onUnit, Modifier.weight(1f))
    }
}

@Composable
fun SwitchRow(text: String, checked: Boolean, onChange: (Boolean) -> Unit, detail: String? = null) {
    Row(Modifier.fillMaxWidth().clickable { onChange(!checked) }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(text)
            detail?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

// ───── Parsing helpers for forms ─────
fun parseRequiredMoney(text: String): Long? = Money.parse(text)?.takeIf { it > 0 }
fun moneyOrNull(text: String): Long? = if (text.isBlank()) null else Money.parse(text)
fun money(minor: Long) = Money.format(minor)

/** "1 producto", "3 productos": counts in UI text. */
fun plural(n: Number, one: String, many: String) = "$n ${if (n.toLong() == 1L) one else many}"
