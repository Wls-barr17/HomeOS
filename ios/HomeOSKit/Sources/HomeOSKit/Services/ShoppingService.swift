import Foundation

public struct ListSummary: Equatable, Identifiable, Sendable {
    public let list: ShoppingList, pending: Int, purchased: Int, estimatedMinor: Int64, actualMinor: Int64
    public var id: String { list.id }
}

public struct CloseResult: Equatable, Sendable {
    public let expense: Txn?, stockedItems: Int
}

public final class ShoppingService {
    let store: Store
    let inventory: InventoryService
    let finance: FinanceService
    public let tables: Set<String> = ["shopping_list", "shopping_item"]

    public init(store: Store, inventory: InventoryService, finance: FinanceService) {
        self.store = store; self.inventory = inventory; self.finance = finance
    }

    public func lists(includeDone: Bool = true) throws -> [ListSummary] {
        let lists = try store.list(ShoppingList.self, includeDone ? "status <> 'ARCHIVED'" : "status = 'ACTIVE'", order: "status, created_at DESC")
        return try lists.map { l in
            let items = try self.items(l.id)
            return ListSummary(
                list: l,
                pending: items.filter { $0.status == .PENDING }.count,
                purchased: items.filter { $0.status == .PURCHASED }.count,
                estimatedMinor: items.filter { $0.status != .SKIPPED }.reduce(0) { $0 + lineEstimate($1) },
                actualMinor: items.filter { $0.status == .PURCHASED }.reduce(0) { $0 + ($1.actualPriceMinor ?? lineEstimate($1)) })
        }
    }

    /// Estimated price is per unit; the line total uses the quantity.
    public func lineEstimate(_ i: ShoppingItem) -> Int64 { (i.estimatedPriceMinor ?? 0) * i.quantityMilli / 1000 }

    public func list(_ id: String) throws -> ShoppingList? { try store.get(ShoppingList.self, id) }
    public func items(_ listId: String) throws -> [ShoppingItem] {
        try store.list(ShoppingItem.self, "list_id = ?", [listId],
                       order: "status, CASE priority WHEN 'URGENT' THEN 0 WHEN 'HIGH' THEN 1 WHEN 'NORMAL' THEN 2 ELSE 3 END, sort_order, name")
    }

    @discardableResult public func saveList(_ l: ShoppingList) throws -> ShoppingList { try store.save(l) }
    public func deleteList(_ id: String) throws {
        try store.tx {
            for i in try items(id) { try store.softDelete("shopping_item", i.id) }
            try store.softDelete("shopping_list", id)
        }
    }

    @discardableResult
    public func defaultList() throws -> ShoppingList {
        try store.tx {
            if let l = try store.list(ShoppingList.self, "status = 'ACTIVE'", order: "created_at").first { return l }
            return try store.save(ShoppingList(householdId: try store.hid, name: Defaults.GROCERY_LIST.label))
        }
    }

    /// Adds an item; linking it to the product catalog lets the purchase feed inventory.
    @discardableResult
    public func addItem(_ listId: String, _ name: String, _ qtyMilli: Int64, _ unit: String, priority: Priority = .NORMAL,
                        estimatedMinor: Int64? = nil, origin: ItemOrigin = .MANUAL) throws -> ShoppingItem {
        try store.tx {
            let product = try inventory.productNamed(name, unit: unit)
            if var existing = try store.list(ShoppingItem.self, "list_id = ? AND product_id = ? AND status = 'PENDING' AND unit = ?", [listId, product.id, unit]).first {
                existing.quantityMilli += qtyMilli
                return try store.save(existing)
            }
            return try store.save(ShoppingItem(householdId: try store.hid, listId: listId, productId: product.id, name: product.name,
                                               quantityMilli: qtyMilli, unit: unit, priority: priority, estimatedPriceMinor: estimatedMinor, origin: origin))
        }
    }

    @discardableResult
    public func saveItem(_ i: ShoppingItem) throws -> ShoppingItem {
        try store.tx {
            let product = try inventory.productNamed(i.name, unit: i.unit)
            var x = i; x.productId = product.id; x.name = product.name
            return try store.save(x)
        }
    }

    public func deleteItem(_ id: String) throws { try store.softDelete("shopping_item", id) }

    /// Toggles bought/pending keeping the item's current actual price.
    @discardableResult
    public func togglePurchased(_ item: ShoppingItem) throws -> ShoppingItem { try togglePurchased(item, actualMinor: item.actualPriceMinor) }

    @discardableResult
    public func togglePurchased(_ item: ShoppingItem, actualMinor: Int64?) throws -> ShoppingItem {
        try store.tx {
            let purchased = item.status != .PURCHASED
            var x = item
            x.status = purchased ? .PURCHASED : .PENDING
            x.purchasedAt = purchased ? Dates.nowMs() : nil
            x.actualPriceMinor = purchased ? actualMinor : nil
            return try store.save(x, activity: purchased ? tr("Comprado: \(item.name)", "Bought: \(item.name)") : tr("Pendiente: \(item.name)", "Pending: \(item.name)"))
        }
    }

