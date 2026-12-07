package com.homeos.homeos.data.db

import com.homeos.homeos.core.tr
import android.content.ContentValues
import android.database.Cursor
import com.homeos.homeos.domain.*

/** Maps a model to/from one SQLite table. Bookkeeping columns are owned by [Store]. */
abstract class Table<T : Any>(val name: String) {
    abstract fun id(e: T): String
    abstract fun write(e: T, v: ContentValues)
    abstract fun read(c: Cursor): T
    open fun label(e: T): String = name
}

// ───── Cursor / ContentValues helpers ─────
fun Cursor.s(col: String): String = getString(getColumnIndexOrThrow(col))
fun Cursor.sn(col: String): String? = getColumnIndexOrThrow(col).let { if (isNull(it)) null else getString(it) }
fun Cursor.l(col: String): Long = getLong(getColumnIndexOrThrow(col))
fun Cursor.ln(col: String): Long? = getColumnIndexOrThrow(col).let { if (isNull(it)) null else getLong(it) }
fun Cursor.i(col: String): Int = getInt(getColumnIndexOrThrow(col))
fun Cursor.inn(col: String): Int? = getColumnIndexOrThrow(col).let { if (isNull(it)) null else getInt(it) }
fun Cursor.b(col: String): Boolean = getInt(getColumnIndexOrThrow(col)) != 0
inline fun <reified E : Enum<E>> Cursor.e(col: String, fallback: E): E = runCatching { enumValueOf<E>(s(col)) }.getOrDefault(fallback)
inline fun <reified E : Enum<E>> Cursor.en(col: String): E? = sn(col)?.let { v -> runCatching { enumValueOf<E>(v) }.getOrNull() }

fun ContentValues.put(key: String, value: Any?) {
    when (value) {
        null -> putNull(key)
        is String -> put(key, value)
        is Long -> put(key, value)
        is Int -> put(key, value)
        is Boolean -> put(key, if (value) 1 else 0)
        is Enum<*> -> put(key, value.name)
        else -> error("Unsupported type for $key")
    }
}

private inline fun <T : Any> table(name: String, crossinline id: (T) -> String, crossinline label: (T) -> String, crossinline w: ContentValues.(T) -> Unit, crossinline r: Cursor.() -> T) =
    object : Table<T>(name) {
        override fun id(e: T) = id(e)
        override fun label(e: T) = label(e)
        override fun write(e: T, v: ContentValues) = v.w(e)
        override fun read(c: Cursor) = c.r()
    }

