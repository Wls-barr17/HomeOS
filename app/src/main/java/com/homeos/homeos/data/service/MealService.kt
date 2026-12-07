package com.homeos.homeos.data.service

import com.homeos.homeos.core.tr
import com.homeos.homeos.core.Qty
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.*
import java.time.LocalDate

data class IngredientRow(val ingredient: RecipeIngredient, val product: Product)
data class RecipeDetail(val recipe: Recipe, val ingredients: List<IngredientRow>)
data class Need(val product: Product, val unit: String, val neededMilli: Long, val availableMilli: Long) {
    val missingMilli: Long get() = (neededMilli - availableMilli).coerceAtLeast(0)
}

class MealService(private val store: Store, private val inventory: InventoryService, private val shopping: ShoppingService) {
    val tables = arrayOf("recipe", "recipe_ingredient", "meal_plan_entry", "product", "inventory_item")

    fun recipes() = store.list(T.recipe, order = "name COLLATE NOCASE")
    fun recipe(id: String): RecipeDetail? {
        val r = store.get(T.recipe, id) ?: return null
        val products = inventory.products().associateBy { it.id }
        return RecipeDetail(r, store.list(T.ingredient, "recipe_id = ?", listOf(id)).mapNotNull { i -> products[i.productId]?.let { IngredientRow(i, it) } })
    }

    fun saveRecipe(r: Recipe) = store.save(T.recipe, r)
    fun deleteRecipe(id: String) = store.tx {
        store.list(T.ingredient, "recipe_id = ?", listOf(id)).forEach { store.softDelete("recipe_ingredient", it.id) }
        store.softDelete("recipe", id)
    }

    fun addIngredient(recipeId: String, productName: String, qtyMilli: Long, unit: String, optional: Boolean = false) = store.tx {
        val p = inventory.productNamed(productName, unit)
        store.save(T.ingredient, RecipeIngredient(householdId = store.hid, recipeId = recipeId, productId = p.id, quantityMilli = qtyMilli, unit = unit, optional = optional))
    }
    fun deleteIngredient(id: String) = store.softDelete("recipe_ingredient", id)

    fun week(start: LocalDate): List<MealPlanEntry> =
        store.list(T.meal, "planned_on BETWEEN ? AND ?", listOf(start.toString(), start.plusDays(6).toString()), "planned_on, CASE slot WHEN 'BREAKFAST' THEN 0 WHEN 'LUNCH' THEN 1 WHEN 'DINNER' THEN 2 ELSE 3 END")
    fun mealsOn(date: String) = store.list(T.meal, "planned_on = ?", listOf(date))

    fun saveMeal(m: MealPlanEntry): MealPlanEntry {
        require(m.recipeId != null || !m.note.isNullOrBlank()) { tr("Elige una receta o escribe la comida.", "Choose a recipe or type the meal.") }
        return store.save(T.meal, m)
    }
    fun deleteMeal(id: String) = store.softDelete("meal_plan_entry", id)

    /** Ingredient totals for planned meals in a range, against current inventory (same unit only). */
    fun needs(from: LocalDate, to: LocalDate): List<Need> {
        val meals = store.list(T.meal, "planned_on BETWEEN ? AND ? AND status = 'PLANNED' AND recipe_id IS NOT NULL", listOf(from.toString(), to.toString()))
        val totals = linkedMapOf<Pair<String, String>, Long>()
        val products = inventory.products().associateBy { it.id }
        meals.forEach { m ->
            val detail = recipe(m.recipeId!!) ?: return@forEach
            val factor = (m.servings ?: detail.recipe.servings).toDouble() / detail.recipe.servings
            detail.ingredients.filter { !it.ingredient.optional }.forEach { row ->
                val key = row.ingredient.productId to row.ingredient.unit
                totals[key] = (totals[key] ?: 0) + (row.ingredient.quantityMilli * factor).toLong()
            }
        }
        return totals.mapNotNull { (key, needed) ->
            products[key.first]?.let { Need(it, key.second, needed, inventory.available(key.first, key.second)) }
        }.sortedBy { it.product.name.lowercase() }
    }

    /** A6: adds what is missing for the planned meals to a shopping list. */
    fun addMissingToList(listId: String, from: LocalDate, to: LocalDate): Int = store.tx {
        val missing = needs(from, to).filter { it.missingMilli > 0 }
        missing.forEach { shopping.addItem(listId, it.product.name, it.missingMilli, it.unit, origin = ItemOrigin.MEAL_PLAN) }
        if (missing.isNotEmpty()) store.logAutomation("shopping_list", listId, if (missing.size == 1) tr("1 ingrediente del plan de comidas agregado a la lista", "1 meal plan ingredient added to the list") else tr("${missing.size} ingredientes del plan de comidas agregados a la lista", "${missing.size} meal plan ingredients added to the list"))
        missing.size
    }

    /** A7: marks a meal as cooked and consumes its ingredients from inventory. Returns consumed ingredient count. */
    fun cook(mealId: String): Int = store.tx {
        val m = store.get(T.meal, mealId) ?: return@tx 0
        store.save(T.meal, m.copy(status = MealStatus.COOKED), tr("Comida preparada", "Meal cooked"))
        val detail = m.recipeId?.let { recipe(it) } ?: return@tx 0
        val factor = (m.servings ?: detail.recipe.servings).toDouble() / detail.recipe.servings
        var count = 0
        detail.ingredients.forEach { row ->
            val consumed = inventory.consume(row.product.id, (row.ingredient.quantityMilli * factor).toLong(), row.ingredient.unit, MovementReason.MEAL, "MEAL", m.id)
            if (consumed > 0) count++
        }
        store.logAutomation("meal_plan_entry", m.id, if (count == 1) tr("Se descontó 1 ingrediente de “${detail.recipe.name}” del inventario", "1 ingredient of “${detail.recipe.name}” deducted from inventory") else tr("Se descontaron $count ingredientes de “${detail.recipe.name}” del inventario", "$count ingredients of “${detail.recipe.name}” deducted from inventory"))
        count
    }

    /** Recipes that can be cooked with current stock (all required ingredients available). */
    fun cookableNow(): List<Recipe> = recipes().filter { r ->
        val d = recipe(r.id) ?: return@filter false
        d.ingredients.isNotEmpty() && d.ingredients.filter { !it.ingredient.optional }.all {
            inventory.available(it.product.id, it.ingredient.unit) >= it.ingredient.quantityMilli
        }
    }

    fun describe(row: IngredientRow) = "${Qty.format(row.ingredient.quantityMilli)} ${row.ingredient.unit} ${row.product.name}"
}
