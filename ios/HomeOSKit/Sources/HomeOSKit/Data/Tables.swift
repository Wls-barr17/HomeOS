import Foundation

// Entity conformances: model <-> row. Column names are the snake_case of the property names (same as Android).

extension Account: Entity {
    public static let table = "account"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), type: row.e("type", AccountType.CASH), openingBalanceMinor: row.l("opening_balance_minor"), archived: row.b("archived"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "type": type.rawValue, "opening_balance_minor": openingBalanceMinor, "archived": archived]
    }
    public var label: String { name }
}

extension FinanceCategory: Entity {
    public static let table = "category"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), kind: row.e("kind", CategoryKind.EXPENSE), color: row.sn("color"), isDefault: row.b("is_default"), archived: row.b("archived"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "kind": kind.rawValue, "color": color, "is_default": isDefault, "archived": archived]
    }
    public var label: String { name }
}

extension Txn: Entity {
    public static let table = "fin_transaction"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), type: row.e("type", TxnType.INCOME), amountMinor: row.l("amount_minor"), accountId: row.s("account_id"), toAccountId: row.sn("to_account_id"), categoryId: row.sn("category_id"), occurredOn: row.s("occurred_on"), description: row.sn("description"), merchant: row.sn("merchant"), billId: row.sn("bill_id"), billDueOn: row.sn("bill_due_on"), shoppingListId: row.sn("shopping_list_id"), sourceType: row.sn("source_type"), sourceId: row.sn("source_id"), taxDeductible: row.b("tax_deductible"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "type": type.rawValue, "amount_minor": amountMinor, "account_id": accountId, "to_account_id": toAccountId, "category_id": categoryId, "occurred_on": occurredOn, "description": description, "merchant": merchant, "bill_id": billId, "bill_due_on": billDueOn, "shopping_list_id": shoppingListId, "source_type": sourceType, "source_id": sourceId, "tax_deductible": taxDeductible]
    }
    public var label: String { description ?? type.label }
}

extension Budget: Entity {
    public static let table = "budget"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), month: row.s("month"), categoryId: row.s("category_id"), limitMinor: row.l("limit_minor"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "month": month, "category_id": categoryId, "limit_minor": limitMinor]
    }
    public var label: String { tr("Presupuesto \(month)", "Budget \(month)") }
}

extension Bill: Entity {
    public static let table = "bill"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), payee: row.sn("payee"), categoryId: row.sn("category_id"), accountId: row.sn("account_id"), expectedAmountMinor: row.ln("expected_amount_minor"), recurrenceRule: row.sn("recurrence_rule"), nextDueOn: row.s("next_due_on"), remindDaysBefore: row.i("remind_days_before"), autopay: row.b("autopay"), active: row.b("active"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "payee": payee, "category_id": categoryId, "account_id": accountId, "expected_amount_minor": expectedAmountMinor, "recurrence_rule": recurrenceRule, "next_due_on": nextDueOn, "remind_days_before": remindDaysBefore, "autopay": autopay, "active": active]
    }
    public var label: String { name }
}

extension SavingsGoal: Entity {
    public static let table = "savings_goal"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), targetMinor: row.l("target_minor"), targetDate: row.sn("target_date"), accountId: row.sn("account_id"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "target_minor": targetMinor, "target_date": targetDate, "account_id": accountId]
    }
    public var label: String { name }
}

extension Product: Entity {
    public static let table = "product"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), defaultUnit: row.s("default_unit"), category: row.sn("category"), barcode: row.sn("barcode"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "default_unit": defaultUnit, "category": category, "barcode": barcode]
    }
    public var label: String { name }
}

extension StorageLocation: Entity {
    public static let table = "storage_location"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), sortOrder: row.i("sort_order"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "sort_order": sortOrder]
    }
    public var label: String { name }
}

extension InventoryItem: Entity {
    public static let table = "inventory_item"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), productId: row.s("product_id"), locationId: row.sn("location_id"), quantityMilli: row.l("quantity_milli"), unit: row.s("unit"), minQuantityMilli: row.ln("min_quantity_milli"), expiresOn: row.sn("expires_on"), openedOn: row.sn("opened_on"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "product_id": productId, "location_id": locationId, "quantity_milli": quantityMilli, "unit": unit, "min_quantity_milli": minQuantityMilli, "expires_on": expiresOn, "opened_on": openedOn]
    }
    public var label: String { tr("Existencia", "Stock item") }
}

