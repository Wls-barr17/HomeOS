import Foundation

public struct StockRow: Equatable, Identifiable, Sendable {
    public let item: InventoryItem, product: Product, location: StorageLocation?
    public init(item: InventoryItem, product: Product, location: StorageLocation?) { self.item = item; self.product = product; self.location = location }
    public var id: String { item.id }
    public var low: Bool { item.minQuantityMilli.map { item.quantityMilli <= $0 } ?? false }
    public var expiresSoon: Bool { LocalDate.parse(item.expiresOn).map { !($0 > Dates.today().plusDays(7)) } ?? false }
    public var expired: Bool { LocalDate.parse(item.expiresOn).map { $0 < Dates.today() } ?? false }
}

public final class InventoryService {
    let store: Store
    public let tables: Set<String> = ["inventory_item", "product", "storage_location", "inventory_movement"]

    public init(store: Store) { self.store = store }

    public func products() throws -> [Product] { try store.list(Product.self, order: "name COLLATE NOCASE") }
    public func locations() throws -> [StorageLocation] { try store.list(StorageLocation.self, order: "sort_order, name") }

    public func stock() throws -> [StockRow] {
        let products = Dictionary(try self.products().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let locations = Dictionary(try self.locations().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return try store.list(InventoryItem.self).compactMap { i in
            products[i.productId].map { StockRow(item: i, product: $0, location: i.locationId.flatMap { locations[$0] }) }
        }.sorted { a, b in
            let la = a.location?.sortOrder ?? 999, lb = b.location?.sortOrder ?? 999
            if la != lb { return la < lb }
            return a.product.name.lowercased() < b.product.name.lowercased()
        }
    }

    public func lowStock() throws -> [StockRow] { try stock().filter { $0.low } }
    public func expiring() throws -> [StockRow] {
        try stock().filter { $0.expiresSoon && $0.item.quantityMilli > 0 }.sorted { ($0.item.expiresOn ?? "") < ($1.item.expiresOn ?? "") }
    }

    /// Finds a product by name (case-insensitive) or creates it. Enforces unique names per household.
    @discardableResult
    public func productNamed(_ name: String, unit: String = "un", category: String? = nil) throws -> Product {
        try store.tx {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            try require(!clean.isEmpty, tr("Escribe el nombre del producto.", "Enter the product name."))
            if let p = try store.list(Product.self, "name = ? COLLATE NOCASE", [clean]).first { return p }
            return try store.save(Product(householdId: try store.hid, name: clean, defaultUnit: unit, category: category))
        }
    }

    @discardableResult
    public func saveProduct(_ p: Product) throws -> Product {
        try store.tx {
            let name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let clash = !(try store.list(Product.self, "name = ? COLLATE NOCASE AND id <> ?", [name, p.id]).isEmpty)
            try require(!clash, tr("Ya existe un producto con ese nombre.", "A product with that name already exists."))
            var x = p; x.name = name
            return try store.save(x)
        }
    }

    @discardableResult public func saveLocation(_ l: StorageLocation) throws -> StorageLocation { try store.save(l) }
    public func deleteLocation(_ id: String) throws {
        try store.tx {
            try store.db.execute("UPDATE inventory_item SET location_id = NULL WHERE location_id = ?", [id])
            try store.softDelete("storage_location", id)
        }
    }

    /// Creates or edits a stock row; quantity changes are recorded as ADJUST movements.
    @discardableResult
    public func saveItem(_ item: InventoryItem) throws -> InventoryItem {
        try store.tx {
            let before = try store.get(InventoryItem.self, item.id)
            let saved = try store.save(item)
            let delta = item.quantityMilli - (before?.quantityMilli ?? 0)
            if delta != 0 { try record(item.id, delta, .ADJUST) }
            return saved
        }
    }

    public func deleteItem(_ id: String) throws { try store.softDelete("inventory_item", id) }

    /// Adds (positive) or removes (negative) quantity, clamped at zero, with a movement. Returns the applied delta.
    @discardableResult
    public func adjust(_ itemId: String, _ deltaMilli: Int64, _ reason: MovementReason, sourceType: String? = nil, sourceId: String? = nil) throws -> Int64 {
        try store.tx {
            guard var item = try store.get(InventoryItem.self, itemId) else {
                throw HomeError.user(tr("La existencia no existe.", "This stock item no longer exists."))
            }
            let newQty = max(item.quantityMilli + deltaMilli, 0)
            let applied = newQty - item.quantityMilli
            if applied == 0 { return 0 }
            item.quantityMilli = newQty
            let pname = try productName(item.productId)
            try store.save(item, activity: "\(reason.label): \(pname)")
            try record(itemId, applied, reason, sourceType, sourceId)
            return applied
        }
    }

    /// Adds stock for a product, reusing the first matching row with the same unit.
    @discardableResult
    public func addStock(_ productId: String, _ qtyMilli: Int64, _ unit: String, _ reason: MovementReason, sourceType: String? = nil, sourceId: String? = nil) throws -> Int64 {
        try store.tx {
            let item: InventoryItem
            if let existing = try store.list(InventoryItem.self, "product_id = ? AND unit = ?", [productId, unit], order: "quantity_milli DESC").first {
                item = existing
            } else {
                item = try store.save(InventoryItem(householdId: try store.hid, productId: productId, locationId: try defaultLocationFor(productId), unit: unit))
            }
            return try adjust(item.id, qtyMilli, reason, sourceType: sourceType, sourceId: sourceId)
        }
    }

    /// Total available quantity of a product in a unit.
    public func available(_ productId: String, _ unit: String) throws -> Int64 {
        try store.scalar("SELECT SUM(quantity_milli) FROM inventory_item WHERE household_id = ? AND deleted_at IS NULL AND product_id = ? AND unit = ?",
                         [try store.hid, productId, unit])
    }

    /// Consumes quantity across rows of a product (earliest expiry first). Returns the consumed amount.
    @discardableResult
    public func consume(_ productId: String, _ qtyMilli: Int64, _ unit: String, _ reason: MovementReason, sourceType: String? = nil, sourceId: String? = nil) throws -> Int64 {
        try store.tx {
            var left = qtyMilli
            for row in try store.list(InventoryItem.self, "product_id = ? AND unit = ? AND quantity_milli > 0", [productId, unit], order: "expires_on IS NULL, expires_on") {
                if left <= 0 { break }
                left += try adjust(row.id, -left, reason, sourceType: sourceType, sourceId: sourceId) // adjust returns a negative applied delta
            }
            return qtyMilli - left
        }
    }

    public func movements(_ itemId: String) throws -> [InventoryMovement] {
        try store.list(InventoryMovement.self, "inventory_item_id = ?", [itemId], order: "occurred_at DESC", limit: 50)
    }

    private func record(_ itemId: String, _ delta: Int64, _ reason: MovementReason, _ sourceType: String? = nil, _ sourceId: String? = nil) throws {
        try store.save(InventoryMovement(householdId: try store.hid, inventoryItemId: itemId, deltaMilli: delta, reason: reason,
                                         sourceType: sourceType, sourceId: sourceId, occurredAt: Dates.nowMs()),
                       activity: tr("Movimiento de inventario: \(reason.label)", "Inventory movement: \(reason.label)"))
    }

    private func productName(_ id: String) throws -> String { try store.get(Product.self, id)?.name ?? tr("producto", "product") }

    private func defaultLocationFor(_ productId: String) throws -> String? {
        if let id = try store.list(InventoryItem.self, "product_id = ? AND location_id IS NOT NULL", [productId]).first?.locationId { return id }
        return Defaults.PANTRY.firstIn(try locations(), { $0.name })?.id
    }
}
