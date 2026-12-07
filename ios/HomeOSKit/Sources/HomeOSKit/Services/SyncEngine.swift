import Foundation

/// One remote document as the engine needs it: its fields and the server time it was last written.
public struct RemoteDoc {
    public let id: String
    public let data: [String: Any]
    /// `server_updated_at` in ms (set by the server on every write).
    public let serverUpdatedAtMs: Int64?
    public init(id: String, data: [String: Any], serverUpdatedAtMs: Int64?) { self.id = id; self.data = data; self.serverUpdatedAtMs = serverUpdatedAtMs }
}

/// The cloud side of sync (Firestore in the app; an in-memory fake in tests). Same document layout as Android:
/// `households/{hid}`, `households/{hid}/members/{uid}`, `households/{hid}/{collection}/{id}`, `users/{uid}`.
public protocol SyncRemote: AnyObject {
    /// Writes all documents in one batch; the server stamps `server_updated_at` on each.
    func commit(householdId: String, writes: [(collection: String, id: String, data: [String: Any])]) async throws
    func household(_ householdId: String) async throws -> [String: Any]?
    func members(_ householdId: String) async throws -> [RemoteDoc]
    /// Documents of `collection` with server_updated_at > sinceMs, ascending, at most `limit`.
    func changes(householdId: String, collection: String, sinceMs: Int64, limit: Int) async throws -> [RemoteDoc]
    func updateHousehold(_ householdId: String, fields: [String: Any]) async throws
    /// Household, owner membership and the user's profile pointer, in one batch.
    func publishHousehold(_ h: Household, owner: Member, email: String) async throws
    /// The user's household on a new device / reinstall.
    func findHousehold(uid: String) async throws -> (Household, Member)?
}

public struct SyncResult: Equatable { public let pushed: Int; public let pulled: Int }

/// SQLite ↔ cloud, ported from Android's SyncEngine. Push: outbox → one batch per 400 (latest state per entity, server
/// timestamp). Pull: per collection, documents with server_updated_at > cursor (with a small overlap), applied with
/// update-then-insert (never REPLACE, which would cascade-delete children). Rows with pending local changes are not
/// overwritten; the next push wins (last write wins).
public final class SyncEngine {
    private let store: Store
    private let households: HouseholdService
    public let remote: SyncRemote
    private var running = false
    private var columnsCache: [String: Set<String>] = [:]
    static let overlapMs: Int64 = 5_000
    static let page = 300

    public init(store: Store, households: HouseholdService, remote: SyncRemote) {
        self.store = store; self.households = households; self.remote = remote
    }

    /// Wires the engine into sign-in: find/publish the household in the cloud and sync right after.
    public func attach(to auth: AuthService) {
        auth.findCloudHousehold = { [weak self] uid in try await self?.remote.findHousehold(uid: uid) }
        auth.publishHousehold = { [weak self] h, m, email in try await self?.remote.publishHousehold(h, owner: m, email: email) }
        auth.afterCloudSession = { [weak self] _ in _ = try await self?.sync() }
    }

    @discardableResult
    public func sync() async throws -> SyncResult {
        if running { return SyncResult(pushed: 0, pulled: 0) }
        running = true
        defer { running = false }
        let pushed = try await push()
        try await pushHouseholdMeta()
        let pulled = try await pull()
        store.notifyChanged(["sync_outbox"])
        return SyncResult(pushed: pushed, pulled: pulled)
    }

    public func pendingCount() -> Int64 {
        (try? store.scalar("SELECT COUNT(*) FROM sync_outbox WHERE household_id = ?", [try store.hid])) ?? 0
    }
    public func lastError() -> String? {
        (try? store.query("SELECT last_error FROM sync_outbox WHERE household_id = ? AND last_error IS NOT NULL ORDER BY id DESC LIMIT 1", [try store.hid]))?.first?.sn("last_error")
    }

    // MARK: Push

    private func push() async throws -> Int {
        let hid = try store.hid
        var total = 0
        while true {
            let rows = try store.query("SELECT id, collection, entity_id, payload FROM sync_outbox WHERE household_id = ? ORDER BY id LIMIT 400", [hid])
            if rows.isEmpty { return total }
            let writes: [(collection: String, id: String, data: [String: Any])] = rows.map { r in
                let obj = (try? JSONSerialization.jsonObject(with: Data(r.s("payload").utf8))) as? [String: Any] ?? [:]
                return (r.s("collection"), r.s("entity_id"), obj)
            }
            let ids = rows.map { String($0.l("id")) }.joined(separator: ",")
            do {
                try await remote.commit(householdId: hid, writes: writes)
            } catch {
                try? store.db.execute("UPDATE sync_outbox SET attempts = attempts + 1, last_error = ? WHERE id IN (\(ids))", [String(error.localizedDescription.prefix(300))])
                throw error
            }
            try store.db.execute("DELETE FROM sync_outbox WHERE id IN (\(ids))")
            total += rows.count
        }
    }

