import XCTest
@testable import HomeOSKit

/// In-memory stand-in for Firestore: a server clock stamps `server_updated_at` on every write.
final class FakeRemote: SyncRemote {
    var docs: [String: [String: [String: Any]]] = [:]   // "hid/collection" -> id -> data
    var stamps: [String: Int64] = [:]                   // "hid/collection/id" -> ms
    var households: [String: [String: Any]] = [:]
    var membersByHousehold: [String: [String: [String: Any]]] = [:]
    var users: [String: String] = [:]                   // uid -> default household
    var clock: Int64 = 1_000_000
    var failNextCommit = false

    private func tick() -> Int64 { clock += 1_000; return clock }

    func commit(householdId: String, writes: [(collection: String, id: String, data: [String: Any])]) async throws {
        if failNextCommit { failNextCommit = false; throw HomeError.user("offline") }
        let now = tick()
        for w in writes {
            docs["\(householdId)/\(w.collection)", default: [:]][w.id] = w.data
            stamps["\(householdId)/\(w.collection)/\(w.id)"] = now
        }
    }
    func household(_ householdId: String) async throws -> [String: Any]? { households[householdId] }
    func members(_ householdId: String) async throws -> [RemoteDoc] {
        (membersByHousehold[householdId] ?? [:]).map { RemoteDoc(id: $0.key, data: $0.value, serverUpdatedAtMs: nil) }
    }
    func changes(householdId: String, collection: String, sinceMs: Int64, limit: Int) async throws -> [RemoteDoc] {
        (docs["\(householdId)/\(collection)"] ?? [:])
            .map { RemoteDoc(id: $0.key, data: $0.value, serverUpdatedAtMs: stamps["\(householdId)/\(collection)/\($0.key)"]) }
            .filter { ($0.serverUpdatedAtMs ?? 0) > sinceMs }
            .sorted { ($0.serverUpdatedAtMs ?? 0) < ($1.serverUpdatedAtMs ?? 0) }
            .prefix(limit).map { $0 }
    }
    func updateHousehold(_ householdId: String, fields: [String: Any]) async throws {
        households[householdId]?.merge(fields) { $1 }
    }
    func publishHousehold(_ h: Household, owner: Member, email: String) async throws {
        households[h.id] = ["id": h.id, "name": h.name, "currency": h.currency, "timezone": h.timezone, "owner_uid": owner.userKey]
        membersByHousehold[h.id, default: [:]][owner.userKey] = ["role": owner.role, "display_name": owner.displayName]
        users[owner.userKey] = h.id
    }
    func findHousehold(uid: String) async throws -> (Household, Member)? {
        guard let hid = users[uid], let h = households[hid] else { return nil }
        let m = membersByHousehold[hid]?[uid] ?? [:]
        return (Household(id: hid, name: h["name"] as? String ?? "", currency: h["currency"] as? String ?? "COP", ownerUid: h["owner_uid"] as? String),
                Member(householdId: hid, userKey: uid, displayName: m["display_name"] as? String ?? "", role: m["role"] as? String ?? "MEMBER"))
    }
}

final class FakeCloudAuth: CloudAuth {
    var isConfigured: Bool { true }
    var signedOut = false
    func register(name: String, email: String, password: String) async throws -> (uid: String, name: String, email: String) { ("uid-" + email, name, email) }
    func signIn(email: String, password: String) async throws -> (uid: String, name: String, email: String) { ("uid-" + email, "Ana", email) }
    func signOut() { signedOut = true }
    func sendPasswordReset(email: String) async throws {}
}

final class SyncTests: XCTestCase {
    private var dirs: [URL] = []
    override func setUp() { I18n.shared.set(.en) }
    override func tearDown() { dirs.forEach { try? FileManager.default.removeItem(at: $0) }; Money.setCurrency(nil) }

