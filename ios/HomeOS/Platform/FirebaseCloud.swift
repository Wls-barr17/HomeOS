import Foundation
import HomeOSKit
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

/// Firebase Authentication behind HomeOSKit's `CloudAuth`. Active only when GoogleService-Info.plist is bundled.
final class FirebaseCloudAuth: CloudAuth {
    var isConfigured: Bool { FirebaseApp.app() != nil }

    func register(name: String, email: String, password: String) async throws -> (uid: String, name: String, email: String) {
        let result = try await Auth.auth().createUser(withEmail: email, password: password)
        let change = result.user.createProfileChangeRequest()
        change.displayName = name
        try? await change.commitChanges()
        return (result.user.uid, name, result.user.email ?? email)
    }

    func signIn(email: String, password: String) async throws -> (uid: String, name: String, email: String) {
        let result = try await Auth.auth().signIn(withEmail: email, password: password)
        let user = result.user
        return (user.uid, user.displayName ?? String(email.split(separator: "@").first ?? ""), user.email ?? email)
    }

    func signOut() { try? Auth.auth().signOut() }

    func sendPasswordReset(email: String) async throws { try await Auth.auth().sendPasswordReset(withEmail: email) }
}

/// Firestore behind HomeOSKit's `SyncRemote`, with the same document layout as Android:
/// households/{hid}, households/{hid}/members/{uid}, households/{hid}/{collection}/{id}, users/{uid}.
final class FirestoreRemote: SyncRemote {
    private var db: Firestore { Firestore.firestore() }
    private func household(ref hid: String) -> DocumentReference { db.collection("households").document(hid) }

    func commit(householdId: String, writes: [(collection: String, id: String, data: [String: Any])]) async throws {
        let batch = db.batch()
        for w in writes {
            var data = w.data
            data["server_updated_at"] = FieldValue.serverTimestamp()
            batch.setData(data, forDocument: household(ref: householdId).collection(w.collection).document(w.id))
        }
        try await batch.commit()
    }

    func household(_ householdId: String) async throws -> [String: Any]? {
        let snap = try await household(ref: householdId).getDocument()
        return snap.exists ? (snap.data() ?? [:]) : nil
    }

    func members(_ householdId: String) async throws -> [RemoteDoc] {
        try await household(ref: householdId).collection("members").getDocuments().documents
            .map { RemoteDoc(id: $0.documentID, data: $0.data(), serverUpdatedAtMs: nil) }
    }

    func changes(householdId: String, collection: String, sinceMs: Int64, limit: Int) async throws -> [RemoteDoc] {
        let since = Timestamp(date: Date(timeIntervalSince1970: Double(sinceMs) / 1000))
        let page = try await household(ref: householdId).collection(collection)
            .whereField("server_updated_at", isGreaterThan: since)
            .order(by: "server_updated_at").limit(to: limit).getDocuments()
        return page.documents.map { d in
            var data = d.data()
            let ts = (data.removeValue(forKey: "server_updated_at") as? Timestamp).map { Int64(($0.dateValue().timeIntervalSince1970 * 1000).rounded()) }
            return RemoteDoc(id: d.documentID, data: data, serverUpdatedAtMs: ts)
        }
    }

    func updateHousehold(_ householdId: String, fields: [String: Any]) async throws {
        try await household(ref: householdId).updateData(fields)
    }

    func publishHousehold(_ h: Household, owner: Member, email: String) async throws {
        let now = Dates.nowMs()
        let batch = db.batch()
        let doc = household(ref: h.id)
        batch.setData(["id": h.id, "name": h.name, "currency": h.currency, "timezone": h.timezone, "owner_uid": owner.userKey, "created_at": now], forDocument: doc)
        batch.setData(["role": owner.role, "display_name": owner.displayName, "joined_at": now], forDocument: doc.collection("members").document(owner.userKey))
        batch.setData(["displayName": owner.displayName, "email": email, "default_household_id": h.id],
                      forDocument: db.collection("users").document(owner.userKey), merge: true)
        try await batch.commit()
    }

    func findHousehold(uid: String) async throws -> (Household, Member)? {
        let user = try await db.collection("users").document(uid).getDocument()
        guard let hid = user.get("default_household_id") as? String else { return nil }
        let h = try await household(ref: hid).getDocument()
        guard h.exists else { return nil }
        let m = try await household(ref: hid).collection("members").document(uid).getDocument()
        let household = Household(id: hid, name: h.get("name") as? String ?? tr("Hogar", "Home"), currency: h.get("currency") as? String ?? "COP",
                                  timezone: h.get("timezone") as? String ?? "America/Bogota", ownerUid: h.get("owner_uid") as? String)
        let member = Member(householdId: hid, userKey: uid,
                            displayName: m.get("display_name") as? String ?? (user.get("displayName") as? String ?? tr("Yo", "Me")),
                            role: m.get("role") as? String ?? "MEMBER")
        return (household, member)
    }
}