    /// Household name/currency are not in the outbox: push them when edited locally since the last sync, so the
    /// pull that follows does not overwrite an offline change.
    private func pushHouseholdMeta() async throws {
        let hid = try store.hid
        guard let row = try store.query("SELECT name, currency, updated_at, COALESCE(server_updated_at, 0) AS s FROM household WHERE id = ?", [hid]).first,
              row.l("updated_at") > row.l("s") else { return }
        guard try await remote.household(hid) != nil else { return }
        try await remote.updateHousehold(hid, fields: ["name": row.s("name"), "currency": row.s("currency")])
        try store.db.execute("UPDATE household SET server_updated_at = updated_at WHERE id = ?", [hid])
    }

    public func pushCurrency(_ code: String) async throws { try await remote.updateHousehold(try store.hid, fields: ["currency": code]) }
    public func pushHouseholdName(_ name: String) async throws { try await remote.updateHousehold(try store.hid, fields: ["name": name]) }

    // MARK: Pull

    private func pull() async throws -> Int {
        let hid = try store.hid
        // Household and members first.
        if let h = try await remote.household(hid) {
            let members = try await remote.members(hid)
            try households.upsertHousehold(Household(id: hid, name: h["name"] as? String ?? tr("Hogar", "Home"), currency: h["currency"] as? String ?? "COP",
                                                     timezone: h["timezone"] as? String ?? "America/Bogota", ownerUid: h["owner_uid"] as? String), member: nil)
            if let current = try households.household() {
                for m in members {
                    try households.upsertHousehold(current, member: Member(householdId: hid, userKey: m.id, displayName: m.data["display_name"] as? String ?? tr("Miembro", "Member"),
                                                                            role: m.data["role"] as? String ?? "MEMBER"))
                }
            }
            // The cloud copy is now the local one: nothing pending for the household metadata.
            try store.db.execute("UPDATE household SET server_updated_at = updated_at WHERE id = ?", [hid])
            households.applyCurrency()
        }

        var fetched: [(table: String, collection: String, doc: RemoteDoc)] = []
        var cursors: [String: Int64] = [:]
        for (table, collection) in Schema.synced {
            let cursor = try store.scalar("SELECT cursor_ms FROM sync_state WHERE household_id = ? AND collection = ?", [hid, collection])
            var since = max(0, cursor - SyncEngine.overlapMs)
            var maxTs = cursor
            while true {
                let page = try await remote.changes(householdId: hid, collection: collection, sinceMs: since, limit: SyncEngine.page)
                for d in page {
                    fetched.append((table, collection, d))
                    if let ts = d.serverUpdatedAtMs, ts > maxTs { maxTs = ts }
                }
                guard page.count >= SyncEngine.page, let last = page.last?.serverUpdatedAtMs else { break }
                since = last
            }
            cursors[collection] = maxTs
        }

        var applied = 0
        var touched: Set<String> = []
        try store.db.transaction {
            // Parents may arrive after children across collections; check FKs at commit time.
            try store.db.execute("PRAGMA defer_foreign_keys = ON")
            for f in fetched {
                if try apply(f.table, f.collection, f.doc, hid) { applied += 1; touched.insert(f.table) }
            }
            for (collection, ms) in cursors {
                try store.db.execute("""
                    INSERT INTO sync_state(household_id, collection, cursor_ms) VALUES(?,?,?)
                    ON CONFLICT(household_id, collection) DO UPDATE SET cursor_ms = excluded.cursor_ms
                    """, [hid, collection, ms])
            }
        }
        if !touched.isEmpty { store.notifyChanged(touched.union(["household"])) }
        return applied
    }

    private func apply(_ table: String, _ collection: String, _ doc: RemoteDoc, _ hid: String) throws -> Bool {
        let data = doc.data
        guard let id = data["id"] as? String, data["household_id"] as? String == hid, let remoteTs = doc.serverUpdatedAtMs else { return false }
        let pending = try store.scalar("SELECT COUNT(*) FROM sync_outbox WHERE household_id = ? AND collection = ? AND entity_id = ?", [hid, collection, id]) > 0
        if pending { return false }
        let local = try store.query("SELECT server_updated_at FROM \(table) WHERE id = ?", [id]).first
        let localTs = local.map { $0.ln("server_updated_at") ?? -1 }
        if let l = localTs, l >= remoteTs { return false }

        let cols = try columns(table)
        var values: [String: Any?] = [:]
        for (k, v) in data where cols.contains(k) && k != "server_updated_at" {
            switch v {
            case is NSNull: values[k] = SQLValue.null
            case let n as NSNumber:
                // Booleans arrive as NSNumber; integers stay integers, fractions stay doubles.
                if CFGetTypeID(n) == CFBooleanGetTypeID() { values[k] = n.boolValue }
                else if CFNumberIsFloatType(n) { values[k] = n.doubleValue }
                else { values[k] = n.int64Value }
            case let s as String: values[k] = s
            default: values[k] = String(describing: v)
            }
        }
        values["server_updated_at"] = remoteTs
        if localTs == nil { try store.db.insert(table, values) } else { _ = try store.db.update(table, values, where: "id = ?", [id]) }
        return true
    }

    private func columns(_ table: String) throws -> Set<String> {
        if let c = columnsCache[table] { return c }
        let c = Set(try store.query("PRAGMA table_info(\(table))").map { $0.s("name") })
        columnsCache[table] = c
        return c
    }
}