object T {
    val account = table<Account>("account", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("type", it.type)
        put("opening_balance_minor", it.openingBalanceMinor); put("archived", it.archived)
    }) { Account(s("id"), s("household_id"), s("name"), e("type", AccountType.CASH), l("opening_balance_minor"), b("archived")) }

    val category = table<Category>("category", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("kind", it.kind)
        put("color", it.color); put("is_default", it.isDefault); put("archived", it.archived)
    }) { Category(s("id"), s("household_id"), s("name"), e("kind", CategoryKind.EXPENSE), sn("color"), b("is_default"), b("archived")) }

    val txn = table<Txn>("fin_transaction", { it.id }, { it.description ?: it.type.label }, {
        put("id", it.id); put("household_id", it.householdId); put("type", it.type); put("amount_minor", it.amountMinor)
        put("account_id", it.accountId); put("to_account_id", it.toAccountId); put("category_id", it.categoryId)
        put("occurred_on", it.occurredOn); put("description", it.description); put("merchant", it.merchant)
        put("bill_id", it.billId); put("bill_due_on", it.billDueOn); put("shopping_list_id", it.shoppingListId)
        put("source_type", it.sourceType); put("source_id", it.sourceId); put("tax_deductible", it.taxDeductible)
    }) {
        Txn(s("id"), s("household_id"), e("type", TxnType.EXPENSE), l("amount_minor"), s("account_id"), sn("to_account_id"),
            sn("category_id"), s("occurred_on"), sn("description"), sn("merchant"), sn("bill_id"), sn("bill_due_on"),
            sn("shopping_list_id"), sn("source_type"), sn("source_id"), b("tax_deductible"))
    }

    val budget = table<Budget>("budget", { it.id }, { tr("Presupuesto ${it.month}", "Budget ${it.month}") }, {
        put("id", it.id); put("household_id", it.householdId); put("month", it.month); put("category_id", it.categoryId); put("limit_minor", it.limitMinor)
    }) { Budget(s("id"), s("household_id"), s("month"), s("category_id"), l("limit_minor")) }

    val bill = table<Bill>("bill", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("payee", it.payee)
        put("category_id", it.categoryId); put("account_id", it.accountId); put("expected_amount_minor", it.expectedAmountMinor)
        put("recurrence_rule", it.recurrenceRule); put("next_due_on", it.nextDueOn); put("remind_days_before", it.remindDaysBefore)
        put("autopay", it.autopay); put("active", it.active)
    }) {
        Bill(s("id"), s("household_id"), s("name"), sn("payee"), sn("category_id"), sn("account_id"), ln("expected_amount_minor"),
            sn("recurrence_rule"), s("next_due_on"), i("remind_days_before"), b("autopay"), b("active"))
    }

    val goal = table<SavingsGoal>("savings_goal", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("target_minor", it.targetMinor)
        put("target_date", it.targetDate); put("account_id", it.accountId)
    }) { SavingsGoal(s("id"), s("household_id"), s("name"), l("target_minor"), sn("target_date"), sn("account_id")) }

    val product = table<Product>("product", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("default_unit", it.defaultUnit)
        put("category", it.category); put("barcode", it.barcode)
    }) { Product(s("id"), s("household_id"), s("name"), s("default_unit"), sn("category"), sn("barcode")) }

    val location = table<StorageLocation>("storage_location", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("sort_order", it.sortOrder)
    }) { StorageLocation(s("id"), s("household_id"), s("name"), i("sort_order")) }

    val inventory = table<InventoryItem>("inventory_item", { it.id }, { tr("Existencia", "Stock item") }, {
        put("id", it.id); put("household_id", it.householdId); put("product_id", it.productId); put("location_id", it.locationId)
        put("quantity_milli", it.quantityMilli); put("unit", it.unit); put("min_quantity_milli", it.minQuantityMilli)
        put("expires_on", it.expiresOn); put("opened_on", it.openedOn)
    }) {
        InventoryItem(s("id"), s("household_id"), s("product_id"), sn("location_id"), l("quantity_milli"), s("unit"),
            ln("min_quantity_milli"), sn("expires_on"), sn("opened_on"))
    }

    val movement = table<InventoryMovement>("inventory_movement", { it.id }, { it.reason.label }, {
        put("id", it.id); put("household_id", it.householdId); put("inventory_item_id", it.inventoryItemId); put("delta_milli", it.deltaMilli)
        put("reason", it.reason); put("source_type", it.sourceType); put("source_id", it.sourceId); put("occurred_at", it.occurredAt)
    }) {
        InventoryMovement(s("id"), s("household_id"), s("inventory_item_id"), l("delta_milli"), e("reason", MovementReason.ADJUST),
            sn("source_type"), sn("source_id"), l("occurred_at"))
    }

    val list = table<ShoppingList>("shopping_list", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("store_name", it.storeName)
        put("status", it.status); put("completed_at", it.completedAt)
    }) { ShoppingList(s("id"), s("household_id"), s("name"), sn("store_name"), e("status", ListStatus.ACTIVE), ln("completed_at")) }

    val item = table<ShoppingItem>("shopping_item", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("list_id", it.listId); put("product_id", it.productId)
        put("name", it.name); put("quantity_milli", it.quantityMilli); put("unit", it.unit); put("priority", it.priority)
        put("estimated_price_minor", it.estimatedPriceMinor); put("actual_price_minor", it.actualPriceMinor)
        put("status", it.status); put("origin", it.origin); put("purchased_at", it.purchasedAt); put("sort_order", it.sortOrder)
    }) {
        ShoppingItem(s("id"), s("household_id"), s("list_id"), sn("product_id"), s("name"), l("quantity_milli"), s("unit"),
            e("priority", Priority.NORMAL), ln("estimated_price_minor"), ln("actual_price_minor"), e("status", ItemStatus.PENDING),
            e("origin", ItemOrigin.MANUAL), ln("purchased_at"), i("sort_order"))
    }

    val task = table<HomeTask>("task", { it.id }, { it.title }, {
        put("id", it.id); put("household_id", it.householdId); put("series_id", it.seriesId); put("title", it.title)
        put("description", it.description); put("area", it.area); put("priority", it.priority); put("status", it.status)
        put("due_on", it.dueOn); put("due_time", it.dueTime); put("recurrence_rule", it.recurrenceRule)
        put("assignee_key", it.assigneeKey); put("completed_at", it.completedAt)
    }) {
        HomeTask(s("id"), s("household_id"), sn("series_id"), s("title"), sn("description"), sn("area"), e("priority", Priority.NORMAL),
            e("status", TaskStatus.TODO), sn("due_on"), sn("due_time"), sn("recurrence_rule"), sn("assignee_key"), ln("completed_at"))
    }

    val reminder = table<Reminder>("reminder", { it.id }, { it.title }, {
        put("id", it.id); put("household_id", it.householdId); put("title", it.title); put("body", it.body)
        put("remind_at", it.remindAt); put("recurrence_rule", it.recurrenceRule); put("source_type", it.sourceType)
        put("source_id", it.sourceId); put("active", it.active)
    }) {
        Reminder(s("id"), s("household_id"), s("title"), sn("body"), l("remind_at"), sn("recurrence_rule"), en<SourceType>("source_type"),
            sn("source_id"), b("active"))
    }

    val recipe = table<Recipe>("recipe", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("servings", it.servings)
        put("prep_minutes", it.prepMinutes); put("instructions", it.instructions)
    }) { Recipe(s("id"), s("household_id"), s("name"), i("servings"), inn("prep_minutes"), sn("instructions")) }

    val ingredient = table<RecipeIngredient>("recipe_ingredient", { it.id }, { tr("Ingrediente", "Ingredient") }, {
        put("id", it.id); put("household_id", it.householdId); put("recipe_id", it.recipeId); put("product_id", it.productId)
        put("quantity_milli", it.quantityMilli); put("unit", it.unit); put("optional", it.optional)
    }) { RecipeIngredient(s("id"), s("household_id"), s("recipe_id"), s("product_id"), l("quantity_milli"), s("unit"), b("optional")) }

    val meal = table<MealPlanEntry>("meal_plan_entry", { it.id }, { "${it.slot.label} ${it.plannedOn}" }, {
        put("id", it.id); put("household_id", it.householdId); put("planned_on", it.plannedOn); put("slot", it.slot)
        put("recipe_id", it.recipeId); put("note", it.note); put("servings", it.servings); put("status", it.status)
    }) {
        MealPlanEntry(s("id"), s("household_id"), s("planned_on"), e("slot", MealSlot.LUNCH), sn("recipe_id"), sn("note"),
            inn("servings"), e("status", MealStatus.PLANNED))
    }

    val event = table<CalendarEvent>("calendar_event", { it.id }, { it.title }, {
        put("id", it.id); put("household_id", it.householdId); put("title", it.title); put("description", it.description)
        put("location", it.location); put("starts_at", it.startsAt); put("ends_at", it.endsAt); put("all_day", it.allDay)
        put("recurrence_rule", it.recurrenceRule)
    }) {
        CalendarEvent(s("id"), s("household_id"), s("title"), sn("description"), sn("location"), l("starts_at"), ln("ends_at"),
            b("all_day"), sn("recurrence_rule"))
    }

    val laundry = table<LaundryLoad>("laundry_load", { it.id }, { tr("Lavada ${it.clothingType.label}", "${it.clothingType.label} load") }, {
        put("id", it.id); put("household_id", it.householdId); put("started_at", it.startedAt); put("clothing_type", it.clothingType)
        put("cycle", it.cycle); put("temperature_c", it.temperatureC); put("cycle_minutes", it.cycleMinutes); put("status", it.status)
        put("finished_at", it.finishedAt); put("cost_minor", it.costMinor); put("notes", it.notes)
    }) {
        LaundryLoad(s("id"), s("household_id"), l("started_at"), e("clothing_type", ClothingType.MIXED), sn("cycle"), inn("temperature_c"),
            inn("cycle_minutes"), e("status", LaundryStatus.WASHING), ln("finished_at"), ln("cost_minor"), sn("notes"))
    }

    val waste = table<WasteSchedule>("waste_schedule", { it.id }, { it.wasteType.label }, {
        put("id", it.id); put("household_id", it.householdId); put("waste_type", it.wasteType); put("recurrence_rule", it.recurrenceRule)
        put("anchor_on", it.anchorOn); put("collection_time", it.collectionTime); put("remind_minutes_before", it.remindMinutesBefore)
        put("notes", it.notes); put("active", it.active)
    }) {
        WasteSchedule(s("id"), s("household_id"), e("waste_type", WasteType.GENERAL), s("recurrence_rule"), s("anchor_on"),
            sn("collection_time"), i("remind_minutes_before"), sn("notes"), b("active"))
    }

    val asset = table<Asset>("asset", { it.id }, { it.name }, {
        put("id", it.id); put("household_id", it.householdId); put("name", it.name); put("area", it.area); put("brand", it.brand)
        put("model", it.model); put("serial_number", it.serialNumber); put("purchased_on", it.purchasedOn)
        put("warranty_until", it.warrantyUntil); put("notes", it.notes)
    }) {
        Asset(s("id"), s("household_id"), s("name"), sn("area"), sn("brand"), sn("model"), sn("serial_number"), sn("purchased_on"),
            sn("warranty_until"), sn("notes"))
    }

    val repair = table<Repair>("repair", { it.id }, { it.title }, {
        put("id", it.id); put("household_id", it.householdId); put("asset_id", it.assetId); put("title", it.title)
        put("description", it.description); put("severity", it.severity); put("status", it.status); put("reported_on", it.reportedOn)
        put("scheduled_on", it.scheduledOn); put("resolved_on", it.resolvedOn); put("provider", it.provider); put("cost_minor", it.costMinor)
    }) {
        Repair(s("id"), s("household_id"), sn("asset_id"), s("title"), sn("description"), e("severity", Severity.MEDIUM),
            e("status", RepairStatus.REPORTED), s("reported_on"), sn("scheduled_on"), sn("resolved_on"), sn("provider"), ln("cost_minor"))
    }

    val plan = table<MaintenancePlan>("maintenance_plan", { it.id }, { it.title }, {
        put("id", it.id); put("household_id", it.householdId); put("asset_id", it.assetId); put("title", it.title)
        put("recurrence_rule", it.recurrenceRule); put("next_due_on", it.nextDueOn); put("estimated_cost_minor", it.estimatedCostMinor)
        put("active", it.active)
    }) {
        MaintenancePlan(s("id"), s("household_id"), sn("asset_id"), s("title"), s("recurrence_rule"), s("next_due_on"),
            ln("estimated_cost_minor"), b("active"))
    }

    val document = table<HomeDocument>("document", { it.id }, { it.title }, {
        put("id", it.id); put("household_id", it.householdId); put("title", it.title); put("type", it.type)
        put("file_name", it.fileName); put("mime_type", it.mimeType); put("size_bytes", it.sizeBytes); put("local_path", it.localPath)
        put("issued_on", it.issuedOn); put("expires_on", it.expiresOn); put("linked_type", it.linkedType); put("linked_id", it.linkedId)
    }) {
        HomeDocument(s("id"), s("household_id"), s("title"), e("type", DocType.OTHER), s("file_name"), s("mime_type"), l("size_bytes"),
            s("local_path"), sn("issued_on"), sn("expires_on"), sn("linked_type"), sn("linked_id"))
    }

    val ENTITY_LABELS: Map<String, String> get() = mapOf(
        "account" to tr("Cuenta", "Account"), "category" to tr("Categoría", "Category"),
        "fin_transaction" to tr("Movimiento", "Transaction"), "budget" to tr("Presupuesto", "Budget"),
        "bill" to tr("Factura", "Bill"), "savings_goal" to tr("Meta de ahorro", "Savings goal"),
        "product" to tr("Producto", "Product"), "storage_location" to tr("Ubicación", "Location"),
        "inventory_item" to tr("Inventario", "Inventory"), "inventory_movement" to tr("Movimiento de inventario", "Inventory movement"),
        "shopping_list" to tr("Lista de compras", "Shopping list"), "shopping_item" to tr("Producto de compra", "Shopping item"),
        "task" to tr("Tarea", "Task"), "reminder" to tr("Recordatorio", "Reminder"), "recipe" to tr("Receta", "Recipe"),
        "recipe_ingredient" to tr("Ingrediente", "Ingredient"), "meal_plan_entry" to tr("Comida", "Meal"),
        "calendar_event" to tr("Evento", "Event"), "laundry_load" to tr("Lavada", "Laundry load"),
        "waste_schedule" to tr("Residuos", "Waste"), "asset" to tr("Activo", "Asset"), "repair" to tr("Reparación", "Repair"),
        "maintenance_plan" to tr("Mantenimiento", "Maintenance"), "document" to tr("Documento", "Document"),
    )
}
