// TEMP: replaced by HomeOSKit.HomeContainer at integration.
// Delete this whole file once HomeOSKit ships `HomeContainer`, `Session` and its services.
// It only provides what the app shell uses today, with the same names and signatures as the real contract.
import Foundation
import Combine
import HomeOSKit

// TEMP: replaced by HomeOSKit.HomeContainer at integration
public struct Session: Codable, Equatable {
    public var userKey: String, name: String, email: String, householdId: String
    public var cloud: Bool
    public var localUserId: Int64?
}

// TEMP: replaced by HomeOSKit.HomeContainer at integration
public final class SessionManager {
    private let subject = CurrentValueSubject<Session?, Never>(nil)
    public var current: Session? { subject.value }
    public var publisher: AnyPublisher<Session?, Never> { subject.eraseToAnyPublisher() }
    func set(_ s: Session?) { subject.send(s) }
}

// TEMP: replaced by HomeOSKit.HomeContainer at integration
public final class AuthService {
    private let sessions: SessionManager
    public var usesCloud: Bool { false }
    init(sessions: SessionManager) { self.sessions = sessions }

    public func register(name: String, email: String, password: String) async throws -> Session {
        try require(!name.trimmingCharacters(in: .whitespaces).isEmpty, tr("Escribe tu nombre.", "Enter your name."))
        try require(email.contains("@"), tr("Escribe un correo válido.", "Enter a valid email."))
        try require(password.count >= 6, tr("La contraseña debe tener al menos 6 caracteres.", "Password must be at least 6 characters."))
        let s = Session(userKey: newId(), name: name, email: email, householdId: newId(), cloud: false, localUserId: 1)
        sessions.set(s)
        return s
    }

    public func signIn(email: String, password: String) async throws -> Session {
        try require(email.contains("@") && !password.isEmpty, tr("Correo o contraseña incorrectos.", "Wrong email or password."))
        let s = Session(userKey: newId(), name: String(email.split(separator: "@").first ?? ""), email: email,
                        householdId: newId(), cloud: false, localUserId: 1)
        sessions.set(s)
        return s
    }

    public func sendPasswordReset(email: String) async throws {}
}

// TEMP: replaced by HomeOSKit.HomeContainer at integration
public final class HouseholdService {
    private let sessions: SessionManager
    init(sessions: SessionManager) { self.sessions = sessions }
    public func household() throws -> Household? {
        guard let s = sessions.current else { return nil }
        return Household(id: s.householdId, name: tr("Mi hogar", "My home"))
    }
}

// TEMP: replaced by HomeOSKit.HomeContainer at integration
public final class LanguagePrefs {
    private let defaults: UserDefaults
    init(defaults: UserDefaults) { self.defaults = defaults }
    public var lang: Lang {
        get { Lang.of(defaults.string(forKey: "language")) }
        set { defaults.set(newValue.code, forKey: "language") }
    }
}

// TEMP: replaced by HomeOSKit.HomeContainer at integration
public final class HomeContainer {
    public let sessions = SessionManager()
    public let auth: AuthService
    public let households: HouseholdService
    public let language: LanguagePrefs

    public init(databasePath: String, defaults: UserDefaults = .standard, filesDirectory: URL) throws {
        auth = AuthService(sessions: sessions)
        households = HouseholdService(sessions: sessions)
        language = LanguagePrefs(defaults: defaults)
        I18n.shared.set(language.lang)
    }

    public func onSessionStarted() {}

    public func setLanguage(_ lang: Lang) throws {
        language.lang = lang
        I18n.shared.set(lang)
    }

    public func signOut() { sessions.set(nil) }
}
