import SwiftUI
import Combine
import HomeOSKit

/// App-wide state shared by every screen (Android's HomeViewModel): container, session, navigation,
/// toasts and the `run` helper that turns errors into messages.
///
/// Screens read it with `@EnvironmentObject var app: AppModel`.
@MainActor
final class AppModel: ObservableObject {
    let container: HomeContainer
    let toasts = ToastCenter()
    let appearance: AppearanceStore

    @Published private(set) var session: Session?
    /// True while a `run`/auth operation is in flight (buttons show a spinner).
    @Published private(set) var working = false
    /// Last sign-in/registration error, shown on the auth screen.
    @Published var authError: String?

    // MARK: Navigation (one stack per tab)
    @Published var tab: HomeTab = .dashboard
    @Published var paths: [HomeTab: [Route]] = [:]

    private var bag = Set<AnyCancellable>()

    init(container: HomeContainer, appearance: AppearanceStore) {
        self.container = container
        self.appearance = appearance
        session = container.sessions.current
        container.sessions.publisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] s in
                guard let self, self.session != s else { return }
                Motion.animate { self.session = s }
            }
            .store(in: &bag)
    }

    // MARK: - Navigation

    /// Stack of the current tab.
    var path: [Route] { paths[tab] ?? [] }
    var canGoBack: Bool { !path.isEmpty }
    /// Back action for the current tab, nil at its root.
    var backAction: (() -> Void)? {
        guard canGoBack else { return nil }
        return { [weak self] in self?.back() }
    }

    /// Binding for a tab's `NavigationStack(path:)`.
    func pathBinding(_ tab: HomeTab) -> Binding<[Route]> {
        Binding(get: { [weak self] in self?.paths[tab] ?? [] }, set: { [weak self] in self?.paths[tab] = $0 })
    }

    /// Opens a route: bottom-bar modules switch tab (back to its root); everything else is pushed on the current tab.
    func go(_ route: Route) {
        if case .top(let top) = route, let tab = top.tab {
            select(tab, popToRoot: true)
            return
        }
        guard path.last != route else { return }
        paths[tab, default: []].append(route)
    }

    func go(_ top: TopRoute) { go(.top(top)) }

    /// Selects a tab. Tapping the current tab again pops it to its root (iOS convention).
    func select(_ newTab: HomeTab, popToRoot: Bool = false) {
        if newTab == tab || popToRoot {
            if !(paths[newTab] ?? []).isEmpty { paths[newTab] = [] }
        }
        if newTab != tab { tab = newTab }
    }

    func back() {
        guard var p = paths[tab], !p.isEmpty else { return }
        p.removeLast()
        paths[tab] = p
    }

    func resetNavigation() {
        paths = [:]
        tab = .dashboard
    }

    /// Opens a notification target ("finance", "tasks"…).
    func open(target: String?) {
        guard let route = TopRoute.fromTarget(target) else { return }
        go(.top(route))
    }

    // MARK: - Messages

    /// Shows a toast (Android's `vm.say`).
    func say(_ text: String, kind: Toast.Kind = .info) { toasts.show(text, kind: kind) }

    // MARK: - Running work

    /// Runs a write and reports the outcome (Android's `vm.run`): `success` is shown as a toast, errors become
    /// friendly messages instead of crashes, and `done` runs only after success.
    ///
    ///     app.run(tr("Gasto guardado.", "Expense saved.")) { try app.container.finance.save(txn) }
    func run(_ success: String? = nil, done: (() -> Void)? = nil, _ block: @escaping () async throws -> Void) {
        Task {
            working = true
            defer { working = false }
            do {
                try await block()
                if let success { say(success, kind: .success) }
                done?()
            } catch {
                say(friendly(error), kind: .error)
            }
        }
    }

    /// Loads a value and hands it to `onResult`; errors become messages (Android's `vm.load`).
    func load<R>(_ block: @escaping () async throws -> R, _ onResult: @escaping (R) -> Void) {
        Task {
            do { onResult(try await block()) } catch { say(friendly(error), kind: .error) }
        }
    }

    /// Like `run` but returns the error message instead of showing it (for forms: `FormSheet.onSave`).
    func attempt(_ block: () throws -> Void) -> String? {
        do { try block(); return nil } catch { return friendly(error) }
    }

    /// User-facing text for any error (same mapping as Android's `friendly`).
    func friendly(_ error: Error) -> String {
        if let home = error as? HomeError, let text = home.errorDescription { return text }
        let msg = (error as NSError).localizedDescription
        if msg.contains("PERMISSION_DENIED") || msg.localizedCaseInsensitiveContains("permission denied") {
            return tr("Firebase rechazó la operación. Revisa que las reglas de firestore.rules estén publicadas.",
                      "Firebase rejected the operation. Make sure the firestore.rules rules are deployed.")
        }
        if msg.contains("UNAVAILABLE") || msg.localizedCaseInsensitiveContains("network") || (error as NSError).domain == NSURLErrorDomain {
            return tr("No hay conexión. Los cambios se sincronizarán después.", "You're offline. Changes will sync later.")
        }
        if msg.contains("CHECK constraint") { return tr("Algún valor no es válido.", "Some value isn't valid.") }
        return msg.isEmpty ? tr("No se pudo completar la operación.", "Couldn't complete the operation.") : msg
    }

    // MARK: - Auth

    func signIn(email: String, password: String) {
        auth { try await self.container.auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password) }
    }

    func register(name: String, email: String, password: String) {
        auth {
            try await self.container.auth.register(name: name.trimmingCharacters(in: .whitespaces),
                                                   email: email.trimmingCharacters(in: .whitespaces), password: password)
        }
    }

    func resetPassword(email: String) {
        run(tr("Si la dirección está registrada, recibirás instrucciones para restablecer la contraseña.",
               "If that address is registered, you'll receive instructions to reset your password.")) {
            try await self.container.auth.sendPasswordReset(email: email.trimmingCharacters(in: .whitespaces))
        }
    }

    private func auth(_ block: @escaping () async throws -> Session) {
        authError = nil
        Task {
            working = true
            defer { working = false }
            do {
                let s = try await block()
                resetNavigation()
                container.onSessionStarted()
                if session != s { Motion.animate { session = s } }
            } catch {
                Motion.animate { authError = friendly(error) }
            }
        }
    }

    func signOut() {
        container.signOut()
        resetNavigation()
        Motion.animate { session = nil }
    }

    /// Changes the UI language (persisted by the container). Every text re-renders.
    func setLanguage(_ lang: Lang) {
        guard I18n.lang != lang else { return }
        run(lang == .es ? "Idioma: Español." : "Language: English.") { try self.container.setLanguage(lang) }
    }
}