    @discardableResult
    public func skip(_ item: ShoppingItem) throws -> ShoppingItem {
        var x = item; x.status = .SKIPPED
        return try store.save(x)
    }

    /// A1: closes a shopping trip. Purchased items become one expense (actual prices, falling back
    /// to estimates) and are added to inventory. Both effects can be turned off.
    @discardableResult
    public func closeList(_ listId: String, createExpense: Bool, accountId: String?, categoryId: String?, addToInventory: Bool,
                          totalOverrideMinor: Int64? = nil) throws -> CloseResult {
        try store.tx {
            guard var list = try store.get(ShoppingList.self, listId) else { throw HomeError.user(tr("La lista no existe.", "This list no longer exists.")) }
            let purchased = try items(listId).filter { $0.status == .PURCHASED }
            try require(!purchased.isEmpty, tr("Marca al menos un producto como comprado.", "Mark at least one item as bought."))
            var expense: Txn?
            let total = totalOverrideMinor ?? purchased.reduce(0) { $0 + ($1.actualPriceMinor ?? lineEstimate($1)) }
            if createExpense && total > 0 {
                guard let accountId else { throw HomeError.user(tr("Elige la cuenta con la que pagaste.", "Choose the account you paid with.")) }
                let cats = try finance.categories(.EXPENSE)
                guard let cat = categoryId ?? Defaults.GROCERIES.firstIn(cats, { $0.name })?.id ?? cats.first?.id else { throw noExpenseCategories() }
                expense = try finance.saveTransaction(Txn(
                    householdId: try store.hid, type: .EXPENSE, amountMinor: total, accountId: accountId, categoryId: cat,
                    occurredOn: Dates.today().iso, description: tr("Compra: \(list.name)", "Shopping: \(list.name)"), merchant: list.storeName, shoppingListId: list.id))
            }
            var stocked = 0
            if addToInventory {
                for item in purchased {
                    let productId = try item.productId ?? inventory.productNamed(item.name, unit: item.unit).id
                    try inventory.addStock(productId, item.quantityMilli, item.unit, .PURCHASE, sourceType: "SHOPPING_LIST", sourceId: list.id)
                    stocked += 1
                }
            }
            // Pending items move to a fresh active list so nothing is lost.
            let leftovers = try items(listId).filter { $0.status == .PENDING }
            if !leftovers.isEmpty {
                let next = try store.save(ShoppingList(householdId: try store.hid, name: list.name, storeName: list.storeName))
                for var i in leftovers { i.listId = next.id; try store.save(i) }
            }
            let name = list.name
            list.status = .COMPLETED; list.completedAt = Dates.nowMs()
            try store.save(list, activity: tr("Compra cerrada: \(name)", "Shopping trip closed: \(name)"))
            var summary = tr("Compra cerrada", "Shopping trip closed")
            if let expense { summary += tr(" · gasto ", " · expense ") + Money.format(expense.amountMinor) }
            if stocked > 0 {
                summary += stocked == 1 ? tr(" · 1 producto al inventario", " · 1 item added to inventory")
                    : tr(" · \(stocked) productos al inventario", " · \(stocked) items added to inventory")
            }
            try store.logAutomation("shopping_list", list.id, summary)
            return CloseResult(expense: expense, stockedItems: stocked)
        }
    }

    /// A2: adds low-stock products to the list (quantity = what is missing to reach the minimum, at least 1).
    @discardableResult
    public func addLowStock(_ listId: String, _ rows: [StockRow]) throws -> Int {
        try store.tx {
            var added = 0
            for r in rows {
                let already = !(try store.list(ShoppingItem.self, "list_id = ? AND product_id = ? AND status = 'PENDING'", [listId, r.product.id]).isEmpty)
                if !already {
                    let missing = max((r.item.minQuantityMilli ?? 0) - r.item.quantityMilli, 1000)
                    try addItem(listId, r.product.name, missing, r.item.unit, priority: .HIGH, origin: .LOW_STOCK)
                    added += 1
                }
            }
            if added > 0 {
                try store.logAutomation("shopping_list", listId, added == 1
                    ? tr("1 producto con bajo inventario agregado a la lista", "1 low-stock item added to the list")
                    : tr("\(added) productos con bajo inventario agregados a la lista", "\(added) low-stock items added to the list"))
            }
            return added
        }
    }

    /// Last known unit price for a product, from purchased shopping items.
    public func lastPrice(_ productId: String) throws -> Int64? {
        guard let r = try store.query(
            """
            SELECT actual_price_minor, quantity_milli FROM shopping_item WHERE household_id = ? AND deleted_at IS NULL AND product_id = ?
            AND status = 'PURCHASED' AND actual_price_minor IS NOT NULL ORDER BY purchased_at DESC LIMIT 1
            """, [try store.hid, productId]).first else { return nil }
        let q = r.l("quantity_milli")
        return q > 0 ? r.l("actual_price_minor") * 1000 / q : nil
    }
}
