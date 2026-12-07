package com.homeos.homeos.data.service

import com.homeos.homeos.core.tr
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Money
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.*

data class ListSummary(val list: ShoppingList, val pending: Int, val purchased: Int, val estimatedMinor: Long, val actualMinor: Long)
data class CloseResult(val expense: Txn?, val stockedItems: Int)

class ShoppingService(private val store: Store, private val inventory: InventoryService, private val finance: FinanceService) {
    val tables = arrayOf("shopping_list", "shopping_item")

    fun lists(includeDone: Boolean = true): List<ListSummary> {
        val lists = store.list(T.list, if (includeDone) "status <> 'ARCHIVED'" else "status = 'ACTIVE'", order = "status, created_at DESC")
        return lists.map { l ->
            val items = items(l.id)
            ListSummary(
                l, items.count { it.status == ItemStatus.PENDING }, items.count { it.status == ItemStatus.PURCHASED },
                items.filter { it.status != ItemStatus.SKIPPED }.sumOf { lineEstimate(it) },
                items.filter { it.status == ItemStatus.PURCHASED }.sumOf { it.actualPriceMinor ?: lineEstimate(it) },
            )
        }
    }

    /** Estimated price is per unit; the line total uses the quantity. */
    fun lineEstimate(i: ShoppingItem): Long = (i.estimatedPriceMinor ?: 0L) * i.quantityMilli / 1000

    fun list(id: String) = store.get(T.list, id)
    fun items(listId: String) = store.list(T.item, "list_id = ?", listOf(listId), "status, CASE priority WHEN 'URGENT' THEN 0 WHEN 'HIGH' THEN 1 WHEN 'NORMAL' THEN 2 ELSE 3 END, sort_order, name")

    fun saveList(l: ShoppingList) = store.save(T.list, l)
    fun deleteList(id: String) = store.tx {
        items(id).forEach { store.softDelete("shopping_item", it.id) }
        store.softDelete("shopping_list", id)
    }

    fun defaultList(): ShoppingList = store.tx {
        store.list(T.list, "status = 'ACTIVE'", order = "created_at").firstOrNull()
            ?: store.save(T.list, ShoppingList(householdId = store.hid, name = Defaults.GROCERY_LIST.label))
    }

    /** Adds an item; linking it to the product catalog lets the purchase feed inventory. */
    fun addItem(listId: String, name: String, qtyMilli: Long, unit: String, priority: Priority = Priority.NORMAL, estimatedMinor: Long? = null, origin: ItemOrigin = ItemOrigin.MANUAL): ShoppingItem = store.tx {
        val product = inventory.productNamed(name, unit)
        val existing = store.list(T.item, "list_id = ? AND product_id = ? AND status = 'PENDING' AND unit = ?", listOf(listId, product.id, unit)).firstOrNull()
        if (existing != null) store.save(T.item, existing.copy(quantityMilli = existing.quantityMilli + qtyMilli))
        else store.save(T.item, ShoppingItem(householdId = store.hid, listId = listId, productId = product.id, name = product.name,
            quantityMilli = qtyMilli, unit = unit, priority = priority, estimatedPriceMinor = estimatedMinor, origin = origin))
    }

    fun saveItem(i: ShoppingItem) = store.tx {
        val product = inventory.productNamed(i.name, i.unit)
        store.save(T.item, i.copy(productId = product.id, name = product.name))
    }

    fun deleteItem(id: String) = store.softDelete("shopping_item", id)

    fun togglePurchased(item: ShoppingItem, actualMinor: Long? = item.actualPriceMinor) = store.tx {
        val purchased = item.status != ItemStatus.PURCHASED
        store.save(T.item, item.copy(
            status = if (purchased) ItemStatus.PURCHASED else ItemStatus.PENDING,
            purchasedAt = if (purchased) Dates.nowMs() else null,
            actualPriceMinor = if (purchased) actualMinor else null,
        ), if (purchased) tr("Comprado: ${item.name}", "Bought: ${item.name}") else tr("Pendiente: ${item.name}", "Pending: ${item.name}"))
    }

    fun skip(item: ShoppingItem) = store.save(T.item, item.copy(status = ItemStatus.SKIPPED))

