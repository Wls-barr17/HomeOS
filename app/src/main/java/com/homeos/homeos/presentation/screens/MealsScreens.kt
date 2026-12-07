package com.homeos.homeos.presentation.screens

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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Qty
import com.homeos.homeos.data.service.Need
import com.homeos.homeos.data.service.RecipeDetail
import com.homeos.homeos.domain.*
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.Route
import com.homeos.homeos.presentation.components.*
import com.homeos.homeos.presentation.query
import java.time.DayOfWeek
import java.time.LocalDate

@Composable
fun MealsScreen(vm: HomeViewModel) {
    val m = vm.c.meals
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var weekStart by remember { mutableStateOf(Dates.today().with(DayOfWeek.MONDAY)) }
    val week by vm.query(*m.tables, keys = arrayOf(weekStart), initial = emptyList<MealPlanEntry>()) { m.week(weekStart) }
    val recipes by vm.query(*m.tables, initial = emptyList<Recipe>()) { m.recipes() }
    val needs by vm.query(*m.tables, keys = arrayOf(weekStart), initial = emptyList<Need>()) { m.needs(weekStart, weekStart.plusDays(6)) }
    val cookable by vm.query(*m.tables, initial = emptyList<Recipe>()) { m.cookableNow() }
    var planFor by remember { mutableStateOf<Pair<LocalDate, MealPlanEntry?>?>(null) }
    var newRecipe by remember { mutableStateOf(false) }
    val byId = recipes.associateBy { it.id }

    ScreenScaffold("Comidas", onBack = vm.backAction, fab = {
        if (tab == 0) AddFab("Comida") { planFor = Dates.today().let { if (it.isBefore(weekStart) || it.isAfter(weekStart.plusDays(6))) weekStart else it } to null }
        else if (tab == 1) AddFab("Receta") { newRecipe = true }
    }) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            Tabs(listOf("Semana", "Recetas", "Ingredientes"), tab) { tab = it }
            if (tab != 1) Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { weekStart = weekStart.minusWeeks(1) }) { Icon(Icons.Filled.ChevronLeft, "Semana anterior") }
                Text("${Dates.show(weekStart)} – ${Dates.show(weekStart.plusDays(6))}", Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center, fontWeight = FontWeight.SemiBold)
                IconButton(onClick = { weekStart = weekStart.plusWeeks(1) }) { Icon(Icons.Filled.ChevronRight, "Semana siguiente") }
            }
            when (tab) {
                0 -> LazyColumn(contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    (0..6).map { weekStart.plusDays(it.toLong()) }.forEach { day ->
                        item {
                            SectionTitle(Dates.showShort(day) + if (day == Dates.today()) " · hoy" else "", action = {
                                IconButton(onClick = { planFor = day to null }) { Icon(Icons.Filled.Add, "Agregar comida") }
                            })
                        }
                        val meals = week.filter { it.plannedOn == day.toString() }
                        if (meals.isEmpty()) item { Text("Sin comidas planeadas", color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall) }
                        items(meals, key = { it.id }) { e ->
                            ListRow(
                                e.recipeId?.let(byId::get)?.name ?: e.note.orEmpty(),
                                listOfNotNull(e.slot.label, e.servings?.let { plural(it, "porción", "porciones") }, e.status.label).joinToString(" · "),
                                dot = when (e.status) { MealStatus.COOKED -> StatusColors.success; MealStatus.SKIPPED -> StatusColors.muted; else -> StatusColors.info },
                                muted = e.status != MealStatus.PLANNED, onClick = { planFor = day to e },
                                actions = {
                                    if (e.status == MealStatus.PLANNED) TextButton(onClick = {
                                        vm.run(null) { val n = vm.c.meals.cook(e.id); vm.say(if (e.recipeId != null) "Preparada. " + plural(n, "ingrediente descontado", "ingredientes descontados") + " del inventario." else "Marcada como preparada.") }
                                    }) { Text("Preparada") }
                                },
                            )
                        }
                    }
                }
                1 -> LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (cookable.isNotEmpty()) item {
                        HomeCard(highlight = true) {
                            Text("Puedes preparar con lo que tienes", fontWeight = FontWeight.SemiBold)
                            Text(cookable.joinToString(", ") { it.name }, style = MaterialTheme.typography.bodySmall)
                        }
                    }
                    if (recipes.isEmpty()) item { EmptyState(Icons.Filled.MenuBook, "Sin recetas", "Crea recetas con ingredientes para calcular las compras de la semana y descontar el inventario al cocinar.") }
                    items(recipes, key = { it.id }) { r ->
                        ListRow(r.name, listOfNotNull(plural(r.servings, "porción", "porciones"), r.prepMinutes?.let { "$it min" }).joinToString(" · "), onClick = { vm.go(Route.Recipe(r.id)) })
                    }
                }
                2 -> LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val missing = needs.filter { it.missingMilli > 0 }
                    item {
                        HomeCard(highlight = true) {
                            Text("Ingredientes de las comidas planeadas", fontWeight = FontWeight.SemiBold)
                            Text(plural(needs.size, "ingrediente", "ingredientes") + " · " + (if (missing.isEmpty()) "todo disponible en el inventario" else plural(missing.size, "falta", "faltan") + " en el inventario"), style = MaterialTheme.typography.bodySmall)
                            if (missing.isNotEmpty()) TextButton(onClick = {
                                vm.run(null) { val l = vm.c.shopping.defaultList(); val n = vm.c.meals.addMissingToList(l.id, weekStart, weekStart.plusDays(6)); vm.say(plural(n, "ingrediente agregado", "ingredientes agregados") + " a “${l.name}”.") }
                            }) { Text("Agregar faltantes a compras") }
                        }
                    }
                    if (needs.isEmpty()) item { Text("Planea comidas con recetas para ver sus ingredientes.", color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    items(needs, key = { it.product.id + it.unit }) { n ->
                        ListRow(n.product.name, "Necesitas ${Qty.format(n.neededMilli)} ${n.unit} · tienes ${Qty.format(n.availableMilli)}",
                            trailing = if (n.missingMilli > 0) "Faltan ${Qty.format(n.missingMilli)}" else "OK",
                            trailingColor = if (n.missingMilli > 0) StatusColors.warning else StatusColors.success)
                    }
                }
            }
        }
    }
    planFor?.let { (day, entry) -> MealDialog(vm, day, entry, recipes) { planFor = null } }
    if (newRecipe) RecipeDialog(vm, null) { id -> newRecipe = false; id?.let { vm.go(Route.Recipe(it)) } }
}

