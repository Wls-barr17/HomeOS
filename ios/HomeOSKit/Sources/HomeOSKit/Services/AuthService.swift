import Foundation

/// Cloud identity provider (Firebase Auth in the app). Errors thrown should carry user-facing messages.
public protocol CloudAuth: AnyObject {
    var isConfigured: Bool { get }
    func register(name: String, email: String, password: String) async throws -> (uid: String, name: String, email: String)
    func signIn(email: String, password: String) async throws -> (uid: String, name: String, email: String)
    func signOut()
    func sendPasswordReset(email: String) async throws
}

let emailPattern = #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#

/// Local accounts (PBKDF2 in the `users` table) when the cloud is not configured; `CloudAuth` otherwise.
/// After sign-in the user's household is found (locally, then in the cloud through `findCloudHousehold`) or created.
public final class AuthService {
    let db: SQLiteDatabase
    public let cloud: CloudAuth?
    let sessions: SessionManager
    let households: HouseholdService

    /// Sync hooks, set by whoever ports the sync engine. All optional; without them a cloud user gets a new local household.
    /// Finds the household of a cloud user (household + this user's membership).
    public var findCloudHousehold: ((_ uid: String) async throws -> (Household, Member)?)?
    /// Publishes a newly created household (household, owner membership, email).
    public var publishHousehold: ((_ household: Household, _ member: Member, _ email: String) async throws -> Void)?
    /// Runs after a cloud session starts (e.g. a first sync). Errors are ignored, as on Android.
    public var afterCloudSession: ((_ session: Session) async throws -> Void)?

    public init(db: SQLiteDatabase, cloud: CloudAuth?, sessions: SessionManager, households: HouseholdService) {
        self.db = db; self.cloud = cloud; self.sessions = sessions; self.households = households
    }

    public var usesCloud: Bool { cloud?.isConfigured == true }

    @discardableResult
    public func signIn(email: String, password: String) async throws -> Session {
        if usesCloud, let cloud {
            let u = try await cloud.signIn(email: email, password: password)
            return try await cloudSession(uid: u.uid, name: u.name, email: u.email)
        }
        return try localSession(try localSignIn(email: email, password: password))
    }

    @discardableResult
    public func register(name: String, email: String, password: String) async throws -> Session {
        if usesCloud, let cloud {
            let u = try await cloud.register(name: name, email: email, password: password)
            return try await cloudSession(uid: u.uid, name: u.name, email: u.email)
        }
        return try localSession(try localRegister(name: name, email: email, password: password))
    }

    public func sendPasswordReset(email: String) async throws {
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines)
        try require(clean.range(of: emailPattern, options: .regularExpression) != nil, tr("Escribe primero el correo de tu cuenta.", "Enter your account email first."))
        guard usesCloud, let cloud else {
            throw HomeError.user(tr("La recuperación de contraseña necesita una cuenta en la nube.", "Password reset needs a cloud account."))
        }
        try await cloud.sendPasswordReset(email: clean)
    }

    public func signOut() {
        if sessions.current?.cloud == true { cloud?.signOut() }
        sessions.clear()
    }

    /// On start-up: a cloud session without a configured cloud is closed.
    public func validate() {
        guard let s = sessions.current else { return }
        if s.cloud && !usesCloud { sessions.clear() }
    }

    /// Identity used by the generic record modules.
    public func legacyUser() -> HomeUser? {
        sessions.current.map { HomeUser(id: $0.localUserId ?? 0, name: $0.name, email: $0.email, firebaseUid: $0.firebaseUid) }
    }

    // MARK: Local accounts (same rules as Android HomeDatabase)

    public func localRegister(name: String, email: String, password: String) throws -> HomeUser {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        try require((2...80).contains(cleanName.count), tr("Escribe un nombre entre 2 y 80 caracteres.", "Enter a name between 2 and 80 characters."))
        try require(cleanEmail.range(of: emailPattern, options: .regularExpression) != nil, tr("Escribe un correo válido.", "Enter a valid email."))
        try require((8...128).contains(password.utf16.count), tr("La contraseña debe tener al menos 8 caracteres.", "Password must be at least 8 characters."))
        let duplicate = tr("Ya existe una cuenta con ese correo en este dispositivo.", "An account with that email already exists on this device.")
        let existing = try db.scalar("SELECT COUNT(*) FROM users WHERE email = ?", [cleanEmail])
        try require(existing == 0, duplicate)
        let credentials = PasswordHasher.create(password)
        do {
            try db.insert("users", ["name": cleanName, "email": cleanEmail, "salt": credentials.salt, "password_hash": credentials.hash, "created_at": Dates.nowMs()])
        } catch let e as SQLiteError where e.code == 19 /* SQLITE_CONSTRAINT */ {
            throw HomeError.user(duplicate)
        }
        let id = try db.scalar("SELECT id FROM users WHERE email = ?", [cleanEmail])
        return HomeUser(id: id, name: cleanName, email: cleanEmail)
    }

    public func localSignIn(email: String, password: String) throws -> HomeUser {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let wrong = HomeError.user(tr("Correo o contraseña incorrectos.", "Incorrect email or password."))
        guard let row = try db.query("SELECT id, name, email, salt, password_hash FROM users WHERE email = ? LIMIT 1", [cleanEmail]).first,
              let salt = row.data("salt"), let hash = row.data("password_hash") else { throw wrong }
        guard PasswordHasher.verify(password, salt: salt, expected: hash) else { throw wrong }
        return HomeUser(id: row.l("id"), name: row.s("name"), email: row.s("email"))
    }

    public func userById(_ id: Int64) throws -> HomeUser? {
        try db.query("SELECT id, name, email FROM users WHERE id = ? LIMIT 1", [id]).first.map { HomeUser(id: $0.l("id"), name: $0.s("name"), email: $0.s("email")) }
    }

    // MARK: Sessions

    private func localSession(_ user: HomeUser) throws -> Session {
        let key = "local:\(user.id)"
        if let hid = try households.householdFor(key) {
            let s = Session(userKey: key, name: user.name, email: user.email, householdId: hid, cloud: false, localUserId: user.id)
            sessions.set(s)
            return s
        }
        return try households.createFor(userKey: key, name: user.name, email: user.email, cloud: false, localUserId: user.id)
    }

    private func cloudSession(uid: String, name: String, email: String) async throws -> Session {
        let session: Session
        if let local = try households.householdFor(uid) {
            session = Session(userKey: uid, name: name, email: email, householdId: local, cloud: true)
            sessions.set(session)
        } else if let finder = findCloudHousehold, let remote = try? await finder(uid) {
            try households.upsertHousehold(remote.0, member: remote.1)
            session = Session(userKey: uid, name: name, email: email, householdId: remote.0.id, cloud: true)
            sessions.set(session)
        } else {
            session = try households.createFor(userKey: uid, name: name, email: email, cloud: true, localUserId: nil)
            if let publish = publishHousehold, let h = try households.household() {
                try await publish(h, Member(householdId: session.householdId, userKey: uid, displayName: name, role: "OWNER"), email)
            }
        }
        if let after = afterCloudSession { try? await after(session) }
        return session
    }
}