    /**
     * A1: closes a shopping trip. Purchased items become one expense (actual prices, falling back
     * to estimates) and are added to inventory. Both effects can be turned off.
     */
    fun closeList(listId: String, createExpense: Boolean, accountId: String?, categoryId: String?, addToInventory: Boolean, totalOverrideMinor: Long? = null): CloseResult = store.tx {
        val list = store.get(T.list, listId) ?: error(tr("La lista no existe.", "This list no longer exists."))
        val purchased = items(listId).filter { it.status == ItemStatus.PURCHASED }
        require(purchased.isNotEmpty()) { tr("Marca al menos un producto como comprado.", "Mark at least one item as bought.") }
        var expense: Txn? = null
        val total = totalOverrideMinor ?: purchased.sumOf { it.actualPriceMinor ?: lineEstimate(it) }
        if (createExpense && total > 0) {
            requireNotNull(accountId) { tr("Elige la cuenta con la que pagaste.", "Choose the account you paid with.") }
            val cat = categoryId ?: Defaults.GROCERIES.firstIn(finance.categories(CategoryKind.EXPENSE)) { it.name }?.id
                ?: finance.categories(CategoryKind.EXPENSE).first().id
            expense = finance.saveTransaction(Txn(householdId = store.hid, type = TxnType.EXPENSE, amountMinor = total, accountId = accountId,
                categoryId = cat, occurredOn = Dates.today().toString(), description = tr("Compra: ${list.name}", "Shopping: ${list.name}"), merchant = list.storeName, shoppingListId = list.id))
        }
        var stocked = 0
        if (addToInventory) purchased.forEach { item ->
            val productId = item.productId ?: inventory.productNamed(item.name, item.unit).id
            inventory.addStock(productId, item.quantityMilli, item.unit, MovementReason.PURCHASE, "SHOPPING_LIST", list.id)
            stocked++
        }
        // Pending items move to a fresh active list so nothing is lost.
        val leftovers = items(listId).filter { it.status == ItemStatus.PENDING }
        if (leftovers.isNotEmpty()) {
            val next = store.save(T.list, ShoppingList(householdId = store.hid, name = list.name, storeName = list.storeName))
            leftovers.forEach { store.save(T.item, it.copy(listId = next.id)) }
        }
        store.save(T.list, list.copy(status = ListStatus.COMPLETED, completedAt = Dates.nowMs()), tr("Compra cerrada: ${list.name}", "Shopping trip closed: ${list.name}"))
        store.logAutomation("shopping_list", list.id, buildString {
            append(tr("Compra cerrada", "Shopping trip closed"))
            if (expense != null) append(tr(" · gasto ", " · expense ")).append(Money.format(expense.amountMinor))
            if (stocked > 0) append(if (stocked == 1) tr(" · 1 producto al inventario", " · 1 item added to inventory") else tr(" · $stocked productos al inventario", " · $stocked items added to inventory"))
        })
        CloseResult(expense, stocked)
    }

    /** A2: adds low-stock products to the list (quantity = what is missing to reach the minimum, at least 1). */
    fun addLowStock(listId: String, rows: List<StockRow>): Int = store.tx {
        var added = 0
        rows.forEach { r ->
            val already = store.list(T.item, "list_id = ? AND product_id = ? AND status = 'PENDING'", listOf(listId, r.product.id)).isNotEmpty()
            if (!already) {
                val missing = ((r.item.minQuantityMilli ?: 0) - r.item.quantityMilli).coerceAtLeast(1000)
                addItem(listId, r.product.name, missing, r.item.unit, Priority.HIGH, origin = ItemOrigin.LOW_STOCK)
                added++
            }
        }
        if (added > 0) store.logAutomation("shopping_list", listId, if (added == 1) tr("1 producto con bajo inventario agregado a la lista", "1 low-stock item added to the list") else tr("$added productos con bajo inventario agregados a la lista", "$added low-stock items added to the list"))
        added
    }

    /** Last known unit price for a product, from purchased shopping items. */
    fun lastPrice(productId: String): Long? = store.query(
        """SELECT actual_price_minor, quantity_milli FROM shopping_item WHERE household_id = ? AND deleted_at IS NULL AND product_id = ?
           AND status = 'PURCHASED' AND actual_price_minor IS NOT NULL ORDER BY purchased_at DESC LIMIT 1""",
        listOf(store.hid, productId),
    ) { c -> if (c.getLong(1) > 0) c.getLong(0) * 1000 / c.getLong(1) else null }.firstOrNull()
}
