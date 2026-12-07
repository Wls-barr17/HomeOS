import Foundation

public struct IngredientRow: Equatable, Identifiable, Sendable {
    public let ingredient: RecipeIngredient, product: Product
    public var id: String { ingredient.id }
}
public struct RecipeDetail: Equatable, Sendable {
    public let recipe: Recipe, ingredients: [IngredientRow]
}
public struct Need: Equatable, Identifiable, Sendable {
    public let product: Product, unit: String, neededMilli: Int64, availableMilli: Int64
    public var id: String { product.id + "|" + unit }
    public var missingMilli: Int64 { max(neededMilli - availableMilli, 0) }
}

public final class MealService {
    let store: Store
    let inventory: InventoryService
    let shopping: ShoppingService
    public let tables: Set<String> = ["recipe", "recipe_ingredient", "meal_plan_entry", "product", "inventory_item"]

    public init(store: Store, inventory: InventoryService, shopping: ShoppingService) {
        self.store = store; self.inventory = inventory; self.shopping = shopping
    }

    public func recipes() throws -> [Recipe] { try store.list(Recipe.self, order: "name COLLATE NOCASE") }

    public func recipe(_ id: String) throws -> RecipeDetail? {
        guard let r = try store.get(Recipe.self, id) else { return nil }
        let products = Dictionary(try inventory.products().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = try store.list(RecipeIngredient.self, "recipe_id = ?", [id]).compactMap { i in products[i.productId].map { IngredientRow(ingredient: i, product: $0) } }
        return RecipeDetail(recipe: r, ingredients: rows)
    }

    @discardableResult public func saveRecipe(_ r: Recipe) throws -> Recipe { try store.save(r) }
    public func deleteRecipe(_ id: String) throws {
        try store.tx {
            for i in try store.list(RecipeIngredient.self, "recipe_id = ?", [id]) { try store.softDelete("recipe_ingredient", i.id) }
            try store.softDelete("recipe", id)
        }
    }

    @discardableResult
    public func addIngredient(_ recipeId: String, _ productName: String, _ qtyMilli: Int64, _ unit: String, optional: Bool = false) throws -> RecipeIngredient {
        try store.tx {
            let p = try inventory.productNamed(productName, unit: unit)
            return try store.save(RecipeIngredient(householdId: try store.hid, recipeId: recipeId, productId: p.id, quantityMilli: qtyMilli, unit: unit, optional: optional))
        }
    }
    public func deleteIngredient(_ id: String) throws { try store.softDelete("recipe_ingredient", id) }

    public func week(_ start: LocalDate) throws -> [MealPlanEntry] {
        try store.list(MealPlanEntry.self, "planned_on BETWEEN ? AND ?", [start.iso, start.plusDays(6).iso],
                       order: "planned_on, CASE slot WHEN 'BREAKFAST' THEN 0 WHEN 'LUNCH' THEN 1 WHEN 'DINNER' THEN 2 ELSE 3 END")
    }
    public func mealsOn(_ date: String) throws -> [MealPlanEntry] { try store.list(MealPlanEntry.self, "planned_on = ?", [date]) }

    @discardableResult
    public func saveMeal(_ m: MealPlanEntry) throws -> MealPlanEntry {
        let hasNote = !(m.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        try require(m.recipeId != nil || hasNote, tr("Elige una receta o escribe la comida.", "Choose a recipe or type the meal."))
        return try store.save(m)
    }
    public func deleteMeal(_ id: String) throws { try store.softDelete("meal_plan_entry", id) }

    /// Ingredient totals for planned meals in a range, against current inventory (same unit only).
    public func needs(_ from: LocalDate, _ to: LocalDate) throws -> [Need] {
        let meals = try store.list(MealPlanEntry.self, "planned_on BETWEEN ? AND ? AND status = 'PLANNED' AND recipe_id IS NOT NULL", [from.iso, to.iso])
        var keys: [String] = []
        var totals: [String: (productId: String, unit: String, qty: Int64)] = [:]
        let products = Dictionary(try inventory.products().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for m in meals {
            guard let detail = try recipe(m.recipeId!) else { continue }
            let factor = Double(m.servings ?? detail.recipe.servings) / Double(detail.recipe.servings)
            for row in detail.ingredients where !row.ingredient.optional {
                let key = row.ingredient.productId + "\u{1}" + row.ingredient.unit
                if totals[key] == nil { keys.append(key); totals[key] = (row.ingredient.productId, row.ingredient.unit, 0) }
                totals[key]!.qty += Int64(Double(row.ingredient.quantityMilli) * factor)
            }
        }
        return try keys.compactMap { key -> Need? in
            let t = totals[key]!
            guard let p = products[t.productId] else { return nil }
            return Need(product: p, unit: t.unit, neededMilli: t.qty, availableMilli: try inventory.available(t.productId, t.unit))
        }.sorted { $0.product.name.lowercased() < $1.product.name.lowercased() }
    }

    /// A6: adds what is missing for the planned meals to a shopping list.
    @discardableResult
    public func addMissingToList(_ listId: String, _ from: LocalDate, _ to: LocalDate) throws -> Int {
        try store.tx {
            let missing = try needs(from, to).filter { $0.missingMilli > 0 }
            for n in missing { try shopping.addItem(listId, n.product.name, n.missingMilli, n.unit, origin: .MEAL_PLAN) }
            if !missing.isEmpty {
                try store.logAutomation("shopping_list", listId, missing.count == 1
                    ? tr("1 ingrediente del plan de comidas agregado a la lista", "1 meal plan ingredient added to the list")
                    : tr("\(missing.count) ingredientes del plan de comidas agregados a la lista", "\(missing.count) meal plan ingredients added to the list"))
            }
            return missing.count
        }
    }

    /// A7: marks a meal as cooked and consumes its ingredients from inventory. Returns consumed ingredient count.
    @discardableResult
    public func cook(_ mealId: String) throws -> Int {
        try store.tx {
            guard var m = try store.get(MealPlanEntry.self, mealId) else { return 0 }
            m.status = .COOKED
            try store.save(m, activity: tr("Comida preparada", "Meal cooked"))
            guard let recipeId = m.recipeId, let detail = try recipe(recipeId) else { return 0 }
            let factor = Double(m.servings ?? detail.recipe.servings) / Double(detail.recipe.servings)
            var count = 0
            for row in detail.ingredients {
                let consumed = try inventory.consume(row.product.id, Int64(Double(row.ingredient.quantityMilli) * factor), row.ingredient.unit, .MEAL,
                                                     sourceType: "MEAL", sourceId: m.id)
                if consumed > 0 { count += 1 }
            }
            let name = detail.recipe.name
            try store.logAutomation("meal_plan_entry", m.id, count == 1
                ? tr("Se descontó 1 ingrediente de “\(name)” del inventario", "1 ingredient of “\(name)” deducted from inventory")
                : tr("Se descontaron \(count) ingredientes de “\(name)” del inventario", "\(count) ingredients of “\(name)” deducted from inventory"))
            return count
        }
    }

    /// Recipes that can be cooked with current stock (all required ingredients available).
    public func cookableNow() throws -> [Recipe] {
        try recipes().filter { r in
            guard let d = try recipe(r.id), !d.ingredients.isEmpty else { return false }
            for row in d.ingredients where !row.ingredient.optional {
                if try inventory.available(row.product.id, row.ingredient.unit) < row.ingredient.quantityMilli { return false }
            }
            return true
        }
    }

    public func describe(_ row: IngredientRow) -> String { "\(Qty.format(row.ingredient.quantityMilli)) \(row.ingredient.unit) \(row.product.name)" }
}
