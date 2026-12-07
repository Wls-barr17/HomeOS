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

    ScreenScaffold(tr("Comidas", "Meals"), onBack = vm.backAction, fab = {
        if (tab == 0) AddFab(tr("Comida", "Meal")) { planFor = Dates.today().let { if (it.isBefore(weekStart) || it.isAfter(weekStart.plusDays(6))) weekStart else it } to null }
        else if (tab == 1) AddFab(tr("Receta", "Recipe")) { newRecipe = true }
    }) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            Tabs(listOf(tr("Semana", "Week"), tr("Recetas", "Recipes"), tr("Ingredientes", "Ingredients")), tab) { tab = it }
            if (tab != 1) Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { weekStart = weekStart.minusWeeks(1) }) { Icon(Icons.Filled.ChevronLeft, tr("Semana anterior", "Previous week")) }
                Text("${Dates.show(weekStart)} – ${Dates.show(weekStart.plusDays(6))}", Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center, fontWeight = FontWeight.SemiBold)
                IconButton(onClick = { weekStart = weekStart.plusWeeks(1) }) { Icon(Icons.Filled.ChevronRight, tr("Semana siguiente", "Next week")) }
            }
            when (tab) {
                0 -> LazyColumn(contentPadding = PaddingValues(16.dp, 4.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    (0..6).map { weekStart.plusDays(it.toLong()) }.forEach { day ->
                        item {
                            SectionTitle(Dates.showShort(day) + if (day == Dates.today()) tr(" · hoy", " · today") else "", action = {
                                IconButton(onClick = { planFor = day to null }) { Icon(Icons.Filled.Add, tr("Agregar comida", "Add meal")) }
                            })
                        }
                        val meals = week.filter { it.plannedOn == day.toString() }
                        if (meals.isEmpty()) item { Text(tr("Sin comidas planeadas", "No meals planned"), color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall) }
                        items(meals, key = { it.id }) { e ->
                            ListRow(
                                e.recipeId?.let(byId::get)?.name ?: e.note.orEmpty(),
                                listOfNotNull(e.slot.label, e.servings?.let { plural(it, tr("porción", "serving"), tr("porciones", "servings")) }, e.status.label).joinToString(" · "),
                                dot = when (e.status) { MealStatus.COOKED -> StatusColors.success; MealStatus.SKIPPED -> StatusColors.muted; else -> StatusColors.info },
                                muted = e.status != MealStatus.PLANNED, onClick = { planFor = day to e },
                                actions = {
                                    if (e.status == MealStatus.PLANNED) TextButton(onClick = {
                                        vm.run(null) { val n = vm.c.meals.cook(e.id); vm.say(if (e.recipeId != null) tr("Preparada. ", "Cooked. ") + plural(n, tr("ingrediente descontado", "ingredient"), tr("ingredientes descontados", "ingredients")) + tr(" del inventario.", " deducted from inventory.") else tr("Marcada como preparada.", "Marked as cooked.")) }
                                    }) { Text(tr("Preparada", "Mark cooked")) }
                                },
                            )
                        }
                    }
                }
                1 -> LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (cookable.isNotEmpty()) item {
                        HomeCard(highlight = true) {
                            Text(tr("Puedes preparar con lo que tienes", "You can cook with what you have"), fontWeight = FontWeight.SemiBold)
                            Text(cookable.joinToString(", ") { it.name }, style = MaterialTheme.typography.bodySmall)
                        }
                    }
                    if (recipes.isEmpty()) item { EmptyState(Icons.Filled.MenuBook, tr("Sin recetas", "No recipes"), tr("Crea recetas con ingredientes para calcular las compras de la semana y descontar el inventario al cocinar.", "Add recipes with ingredients to plan the week's shopping and deduct inventory when you cook.")) }
                    items(recipes, key = { it.id }) { r ->
                        ListRow(r.name, listOfNotNull(plural(r.servings, tr("porción", "serving"), tr("porciones", "servings")), r.prepMinutes?.let { "$it min" }).joinToString(" · "), onClick = { vm.go(Route.Recipe(r.id)) })
                    }
                }
                2 -> LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val missing = needs.filter { it.missingMilli > 0 }
                    item {
                        HomeCard(highlight = true) {
                            Text(tr("Ingredientes de las comidas planeadas", "Ingredients for planned meals"), fontWeight = FontWeight.SemiBold)
                            Text(plural(needs.size, tr("ingrediente", "ingredient"), tr("ingredientes", "ingredients")) + " · " + (if (missing.isEmpty()) tr("todo disponible en el inventario", "all in stock") else plural(missing.size, tr("falta", "missing"), tr("faltan", "missing")) + tr(" en el inventario", " from inventory")), style = MaterialTheme.typography.bodySmall)
                            if (missing.isNotEmpty()) TextButton(onClick = {
                                vm.run(null) { val l = vm.c.shopping.defaultList(); val n = vm.c.meals.addMissingToList(l.id, weekStart, weekStart.plusDays(6)); vm.say(plural(n, tr("ingrediente agregado", "ingredient added"), tr("ingredientes agregados", "ingredients added")) + tr(" a “${l.name}”.", " to “${l.name}”.")) }
                            }) { Text(tr("Agregar faltantes a compras", "Add missing to shopping")) }
                        }
                    }
                    if (needs.isEmpty()) item { Text(tr("Planea comidas con recetas para ver sus ingredientes.", "Plan meals with recipes to see their ingredients."), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    items(needs, key = { it.product.id + it.unit }) { n ->
                        ListRow(n.product.name, tr("Necesitas ${Qty.format(n.neededMilli)} ${Qty.unitLabel(n.unit)} · tienes ${Qty.format(n.availableMilli)}", "Need ${Qty.format(n.neededMilli)} ${Qty.unitLabel(n.unit)} · have ${Qty.format(n.availableMilli)}"),
                            trailing = if (n.missingMilli > 0) tr("Faltan ${Qty.format(n.missingMilli)}", "Missing ${Qty.format(n.missingMilli)}") else "OK",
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
    FormDialog(if (existing == null) tr("Planear comida", "Plan meal") else tr("Editar comida", "Edit meal"), onDismiss,
        onDelete = existing?.let { { vm.run(null, onDismiss) { vm.c.meals.deleteMeal(it.id) } } },
        onSave = {
            if (recipeId == null && note.isBlank()) return@FormDialog tr("Elige una receta o escribe la comida.", "Pick a recipe or describe the meal.")
            val e = (existing ?: MealPlanEntry(householdId = vm.c.store.hid, plannedOn = date.toString(), slot = slot)).copy(
                plannedOn = date.toString(), slot = slot, recipeId = recipeId, note = note.ifBlank { null }, servings = servings.toIntOrNull(), status = status)
            vm.run(null, onDismiss) { vm.c.meals.saveMeal(e) }
            null
        }) {
        DateInput(date, { date = it ?: date }, tr("Día", "Day"), clearable = false)
        Dropdown(tr("Momento", "Meal"), MealSlot.entries.map { it to it.label }, slot, { slot = it })
        Dropdown(tr("Receta", "Recipe"), listOf<Pair<String?, String>>(null to tr("Sin receta (texto libre)", "No recipe (free text)")) + recipes.map { it.id to it.name }, recipeId, { recipeId = it })
        TextInput(note, { note = it }, if (recipeId == null) tr("¿Qué se va a comer?", "What's on the menu?") else tr("Nota (opcional)", "Note (optional)"))
        NumberInput(servings, { servings = it }, tr("Porciones (vacío = las de la receta)", "Servings (blank = recipe default)"))
        if (existing != null) Dropdown(tr("Estado", "Status"), MealStatus.entries.map { it to it.label }, status, { status = it })
    }
}

@Composable
private fun RecipeDialog(vm: HomeViewModel, existing: Recipe?, onDone: (String?) -> Unit) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var servings by remember { mutableStateOf((existing?.servings ?: 2).toString()) }
    var minutes by remember { mutableStateOf(existing?.prepMinutes?.toString().orEmpty()) }
    var instructions by remember { mutableStateOf(existing?.instructions.orEmpty()) }
    FormDialog(if (existing == null) tr("Nueva receta", "New recipe") else tr("Editar receta", "Edit recipe"), { onDone(null) }, onSave = {
        if (name.isBlank()) return@FormDialog tr("Escribe el nombre.", "Enter a name.")
        val s = servings.toIntOrNull()?.takeIf { it > 0 } ?: return@FormDialog tr("Las porciones deben ser mayores que cero.", "Servings must be greater than zero.")
        val r = (existing ?: Recipe(householdId = vm.c.store.hid, name = name)).copy(name = name.trim(), servings = s, prepMinutes = minutes.toIntOrNull(), instructions = instructions.ifBlank { null })
        vm.run(null, { onDone(r.id) }) { vm.c.meals.saveRecipe(r) }
        null
    }) {
        TextInput(name, { name = it }, tr("Nombre", "Name"))
        NumberInput(servings, { servings = it }, tr("Porciones", "Servings"))
        NumberInput(minutes, { minutes = it }, tr("Minutos de preparación (opcional)", "Prep time in minutes (optional)"))
        TextInput(instructions, { instructions = it }, tr("Preparación", "Instructions"), singleLine = false, minLines = 4)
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
    ScreenScaffold(d.recipe.name, onBack = vm.backAction, subtitle = plural(d.recipe.servings, tr("porción", "serving"), tr("porciones", "servings")) + (d.recipe.prepMinutes?.let { " · $it min" } ?: ""), actions = {
        IconButton(onClick = { edit = true }) { Icon(Icons.Filled.Edit, tr("Editar receta", "Edit recipe")) }
        IconButton(onClick = { delete = true }) { Icon(Icons.Filled.DeleteOutline, tr("Eliminar receta", "Delete recipe")) }
    }, fab = { AddFab(tr("Ingrediente", "Ingredient")) { addIngredient = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            item { SectionTitle(tr("Ingredientes", "Ingredients")) }
            if (d.ingredients.isEmpty()) item { Text(tr("Agrega los ingredientes con cantidad y unidad.", "Add ingredients with quantity and unit."), color = MaterialTheme.colorScheme.onSurfaceVariant) }
            items(d.ingredients, key = { it.ingredient.id }) { row ->
                ListRow(row.product.name, if (row.ingredient.optional) tr("Opcional", "Optional") else null, "${Qty.format(row.ingredient.quantityMilli)} ${Qty.unitLabel(row.ingredient.unit)}",
                    actions = { IconButton(onClick = { vm.run(null) { m.deleteIngredient(row.ingredient.id) } }) { Icon(Icons.Filled.Close, tr("Quitar ${row.product.name}", "Remove ${row.product.name}")) } })
            }
            d.recipe.instructions?.let { text ->
                item { SectionTitle(tr("Preparación", "Instructions")) }
                item { HomeCard { Text(text) } }
            }
        }
    }
    if (edit) RecipeDialog(vm, d.recipe) { edit = false }
    if (delete) ConfirmDialog(tr("Eliminar receta", "Delete recipe"), tr("Se eliminará “${d.recipe.name}”.", "“${d.recipe.name}” will be deleted."), onDismiss = { delete = false }) { vm.run(tr("Receta eliminada.", "Recipe deleted."), vm::back) { m.deleteRecipe(recipeId) } }
    if (addIngredient) {
        var name by remember { mutableStateOf("") }
        var qty by remember { mutableStateOf("1") }
        var unit by remember { mutableStateOf(Qty.DEFAULT_UNIT) }
        var optional by remember { mutableStateOf(false) }
        FormDialog(tr("Agregar ingrediente", "Add ingredient"), { addIngredient = false }, saveLabel = tr("Agregar", "Add"), onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe el ingrediente.", "Enter an ingredient.")
            val q = Qty.parse(qty)?.takeIf { it > 0 } ?: return@FormDialog tr("La cantidad no es válida.", "Invalid quantity.")
            vm.run(null, { addIngredient = false }) { m.addIngredient(recipeId, name, q, unit, optional) }
            null
        }) {
            TextInput(name, { name = it }, tr("Ingrediente", "Ingredient"))
            QtyInput(qty, { qty = it }, unit, { unit = it })
            SwitchRow(tr("Opcional", "Optional"), optional, { optional = it }, tr("No se cuenta para compras", "Not counted for shopping"))
        }
    }
}