@Composable
private fun MealDialog(vm: HomeViewModel, day: LocalDate, existing: MealPlanEntry?, recipes: List<Recipe>, onDismiss: () -> Unit) {
    var date by remember { mutableStateOf(Dates.parseIso(existing?.plannedOn) ?: day) }
    var slot by remember { mutableStateOf(existing?.slot ?: MealSlot.LUNCH) }
    var recipeId by remember { mutableStateOf(existing?.recipeId) }
    var note by remember { mutableStateOf(existing?.note.orEmpty()) }
    var servings by remember { mutableStateOf(existing?.servings?.toString().orEmpty()) }
    var status by remember { mutableStateOf(existing?.status ?: MealStatus.PLANNED) }
    FormDialog(if (existing == null) "Planear comida" else "Editar comida", onDismiss,
        onDelete = existing?.let { { vm.run(null, onDismiss) { vm.c.meals.deleteMeal(it.id) } } },
        onSave = {
            if (recipeId == null && note.isBlank()) return@FormDialog "Elige una receta o escribe la comida."
            val e = (existing ?: MealPlanEntry(householdId = vm.c.store.hid, plannedOn = date.toString(), slot = slot)).copy(
                plannedOn = date.toString(), slot = slot, recipeId = recipeId, note = note.ifBlank { null }, servings = servings.toIntOrNull(), status = status)
            vm.run(null, onDismiss) { vm.c.meals.saveMeal(e) }
            null
        }) {
        DateInput(date, { date = it ?: date }, "Día", clearable = false)
        Dropdown("Momento", MealSlot.entries.map { it to it.label }, slot, { slot = it })
        Dropdown("Receta", listOf<Pair<String?, String>>(null to "Sin receta (texto libre)") + recipes.map { it.id to it.name }, recipeId, { recipeId = it })
        TextInput(note, { note = it }, if (recipeId == null) "¿Qué se va a comer?" else "Nota (opcional)")
        NumberInput(servings, { servings = it }, "Porciones (vacío = las de la receta)")
        if (existing != null) Dropdown("Estado", MealStatus.entries.map { it to it.label }, status, { status = it })
    }
}

