import Foundation
import Combine

/// User-visible alerts (budget, daily checks). The app implements it with UNUserNotificationCenter.
/// `target` is the screen to open: "finance", "inventory", "reports", …
public protocol Notifier: AnyObject {
    func alert(title: String, body: String, target: String?)
}

/// UI language (per device) and the language each household's default records were last named in.
public final class LanguagePrefs {
    public static let defaultPrefix = "homeos_language"
    private let defaults: UserDefaults
    private let prefix: String

    public init(defaults: UserDefaults = .standard, prefix: String = LanguagePrefs.defaultPrefix) { self.defaults = defaults; self.prefix = prefix }

    public var lang: Lang {
        get { Lang.of(defaults.string(forKey: "\(prefix).lang")) }
        set { defaults.set(newValue.code, forKey: "\(prefix).lang") }
    }
    /// Households not recorded yet are assumed to be named in Spanish (as on Android, where pre-2.2 data was Spanish).
    /// Relocalizing is idempotent, so for new households this only costs one no-op pass.
    public func dataLangFor(_ householdId: String) -> Lang { Lang.of(defaults.string(forKey: "\(prefix).data_\(householdId)") ?? "es") }
    public func setDataLang(_ householdId: String, _ lang: Lang) { defaults.set(lang.code, forKey: "\(prefix).data_\(householdId)") }
}

/// Dashboard customization (hidden cards), stored per device.
public final class DashboardPrefs: ObservableObject {
    private let defaults: UserDefaults
    private let key: String
    private let subject: CurrentValueSubject<Set<String>, Never>
    @Published public private(set) var hidden: Set<String>

    public init(defaults: UserDefaults = .standard, key: String = "homeos_dashboard.hidden") {
        self.defaults = defaults; self.key = key
        let saved = Set(defaults.stringArray(forKey: key) ?? [])
        hidden = saved
        subject = CurrentValueSubject(saved)
    }

    public var publisher: AnyPublisher<Set<String>, Never> { subject.eraseToAnyPublisher() }

    public func toggle(_ card: String) {
        var next = hidden
        if next.contains(card) { next.remove(card) } else { next.insert(card) }
        defaults.set(Array(next).sorted(), forKey: key)
        hidden = next
        subject.send(next)
    }
}

/// Manual dependency container (Android `AppContainer`). The app keeps one for its lifetime.
///
/// At launch the app should call `I18n.shared.set(container.language.lang)` before showing text, then
/// `onSessionStarted()` when a session is restored or created.
public final class HomeContainer {
    public let db: SQLiteDatabase
    public let store: Store
    public let sessions: SessionManager
    public let auth: AuthService
    public let households: HouseholdService
    public let finance: FinanceService
    public let reminders: ReminderService
    public let tasks: TaskService
    public let inventory: InventoryService
    public let shopping: ShoppingService
    public let meals: MealService
    public let home: HomeService
    public let maintenance: MaintenanceService
    public let documents: DocumentService
    public let calendar: CalendarService
    public let dashboard: DashboardService
    public let reports: ReportService
    public let records: RecordsService
    public let language: LanguagePrefs
    public let dashboardPrefs: DashboardPrefs
    public weak var notifier: Notifier?
    /// Firestore sync, when the app provides a remote (Firebase configured). Nil in local mode.
    public let sync: SyncEngine?

    public init(databasePath: String, defaults: UserDefaults = .standard, filesDirectory: URL, cloud: CloudAuth? = nil, notifier: Notifier? = nil,
                remote: SyncRemote? = nil) throws {
        let db = try SQLiteDatabase(path: databasePath)
        try Schema.migrate(db)
        let sessions = SessionManager(defaults: defaults, key: "homeos_session_v2")
        let store = Store(db: db) { sessions.scope() }
        self.db = db
        self.store = store
        self.sessions = sessions
        self.notifier = notifier
        language = LanguagePrefs(defaults: defaults)
        dashboardPrefs = DashboardPrefs(defaults: defaults)

        let reminders = ReminderService(store: store)
        let finance = FinanceService(store: store, reminders: reminders)
        let inventory = InventoryService(store: store)
        let shopping = ShoppingService(store: store, inventory: inventory, finance: finance)
        let tasks = TaskService(store: store, reminders: reminders)
        let home = HomeService(store: store, reminders: reminders, finance: finance)
        let maintenance = MaintenanceService(store: store, reminders: reminders, finance: finance)
        let documents = DocumentService(store: store, filesDirectory: filesDirectory)
        let calendar = CalendarService(store: store, home: home)
        let households = HouseholdService(store: store, sessions: sessions)
        self.reminders = reminders
        self.finance = finance
        self.inventory = inventory
        self.shopping = shopping
        self.tasks = tasks
        self.meals = MealService(store: store, inventory: inventory, shopping: shopping)
        self.home = home
        self.maintenance = maintenance
        self.documents = documents
        self.calendar = calendar
        self.dashboard = DashboardService(store: store, finance: finance, inventory: inventory, tasks: tasks, calendar: calendar,
                                          maintenance: maintenance, documents: documents)
        self.reports = ReportService(store: store, finance: finance, tasks: tasks)
        self.households = households
        self.records = RecordsService(store: store)
        self.auth = AuthService(db: db, cloud: cloud, sessions: sessions, households: households)
        self.sync = (remote != nil && cloud?.isConfigured == true) ? SyncEngine(store: store, households: households, remote: remote!) : nil
        sync?.attach(to: auth)

        finance.alerts = { [weak self] title, body in self?.notifier?.alert(title: title, body: body, target: "finance") }
        auth.validate()
    }

    /// Called after sign-in and at app start with a restored session.
    public func onSessionStarted() {
        guard let s = sessions.current else { return }
        households.applyCurrency()
        // Households created in the other language: rename the seed records once.
        if language.dataLangFor(s.householdId) != language.lang { try? relocalizeData() }
    }

    /// Switches the UI language and renames the household's default records (Groceries ⇄ Mercado…).
    public func setLanguage(_ lang: Lang) throws {
        language.lang = lang
        I18n.shared.set(lang)
        if sessions.current != nil { try relocalizeData() }
    }

    private func relocalizeData() throws {
        guard let s = sessions.current else { return }
        try Defaults.relocalize(store, households, language.lang)
        language.setDataLang(s.householdId, language.lang)
    }

    public func signOut() {
        auth.signOut()
        Money.setCurrency(nil)
    }

    /// Daily housekeeping (Android DailyWorker): stock alerts and the monthly report notice on the 1st.
    /// The app also reschedules notifications from `reminders.scheduled(from:limit:)`.
    public func runDailyChecks() throws {
        guard sessions.current != nil else { return }
        let low = try inventory.lowStock(), expiring = try inventory.expiring()
        if !low.isEmpty || !expiring.isEmpty {
            var parts: [String] = []
            if !low.isEmpty { parts.append(tr("\(low.count) con bajo inventario", "\(low.count) low on stock")) }
            if !expiring.isEmpty { parts.append(tr("\(expiring.count) por vencer", "\(expiring.count) expiring soon")) }
            notifier?.alert(title: tr("Revisa tu inventario", "Check your inventory"), body: parts.joined(separator: " · "), target: "inventory")
        }
        let today = Dates.today()
        if today.day == 1 {
            let prev = Dates.showMonth(today.yearMonth.plus(-1))
            notifier?.alert(title: tr("Reporte de \(prev)", "\(prev) report"),
                            body: tr("Tu reporte mensual está listo. Ábrelo para verlo o enviarlo por correo.", "Your monthly report is ready. Open it to view or email it."),
                            target: "reports")
        }
    }
}