    private func device(_ remote: FakeRemote) throws -> HomeContainer {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("homeos-sync-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        let defaults = UserDefaults(suiteName: "homeos-sync-\(UUID().uuidString)")!
        return try HomeContainer(databasePath: dir.appendingPathComponent("db.sqlite").path, defaults: defaults, filesDirectory: dir,
                                 cloud: FakeCloudAuth(), remote: remote)
    }

    func testTwoDevicesShareAHouseholdAndLastWriteWins() async throws {
        let remote = FakeRemote()
        let a = try device(remote)
        XCTAssertNotNil(a.sync)
        let sa = try await a.auth.register(name: "Ana Prueba", email: "ana@x.co", password: "ClaveSegura2026")
        XCTAssertTrue(sa.cloud)
        XCTAssertNotNil(remote.households[sa.householdId], "household published on register")
        // Seed data went through the outbox and was pushed by the post-sign-in sync.
        XCTAssertEqual(a.sync!.pendingCount(), 0)
        XCTAssertFalse((remote.docs["\(sa.householdId)/categories"] ?? [:]).isEmpty)

        let cash = try a.finance.accounts().first { $0.type == .CASH }!
        let groceries = try Defaults.GROCERIES.firstIn(a.finance.categories(.EXPENSE)) { $0.name }!
        let txn = try a.finance.saveTransaction(Txn(householdId: sa.householdId, type: .EXPENSE, amountMinor: 50_000_00, accountId: cash.id,
                                                    categoryId: groceries.id, occurredOn: Dates.today().iso, description: "Market"))
        XCTAssertGreaterThan(a.sync!.pendingCount(), 0)
        let r1 = try await a.sync!.sync()
        XCTAssertGreaterThan(r1.pushed, 0)

        // Second device: same account finds the household in the cloud and pulls everything.
        let b = try device(remote)
        let sb = try await b.auth.signIn(email: "ana@x.co", password: "ClaveSegura2026")
        XCTAssertEqual(sb.householdId, sa.householdId)
        XCTAssertEqual(try b.finance.transactions(Dates.month()).map(\.description), ["Market"])
        XCTAssertEqual(try b.finance.accounts().count, try a.finance.accounts().count)

        // B edits the transaction; A pulls the newer version.
        var edited = try b.store.get(Txn.self, txn.id)!
        edited.description = "Supermarket"
        try b.finance.saveTransaction(edited)
        try await b.sync!.sync()
        try await a.sync!.sync()
        XCTAssertEqual(try a.store.get(Txn.self, txn.id)?.description, "Supermarket")

        // A local change that is still pending is not overwritten by an older remote copy.
        var local = try a.store.get(Txn.self, txn.id)!
        local.description = "Local wins"
        try a.finance.saveTransaction(local)
        remote.failNextCommit = true
        do { try await a.sync!.sync(); XCTFail("commit should fail") } catch {}
        XCTAssertNotNil(a.sync!.lastError())
        XCTAssertEqual(try a.store.get(Txn.self, txn.id)?.description, "Local wins")
        try await a.sync!.sync()
        XCTAssertEqual(a.sync!.pendingCount(), 0)
        try await b.sync!.sync()
        XCTAssertEqual(try b.store.get(Txn.self, txn.id)?.description, "Local wins")

        // Soft deletes travel as normal writes.
        try a.finance.deleteTransaction(txn.id)
        try await a.sync!.sync(); try await b.sync!.sync()
        XCTAssertNil(try b.store.get(Txn.self, txn.id))
    }

    func testOfflineCurrencyChangeIsPushedBeforePull() async throws {
        let remote = FakeRemote()
        let a = try device(remote)
        let s = try await a.auth.register(name: "Ana", email: "c@x.co", password: "ClaveSegura2026")
        try await Task.sleep(nanoseconds: 5_000_000)
        try a.households.setCurrency("USD")
        try await a.sync!.sync()
        XCTAssertEqual(remote.households[s.householdId]?["currency"] as? String, "USD")
        XCTAssertEqual(try a.households.household()?.currency, "USD")
        XCTAssertEqual(Money.currency, "USD")
    }
}