@Composable
private fun RecipeDialog(vm: HomeViewModel, existing: Recipe?, onDone: (String?) -> Unit) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var servings by remember { mutableStateOf((existing?.servings ?: 2).toString()) }
    var minutes by remember { mutableStateOf(existing?.prepMinutes?.toString().orEmpty()) }
    var instructions by remember { mutableStateOf(existing?.instructions.orEmpty()) }
    FormDialog(if (existing == null) "Nueva receta" else "Editar receta", { onDone(null) }, onSave = {
        if (name.isBlank()) return@FormDialog "Escribe el nombre."
        val s = servings.toIntOrNull()?.takeIf { it > 0 } ?: return@FormDialog "Las porciones deben ser mayores que cero."
        val r = (existing ?: Recipe(householdId = vm.c.store.hid, name = name)).copy(name = name.trim(), servings = s, prepMinutes = minutes.toIntOrNull(), instructions = instructions.ifBlank { null })
        vm.run(null, { onDone(r.id) }) { vm.c.meals.saveRecipe(r) }
        null
    }) {
        TextInput(name, { name = it }, "Nombre")
        NumberInput(servings, { servings = it }, "Porciones")
        NumberInput(minutes, { minutes = it }, "Minutos de preparación (opcional)")
        TextInput(instructions, { instructions = it }, "Preparación", singleLine = false, minLines = 4)
    }
}

@Composable
fun RecipeScreen(vm: HomeViewModel, recipeId: String) {
    val m = vm.c.meals
    val detail by vm.query(*m.tables, keys = arrayOf(recipeId), initial = null as RecipeDetail?) { m.recipe(recipeId) }
    var edit by remember { mutableStateOf(false) }
    var addIngredient by remember { mutableStateOf(false) }
    var delete by remember { mutableStateOf(false) }
    val d = detail ?: return
    ScreenScaffold(d.recipe.name, onBack = vm.backAction, subtitle = plural(d.recipe.servings, "porción", "porciones") + (d.recipe.prepMinutes?.let { " · $it min" } ?: ""), actions = {
        IconButton(onClick = { edit = true }) { Icon(Icons.Filled.Edit, "Editar receta") }
        IconButton(onClick = { delete = true }) { Icon(Icons.Filled.DeleteOutline, "Eliminar receta") }
    }, fab = { AddFab("Ingrediente") { addIngredient = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            item { SectionTitle("Ingredientes") }
            if (d.ingredients.isEmpty()) item { Text("Agrega los ingredientes con cantidad y unidad.", color = MaterialTheme.colorScheme.onSurfaceVariant) }
            items(d.ingredients, key = { it.ingredient.id }) { row ->
                ListRow(row.product.name, if (row.ingredient.optional) "Opcional" else null, "${Qty.format(row.ingredient.quantityMilli)} ${row.ingredient.unit}",
                    actions = { IconButton(onClick = { vm.run(null) { m.deleteIngredient(row.ingredient.id) } }) { Icon(Icons.Filled.Close, "Quitar ${row.product.name}") } })
            }
            d.recipe.instructions?.let { text ->
                item { SectionTitle("Preparación") }
                item { HomeCard { Text(text) } }
            }
        }
    }
    if (edit) RecipeDialog(vm, d.recipe) { edit = false }
    if (delete) ConfirmDialog("Eliminar receta", "Se eliminará “${d.recipe.name}”.", onDismiss = { delete = false }) { vm.run("Receta eliminada.", vm::back) { m.deleteRecipe(recipeId) } }
    if (addIngredient) {
        var name by remember { mutableStateOf("") }
        var qty by remember { mutableStateOf("1") }
        var unit by remember { mutableStateOf("un") }
        var optional by remember { mutableStateOf(false) }
        FormDialog("Agregar ingrediente", { addIngredient = false }, saveLabel = "Agregar", onSave = {
            if (name.isBlank()) return@FormDialog "Escribe el ingrediente."
            val q = Qty.parse(qty)?.takeIf { it > 0 } ?: return@FormDialog "La cantidad no es válida."
            vm.run(null, { addIngredient = false }) { m.addIngredient(recipeId, name, q, unit, optional) }
            null
        }) {
            TextInput(name, { name = it }, "Ingrediente")
            QtyInput(qty, { qty = it }, unit, { unit = it })
            SwitchRow("Opcional", optional, { optional = it }, "No se cuenta para compras")
        }
    }
}