extension InventoryMovement: Entity {
    public static let table = "inventory_movement"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), inventoryItemId: row.s("inventory_item_id"), deltaMilli: row.l("delta_milli"), reason: row.e("reason", MovementReason.PURCHASE), sourceType: row.sn("source_type"), sourceId: row.sn("source_id"), occurredAt: row.l("occurred_at"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "inventory_item_id": inventoryItemId, "delta_milli": deltaMilli, "reason": reason.rawValue, "source_type": sourceType, "source_id": sourceId, "occurred_at": occurredAt]
    }
    public var label: String { reason.label }
}

extension ShoppingList: Entity {
    public static let table = "shopping_list"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), storeName: row.sn("store_name"), status: row.e("status", ListStatus.ACTIVE), completedAt: row.ln("completed_at"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "store_name": storeName, "status": status.rawValue, "completed_at": completedAt]
    }
    public var label: String { name }
}

extension ShoppingItem: Entity {
    public static let table = "shopping_item"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), listId: row.s("list_id"), productId: row.sn("product_id"), name: row.s("name"), quantityMilli: row.l("quantity_milli"), unit: row.s("unit"), priority: row.e("priority", Priority.LOW), estimatedPriceMinor: row.ln("estimated_price_minor"), actualPriceMinor: row.ln("actual_price_minor"), status: row.e("status", ItemStatus.PENDING), origin: row.e("origin", ItemOrigin.MANUAL), purchasedAt: row.ln("purchased_at"), sortOrder: row.i("sort_order"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "list_id": listId, "product_id": productId, "name": name, "quantity_milli": quantityMilli, "unit": unit, "priority": priority.rawValue, "estimated_price_minor": estimatedPriceMinor, "actual_price_minor": actualPriceMinor, "status": status.rawValue, "origin": origin.rawValue, "purchased_at": purchasedAt, "sort_order": sortOrder]
    }
    public var label: String { name }
}

extension HomeTask: Entity {
    public static let table = "task"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), seriesId: row.sn("series_id"), title: row.s("title"), description: row.sn("description"), area: row.sn("area"), priority: row.e("priority", Priority.LOW), status: row.e("status", TaskStatus.TODO), dueOn: row.sn("due_on"), dueTime: row.sn("due_time"), recurrenceRule: row.sn("recurrence_rule"), assigneeKey: row.sn("assignee_key"), completedAt: row.ln("completed_at"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "series_id": seriesId, "title": title, "description": description, "area": area, "priority": priority.rawValue, "status": status.rawValue, "due_on": dueOn, "due_time": dueTime, "recurrence_rule": recurrenceRule, "assignee_key": assigneeKey, "completed_at": completedAt]
    }
    public var label: String { title }
}

extension Reminder: Entity {
    public static let table = "reminder"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), title: row.s("title"), body: row.sn("body"), remindAt: row.l("remind_at"), recurrenceRule: row.sn("recurrence_rule"), sourceType: row.en("source_type"), sourceId: row.sn("source_id"), active: row.b("active"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "title": title, "body": body, "remind_at": remindAt, "recurrence_rule": recurrenceRule, "source_type": sourceType?.rawValue, "source_id": sourceId, "active": active]
    }
    public var label: String { title }
}

extension Recipe: Entity {
    public static let table = "recipe"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), servings: row.i("servings"), prepMinutes: row.inn("prep_minutes"), instructions: row.sn("instructions"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "servings": servings, "prep_minutes": prepMinutes, "instructions": instructions]
    }
    public var label: String { name }
}

extension RecipeIngredient: Entity {
    public static let table = "recipe_ingredient"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), recipeId: row.s("recipe_id"), productId: row.s("product_id"), quantityMilli: row.l("quantity_milli"), unit: row.s("unit"), optional: row.b("optional"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "recipe_id": recipeId, "product_id": productId, "quantity_milli": quantityMilli, "unit": unit, "optional": optional]
    }
    public var label: String { tr("Ingrediente", "Ingredient") }
}

extension MealPlanEntry: Entity {
    public static let table = "meal_plan_entry"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), plannedOn: row.s("planned_on"), slot: row.e("slot", MealSlot.BREAKFAST), recipeId: row.sn("recipe_id"), note: row.sn("note"), servings: row.inn("servings"), status: row.e("status", MealStatus.PLANNED))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "planned_on": plannedOn, "slot": slot.rawValue, "recipe_id": recipeId, "note": note, "servings": servings, "status": status.rawValue]
    }
    public var label: String { note ?? slot.label }
}

