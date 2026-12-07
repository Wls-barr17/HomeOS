import Foundation
import Combine

/// Who is writing and in which household.
public struct Scope: Equatable, Sendable {
    public let householdId: String, actorKey: String, cloud: Bool
    public init(householdId: String, actorKey: String, cloud: Bool) { self.householdId = householdId; self.actorKey = actorKey; self.cloud = cloud }
}

public enum HomeError: LocalizedError, Equatable {
    /// A message meant for the user (already translated).
    case user(String)
    public var errorDescription: String? { if case .user(let m) = self { return m }; return nil }
}

/// `require(cond) { tr(...) }` as on Android: throws a user-facing error.
@inline(__always) public func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw HomeError.user(message()) }
}

/// Maps a model to/from one SQLite table. Bookkeeping columns are owned by `Store`.
public protocol Entity: Identifiable where ID == String {
    static var table: String { get }
    init(row: Row)
    /// Column → value for the model's own columns (including id and household_id).
    var columns: [String: Any?] { get }
    /// Short text for the activity history.
    var label: String { get }
}

/// Single write path for all synced tables. In one SQLite transaction it stamps bookkeeping columns, writes the row,
/// appends to sync_outbox (cloud sessions) and activity_log, then notifies observers after commit.
public final class Store {
    public let db: SQLiteDatabase
    private let scopeProvider: () -> Scope?
    /// Emits the set of tables touched by each committed write.
    public let changes = PassthroughSubject<Set<String>, Never>()
    public var onCommitted: ((Set<String>) -> Void)?
    private var pending: Set<String>?

    public init(db: SQLiteDatabase, scope: @escaping () -> Scope?) {
        self.db = db; self.scopeProvider = scope
    }

    public var scope: Scope {
        get throws {
            guard let s = scopeProvider() else { throw HomeError.user(tr("No hay una sesión activa.", "No active session.")) }
            return s
        }
    }
    public var hid: String { get throws { try scope.householdId } }

    // MARK: Transactions

    @discardableResult
    public func tx<R>(_ block: () throws -> R) throws -> R {
        try db.sync {
            let outer = pending == nil
            if outer { pending = [] }
            do {
                let r = try db.transaction(block)
                if outer { flush() }
                return r
            } catch {
                if outer { pending = nil }
                throw error
            }
        }
    }

    private func flush() {
        let touched = pending ?? []
        pending = nil
        guard !touched.isEmpty else { return }
        let emit = { [weak self] in
            self?.changes.send(touched)
            self?.onCommitted?(touched)
        }
        if Thread.isMainThread { emit() } else { DispatchQueue.main.async(execute: emit) }
    }

    public func notifyChanged(_ tables: Set<String>) {
        if Thread.isMainThread { changes.send(tables) } else { DispatchQueue.main.async { self.changes.send(tables) } }
    }

    private func touch(_ table: String) {
        if pending != nil { pending!.insert(table) } else { notifyChanged([table]) }
    }

    // MARK: Writes

    @discardableResult
    public func save<T: Entity>(_ e: T, activity: String? = nil) throws -> T {
        try tx {
            let now = Dates.nowMs()
            let scope = try self.scope
            var values = e.columns
            let existing = try db.query("SELECT version FROM \(T.table) WHERE id = ?", [e.id]).first
            values["updated_at"] = now
            values["deleted_at"] = SQLValue.null
            if let existing {
                values["version"] = existing.l("version") + 1
                _ = try db.update(T.table, values, where: "id = ?", [e.id])
            } else {
                values["created_at"] = now; values["created_by"] = scope.actorKey; values["version"] = Int64(1)
                try db.insert(T.table, values)
            }
            let label = Store.entityLabels[T.table] ?? T.table
            let summary = activity ?? "\(existing == nil ? tr("Alta", "Added") : tr("Edición", "Edited")) · \(label): \(e.label)"
            try afterWrite(T.table, e.id, existing == nil ? "CREATE" : "UPDATE", summary)
            return e
        }
    }

    public func softDelete(_ table: String, _ id: String, summary: String? = nil) throws {
        try tx {
            let now = Dates.nowMs()
            let changed = try db.update(table, ["deleted_at": now, "updated_at": now], where: "id = ? AND household_id = ? AND deleted_at IS NULL", [id, try hid])
            if changed > 0 {
                try db.execute("UPDATE \(table) SET version = version + 1 WHERE id = ?", [id])
                let label = Store.entityLabels[table] ?? table
                try afterWrite(table, id, "DELETE", summary ?? tr("Eliminación · \(label)", "Deleted · \(label)"))
            }
        }
    }

