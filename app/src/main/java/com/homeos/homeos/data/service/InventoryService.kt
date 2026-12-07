package com.homeos.homeos.data.service

import com.homeos.homeos.core.tr
import com.homeos.homeos.core.Dates
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.*

data class StockRow(val item: InventoryItem, val product: Product, val location: StorageLocation?) {
    val low: Boolean get() = item.minQuantityMilli != null && item.quantityMilli <= item.minQuantityMilli
    val expiresSoon: Boolean get() = Dates.parseIso(item.expiresOn)?.let { !it.isAfter(Dates.today().plusDays(7)) } ?: false
    val expired: Boolean get() = Dates.parseIso(item.expiresOn)?.isBefore(Dates.today()) ?: false
}

class InventoryService(private val store: Store) {
    val tables = arrayOf("inventory_item", "product", "storage_location", "inventory_movement")

    fun products() = store.list(T.product, order = "name COLLATE NOCASE")
    fun locations() = store.list(T.location, order = "sort_order, name")

    fun stock(): List<StockRow> {
        val products = products().associateBy { it.id }
        val locations = locations().associateBy { it.id }
        return store.list(T.inventory).mapNotNull { i ->
            products[i.productId]?.let { StockRow(i, it, i.locationId?.let(locations::get)) }
        }.sortedWith(compareBy({ it.location?.sortOrder ?: 999 }, { it.product.name.lowercase() }))
    }

    fun lowStock() = stock().filter { it.low }
    fun expiring() = stock().filter { it.expiresSoon && it.item.quantityMilli > 0 }.sortedBy { it.item.expiresOn }

    /** Finds a product by name (case-insensitive) or creates it. Enforces unique names per household. */
    fun productNamed(name: String, unit: String = "un", category: String? = null): Product = store.tx {
        val clean = name.trim()
        require(clean.isNotEmpty()) { tr("Escribe el nombre del producto.", "Enter the product name.") }
        store.list(T.product, "name = ? COLLATE NOCASE", listOf(clean)).firstOrNull()
            ?: store.save(T.product, Product(householdId = store.hid, name = clean, defaultUnit = unit, category = category))
    }

    fun saveProduct(p: Product): Product = store.tx {
        val clash = store.list(T.product, "name = ? COLLATE NOCASE AND id <> ?", listOf(p.name.trim(), p.id)).isNotEmpty()
        require(!clash) { tr("Ya existe un producto con ese nombre.", "A product with that name already exists.") }
        store.save(T.product, p.copy(name = p.name.trim()))
    }

    fun saveLocation(l: StorageLocation) = store.save(T.location, l)
    fun deleteLocation(id: String) = store.tx {
        store.db.execSQL("UPDATE inventory_item SET location_id = NULL WHERE location_id = ?", arrayOf(id))
        store.softDelete("storage_location", id)
    }

    /** Creates or edits a stock row; quantity changes are recorded as ADJUST movements. */
    fun saveItem(item: InventoryItem): InventoryItem = store.tx {
        val before = store.get(T.inventory, item.id)
        val saved = store.save(T.inventory, item)
        val delta = item.quantityMilli - (before?.quantityMilli ?: 0)
        if (delta != 0L) record(item.id, delta, MovementReason.ADJUST)
        saved
    }

    fun deleteItem(id: String) = store.softDelete("inventory_item", id)

    /** Adds (positive) or removes (negative) quantity, clamped at zero, with a movement. Returns the applied delta. */
    fun adjust(itemId: String, deltaMilli: Long, reason: MovementReason, sourceType: String? = null, sourceId: String? = null): Long = store.tx {
        val item = store.get(T.inventory, itemId) ?: error(tr("La existencia no existe.", "This stock item no longer exists."))
        val newQty = (item.quantityMilli + deltaMilli).coerceAtLeast(0)
        val applied = newQty - item.quantityMilli
        if (applied == 0L) return@tx 0L
        store.save(T.inventory, item.copy(quantityMilli = newQty), "${reason.label}: ${productName(item.productId)}")
        record(itemId, applied, reason, sourceType, sourceId)
        applied
    }

    /** Adds stock for a product, reusing the first matching row with the same unit. */
    fun addStock(productId: String, qtyMilli: Long, unit: String, reason: MovementReason, sourceType: String? = null, sourceId: String? = null) = store.tx {
        val existing = store.list(T.inventory, "product_id = ? AND unit = ?", listOf(productId, unit), "quantity_milli DESC").firstOrNull()
        val item = existing ?: store.save(T.inventory, InventoryItem(householdId = store.hid, productId = productId, unit = unit, locationId = defaultLocationFor(productId)))
        adjust(item.id, qtyMilli, reason, sourceType, sourceId)
    }

    /** Total available quantity of a product in a unit. */
    fun available(productId: String, unit: String): Long = store.longQuery(
        "SELECT SUM(quantity_milli) FROM inventory_item WHERE household_id = ? AND deleted_at IS NULL AND product_id = ? AND unit = ?",
        store.hid, productId, unit,
    )

    /** Consumes quantity across rows of a product (earliest expiry first). Returns the consumed amount. */
    fun consume(productId: String, qtyMilli: Long, unit: String, reason: MovementReason, sourceType: String? = null, sourceId: String? = null): Long = store.tx {
        var left = qtyMilli
        store.list(T.inventory, "product_id = ? AND unit = ? AND quantity_milli > 0", listOf(productId, unit), "expires_on IS NULL, expires_on").forEach { row ->
            if (left <= 0) return@forEach
            left += adjust(row.id, -left, reason, sourceType, sourceId) // adjust returns a negative applied delta
        }
        qtyMilli - left
    }

    fun movements(itemId: String) = store.list(T.movement, "inventory_item_id = ?", listOf(itemId), "occurred_at DESC", 50)

    private fun record(itemId: String, delta: Long, reason: MovementReason, sourceType: String? = null, sourceId: String? = null) {
        store.save(T.movement, InventoryMovement(householdId = store.hid, inventoryItemId = itemId, deltaMilli = delta, reason = reason,
            sourceType = sourceType, sourceId = sourceId, occurredAt = Dates.nowMs()), tr("Movimiento de inventario: ${reason.label}", "Inventory movement: ${reason.label}"))
    }

    private fun productName(id: String) = store.get(T.product, id)?.name ?: tr("producto", "product")
    private fun defaultLocationFor(productId: String): String? =
        store.list(T.inventory, "product_id = ? AND location_id IS NOT NULL", listOf(productId)).firstOrNull()?.locationId
            ?: Defaults.PANTRY.firstIn(locations()) { it.name }?.id
}
