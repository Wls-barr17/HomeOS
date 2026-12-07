import Foundation
import Combine

/// Signed-in identity. userKey = Firebase UID, or "local:<users.id>" in local mode.
public struct Session: Codable, Equatable, Sendable {
    public let userKey: String
    public let name: String
    public let email: String
    public let householdId: String
    public let cloud: Bool
    public let localUserId: Int64?

    public init(userKey: String, name: String, email: String, householdId: String, cloud: Bool, localUserId: Int64? = nil) {
        self.userKey = userKey; self.name = name; self.email = email; self.householdId = householdId; self.cloud = cloud; self.localUserId = localUserId
    }

    public var firebaseUid: String? { cloud ? userKey : nil }
    public var scope: Scope { Scope(householdId: householdId, actorKey: userKey, cloud: cloud) }
}

/// Persists the session as JSON in UserDefaults and publishes changes.
public final class SessionManager {
    private let defaults: UserDefaults
    private let key: String
    private let subject: CurrentValueSubject<Session?, Never>

    public init(defaults: UserDefaults = .standard, key: String = "homeos_session_v2") {
        self.defaults = defaults; self.key = key
        let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        subject = CurrentValueSubject(saved)
    }

    public var current: Session? { subject.value }
    public var publisher: AnyPublisher<Session?, Never> { subject.eraseToAnyPublisher() }
    public func scope() -> Scope? { current?.scope }

    public func set(_ s: Session) {
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: key) }
        subject.send(s)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
        subject.send(nil)
    }
}

public final class HouseholdService {
    let store: Store
    let sessions: SessionManager
    public let tables: Set<String> = ["household", "household_member", "activity_log"]

    public init(store: Store, sessions: SessionManager) { self.store = store; self.sessions = sessions }

    public func household() throws -> Household? {
        try store.query("SELECT * FROM household WHERE id = ?", [try store.hid]).first.map {
            Household(id: $0.s("id"), name: $0.s("name"), currency: $0.s("currency"), timezone: $0.s("timezone"), ownerUid: $0.sn("owner_uid"))
        }
    }

    public func householdFor(_ userKey: String) throws -> String? {
        try store.query(
            "SELECT m.household_id FROM household_member m JOIN household h ON h.id = m.household_id WHERE m.user_key = ? AND h.deleted_at IS NULL ORDER BY m.joined_at LIMIT 1",
            [userKey]).first?.s("household_id")
    }

    /// Inserts a household row coming from the cloud or created locally (not through the outbox).
    public func upsertHousehold(_ h: Household, member: Member?) throws {
        let now = Dates.nowMs()
        let db = store.db
        try db.transaction {
            let values: [String: Any?] = ["id": h.id, "name": h.name, "currency": h.currency, "timezone": h.timezone, "owner_uid": h.ownerUid, "updated_at": now]
            if try db.update("household", values, where: "id = ?", [h.id]) == 0 {
                var v = values
                v["created_at"] = now; v["created_by"] = member?.userKey
                try db.insert("household", v)
            }
            if let m = member {
                try db.execute("INSERT OR IGNORE INTO household_member (household_id, user_key, display_name, role, joined_at) VALUES (?, ?, ?, ?, ?)",
                               [m.householdId, m.userKey, m.displayName, m.role, now])
            }
        }
        store.notifyChanged(["household", "household_member"])
    }

    /// Changes how amounts are shown. Stored values are not converted.
    public func setCurrency(_ code: String) throws {
        try require(Money.supported.contains(code), tr("Moneda no soportada.", "Unsupported currency."))
        try store.tx {
            try store.db.execute("UPDATE household SET currency = ?, updated_at = ?, version = version + 1 WHERE id = ?", [code, Dates.nowMs(), try store.hid])
            try store.logAutomation("household", try store.hid, tr("Moneda del hogar: \(code)", "Household currency: \(code)"))
        }
        applyCurrency()
        store.notifyChanged(["household"])
    }

    /// Points the app-wide money formatter at the current household's currency.
    public func applyCurrency() { Money.setCurrency((try? household())?.currency) }

    public func rename(_ name: String) throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try require(!clean.isEmpty, tr("Escribe un nombre para el hogar.", "Enter a name for the household."))
        try store.tx {
            try store.db.execute("UPDATE household SET name = ?, updated_at = ?, version = version + 1 WHERE id = ?", [clean, Dates.nowMs(), try store.hid])
            try store.logAutomation("household", try store.hid, tr("Hogar renombrado: \(clean)", "Household renamed: \(clean)"))
        }
        store.notifyChanged(["household"])
    }

    public func members() throws -> [Member] {
        try store.query("SELECT * FROM household_member WHERE household_id = ?", [try store.hid]).map {
            Member(householdId: $0.s("household_id"), userKey: $0.s("user_key"), displayName: $0.s("display_name"), role: $0.s("role"))
        }
    }

    public func activity(limit: Int = 200) throws -> [ActivityEntry] {
        try store.query("SELECT * FROM activity_log WHERE household_id = ? AND deleted_at IS NULL ORDER BY created_at DESC LIMIT \(limit)", [try store.hid]).map {
            ActivityEntry(id: $0.s("id"), entityType: $0.s("entity_type"), action: $0.s("action"), summary: $0.s("summary"), actorKey: $0.sn("actor_key"), createdAt: $0.l("created_at"))
        }
    }

    /// Default accounts, categories, locations and a first shopping list. Requires an active session.
    public func seed() throws {
        try store.tx {
            if !(try store.list(FinanceCategory.self).isEmpty) { return }
            let hid = try store.hid
            for (d, t) in [(Defaults.CASH, AccountType.CASH), (Defaults.SAVINGS, AccountType.SAVINGS)] {
                try store.save(Account(householdId: hid, name: d.label, type: t))
            }
            for d in Defaults.EXPENSE_CATEGORIES + Defaults.INCOME_CATEGORIES {
                try store.save(FinanceCategory(householdId: hid, name: d.label, kind: d.kind!, color: d.color!, isDefault: true))
            }
            for (i, d) in Defaults.LOCATIONS.enumerated() {
                try store.save(StorageLocation(householdId: hid, name: d.label, sortOrder: i))
            }
            try store.save(ShoppingList(householdId: hid, name: Defaults.GROCERY_LIST.label))
        }
    }

    /// Creates a household for a new user and makes it the active session.
    @discardableResult
    public func createFor(userKey: String, name: String, email: String, cloud: Bool, localUserId: Int64?) throws -> Session {
        let first = name.components(separatedBy: " ").first ?? name
        let h = Household(name: Defaults.householdName(first), ownerUid: cloud ? userKey : nil)
        try upsertHousehold(h, member: Member(householdId: h.id, userKey: userKey, displayName: name, role: "OWNER"))
        let s = Session(userKey: userKey, name: name, email: email, householdId: h.id, cloud: cloud, localUserId: localUserId)
        sessions.set(s)
        try seed()
        return s
    }
}