extension CalendarEvent: Entity {
    public static let table = "calendar_event"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), title: row.s("title"), description: row.sn("description"), location: row.sn("location"), startsAt: row.l("starts_at"), endsAt: row.ln("ends_at"), allDay: row.b("all_day"), recurrenceRule: row.sn("recurrence_rule"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "title": title, "description": description, "location": location, "starts_at": startsAt, "ends_at": endsAt, "all_day": allDay, "recurrence_rule": recurrenceRule]
    }
    public var label: String { title }
}

extension LaundryLoad: Entity {
    public static let table = "laundry_load"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), startedAt: row.l("started_at"), clothingType: row.e("clothing_type", ClothingType.WHITES), cycle: row.sn("cycle"), temperatureC: row.inn("temperature_c"), cycleMinutes: row.inn("cycle_minutes"), status: row.e("status", LaundryStatus.WASHING), finishedAt: row.ln("finished_at"), costMinor: row.ln("cost_minor"), notes: row.sn("notes"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "started_at": startedAt, "clothing_type": clothingType.rawValue, "cycle": cycle, "temperature_c": temperatureC, "cycle_minutes": cycleMinutes, "status": status.rawValue, "finished_at": finishedAt, "cost_minor": costMinor, "notes": notes]
    }
    public var label: String { tr("Lavada \(clothingType.label)", "\(clothingType.label) load") }
}

extension WasteSchedule: Entity {
    public static let table = "waste_schedule"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), wasteType: row.e("waste_type", WasteType.GENERAL), recurrenceRule: row.s("recurrence_rule"), anchorOn: row.s("anchor_on"), collectionTime: row.sn("collection_time"), remindMinutesBefore: row.i("remind_minutes_before"), notes: row.sn("notes"), active: row.b("active"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "waste_type": wasteType.rawValue, "recurrence_rule": recurrenceRule, "anchor_on": anchorOn, "collection_time": collectionTime, "remind_minutes_before": remindMinutesBefore, "notes": notes, "active": active]
    }
    public var label: String { wasteType.label }
}

extension Asset: Entity {
    public static let table = "asset"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), name: row.s("name"), area: row.sn("area"), brand: row.sn("brand"), model: row.sn("model"), serialNumber: row.sn("serial_number"), purchasedOn: row.sn("purchased_on"), warrantyUntil: row.sn("warranty_until"), notes: row.sn("notes"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "name": name, "area": area, "brand": brand, "model": model, "serial_number": serialNumber, "purchased_on": purchasedOn, "warranty_until": warrantyUntil, "notes": notes]
    }
    public var label: String { name }
}

extension Repair: Entity {
    public static let table = "repair"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), assetId: row.sn("asset_id"), title: row.s("title"), description: row.sn("description"), severity: row.e("severity", Severity.LOW), status: row.e("status", RepairStatus.REPORTED), reportedOn: row.s("reported_on"), scheduledOn: row.sn("scheduled_on"), resolvedOn: row.sn("resolved_on"), provider: row.sn("provider"), costMinor: row.ln("cost_minor"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "asset_id": assetId, "title": title, "description": description, "severity": severity.rawValue, "status": status.rawValue, "reported_on": reportedOn, "scheduled_on": scheduledOn, "resolved_on": resolvedOn, "provider": provider, "cost_minor": costMinor]
    }
    public var label: String { title }
}

extension MaintenancePlan: Entity {
    public static let table = "maintenance_plan"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), assetId: row.sn("asset_id"), title: row.s("title"), recurrenceRule: row.s("recurrence_rule"), nextDueOn: row.s("next_due_on"), estimatedCostMinor: row.ln("estimated_cost_minor"), active: row.b("active"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "asset_id": assetId, "title": title, "recurrence_rule": recurrenceRule, "next_due_on": nextDueOn, "estimated_cost_minor": estimatedCostMinor, "active": active]
    }
    public var label: String { title }
}

extension HomeDocument: Entity {
    public static let table = "document"
    public init(row: Row) {
        self.init(id: row.s("id"), householdId: row.s("household_id"), title: row.s("title"), type: row.e("type", DocType.INVOICE), fileName: row.s("file_name"), mimeType: row.s("mime_type"), sizeBytes: row.l("size_bytes"), localPath: row.s("local_path"), issuedOn: row.sn("issued_on"), expiresOn: row.sn("expires_on"), linkedType: row.sn("linked_type"), linkedId: row.sn("linked_id"))
    }
    public var columns: [String: Any?] {
        ["id": id, "household_id": householdId, "title": title, "type": type.rawValue, "file_name": fileName, "mime_type": mimeType, "size_bytes": sizeBytes, "local_path": localPath, "issued_on": issuedOn, "expires_on": expiresOn, "linked_type": linkedType, "linked_id": linkedId]
    }
    public var label: String { title }
}