    /// Free-form activity entry for automations (e.g. "Purchase closed: expense + inventory").
    public func logAutomation(_ entityType: String, _ entityId: String, _ summary: String) throws {
        try tx { try log(entityType, entityId, "AUTOMATION", summary) }
    }

    private func afterWrite(_ table: String, _ id: String, _ action: String, _ summary: String) throws {
        try enqueue(table, id)
        try log(table, id, action, summary)
        touch(table)
    }

    private func log(_ entityType: String, _ entityId: String, _ action: String, _ summary: String) throws {
        let now = Dates.nowMs(), scope = try self.scope, logId = newId()
        try db.insert("activity_log", [
            "id": logId, "household_id": scope.householdId, "actor_key": scope.actorKey, "entity_type": entityType,
            "entity_id": entityId, "action": action, "summary": String(summary.prefix(200)),
            "created_by": scope.actorKey, "created_at": now, "updated_at": now,
        ])
        try enqueue("activity_log", logId)
        touch("activity_log")
    }

    private func enqueue(_ table: String, _ id: String) throws {
        let scope = try self.scope
        guard scope.cloud, let collection = Schema.collection(of: table),
              let row = try db.query("SELECT * FROM \(table) WHERE id = ?", [id]).first else { return }
        let payload = String(data: try JSONSerialization.data(withJSONObject: row.json, options: [.sortedKeys]), encoding: .utf8)!
        // Only the latest state of an entity needs to be pushed.
        try db.execute("DELETE FROM sync_outbox WHERE household_id = ? AND collection = ? AND entity_id = ?", [scope.householdId, collection, id])
        try db.insert("sync_outbox", ["household_id": scope.householdId, "collection": collection, "entity_id": id, "payload": payload, "created_at": Dates.nowMs()])
    }

    // MARK: Reads

    public func get<T: Entity>(_ type: T.Type, _ id: String) throws -> T? {
        try db.query("SELECT * FROM \(T.table) WHERE id = ? AND household_id = ? AND deleted_at IS NULL", [id, try hid]).first.map(T.init(row:))
    }

    public func list<T: Entity>(_ type: T.Type, _ whereClause: String? = nil, _ args: [Any?] = [], order: String? = nil, limit: Int? = nil) throws -> [T] {
        var sql = "SELECT * FROM \(T.table) WHERE household_id = ? AND deleted_at IS NULL"
        if let w = whereClause, !w.isEmpty { sql += " AND (\(w))" }
        if let order { sql += " ORDER BY \(order)" }
        if let limit { sql += " LIMIT \(limit)" }
        return try db.query(sql, [try hid] + args).map(T.init(row:))
    }

    public func scalar(_ sql: String, _ args: [Any?] = []) throws -> Int64 { try db.scalar(sql, args) }
    public func query(_ sql: String, _ args: [Any?] = []) throws -> [Row] { try db.query(sql, args) }

    /// Publishes `query()` now and again whenever any of `tables` changes (on the main thread).
    public func observe<R>(_ tables: Set<String>, _ query: @escaping () throws -> R) -> AnyPublisher<R, Never> {
        changes
            .filter { !$0.isDisjoint(with: tables) }
            .map { _ in () }
            .prepend(())
            .debounce(for: .milliseconds(30), scheduler: DispatchQueue.main)
            .compactMap { _ in try? query() }
            .eraseToAnyPublisher()
    }

    /// Display names for the activity history, by table.
    public static var entityLabels: [String: String] {
        [
            "account": tr("Cuenta", "Account"), "category": tr("Categoría", "Category"),
            "fin_transaction": tr("Movimiento", "Transaction"), "budget": tr("Presupuesto", "Budget"),
            "bill": tr("Factura", "Bill"), "savings_goal": tr("Meta de ahorro", "Savings goal"),
            "product": tr("Producto", "Product"), "storage_location": tr("Ubicación", "Location"),
            "inventory_item": tr("Inventario", "Inventory"), "inventory_movement": tr("Movimiento de inventario", "Inventory movement"),
            "shopping_list": tr("Lista de compras", "Shopping list"), "shopping_item": tr("Producto de compra", "Shopping item"),
            "task": tr("Tarea", "Task"), "reminder": tr("Recordatorio", "Reminder"), "recipe": tr("Receta", "Recipe"),
            "recipe_ingredient": tr("Ingrediente", "Ingredient"), "meal_plan_entry": tr("Comida", "Meal"),
            "calendar_event": tr("Evento", "Event"), "laundry_load": tr("Lavada", "Laundry load"),
            "waste_schedule": tr("Residuos", "Waste"), "asset": tr("Activo", "Asset"), "repair": tr("Reparación", "Repair"),
            "maintenance_plan": tr("Mantenimiento", "Maintenance"), "document": tr("Documento", "Document"),
        ]
    }
}
