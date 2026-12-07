import Foundation

/// Generic records for the modules without a dedicated screen (habits, goals, avoided expenses), scoped by household.
/// Local only (not synced), like Android's v1 `records` table.
public final class RecordsService {
    let store: Store
    public let tables: Set<String> = ["records"]

    public init(store: Store) { self.store = store }

    public func records(_ module: HomeModule) throws -> [HomeRecord] {
        try store.query("SELECT * FROM records WHERE household_id = ? AND module = ? ORDER BY updated_at DESC, id DESC", [try store.hid, module.key]).map {
            HomeRecord(id: $0.l("id"), module: HomeModule.of($0.s("module")) ?? .tasks, title: $0.s("title"), details: $0.s("details"),
                       amountMinor: $0.l("amount_minor"), kind: $0.s("kind"), status: $0.s("status"), dueDate: $0.s("due_date"))
        }
    }

    public func saveRecord(_ record: HomeRecord) throws {
        let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        try require(!title.isEmpty, tr("Escribe un título.", "Enter a title."))
        let now = Dates.nowMs()
        let hid = try store.hid
        var values: [String: Any?] = [
            "household_id": hid, "module": record.module.key, "title": title,
            "details": record.details.trimmingCharacters(in: .whitespacesAndNewlines), "amount_minor": max(record.amountMinor, 0),
            "kind": record.kind, "status": record.status, "due_date": record.dueDate, "updated_at": now,
        ]
        if record.id == 0 {
            values["created_at"] = now
            try store.db.insert("records", values)
        } else {
            let changed = try store.db.update("records", values, where: "id = ? AND household_id = ?", [record.id, hid])
            try require(changed == 1, tr("No se encontró el registro para actualizar.", "Couldn't find the record to update."))
        }
        store.notifyChanged(tables)
    }

    public func deleteRecord(_ recordId: Int64) throws {
        try store.db.execute("DELETE FROM records WHERE id = ? AND household_id = ?", [recordId, try store.hid])
        store.notifyChanged(tables)
    }

    /// Totals of the generic finance records by kind (income, expense, saving, avoided).
    public func financeSummary() throws -> FinanceSummary {
        var s = FinanceSummary()
        for r in try store.query("SELECT kind, SUM(amount_minor) AS total FROM records WHERE household_id = ? AND module IN (?, ?) GROUP BY kind",
                                 [try store.hid, HomeModule.finance.key, HomeModule.avoided.key]) {
            switch r.s("kind") {
            case "income": s.incomeMinor = r.l("total")
            case "saving": s.savingsMinor = r.l("total")
            case "avoided": s.avoidedMinor = r.l("total")
            case "expense": s.expensesMinor = r.l("total")
            default: break
            }
        }
        return s
    }
}
