import SwiftUI
import Combine
import UserNotifications
import HomeOSKit

/// Account, household (name, currency, members), sync, language, appearance, dashboard cards and notifications.
struct SettingsScreen: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var appearance: AppearanceStore
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var data = SettingsData()
    @State private var renaming = false
    @State private var confirmSignOut = false
    @State private var notificationsOn: Bool?
    @State private var syncTick = 0

    var body: some View {
        ScreenScaffold(tr("Ajustes", "Settings")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let s = app.session {
                        profileCard(s).staggeredAppear(0)
                        householdSection(s)
                        if s.cloud, app.container.sync != nil { syncSection.staggeredAppear(2) }
                    }
                    SectionTitle(tr("Idioma", "Language"))
                    LanguagePicker()
                    currencySection
                    SectionTitle(tr("Tema", "Theme"))
                    FilterChips(options: ThemeMode.allCases.map { ($0, $0.title) }, selection: $appearance.mode)
                        .padding(.horizontal, -16)
                    accentPicker
                    SectionTitle(tr("Tarjetas del inicio", "Home cards"))
                    SettingsDashboardCards(prefs: app.container.dashboardPrefs)
                    notificationsSection
                    signOutButton
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .padding(.bottom, 24)
            }
        }
        .task { data.bind(app.container) }
        .task(id: scenePhase) { await refreshNotificationStatus() }
        .sheet(isPresented: $renaming) {
            SettingsRenameForm(initial: data.household?.name ?? "", cloud: app.session?.cloud == true)
        }
        .confirmDialog(isPresented: $confirmSignOut, title: tr("Cerrar sesión", "Sign out"), message: signOutMessage,
                       confirm: tr("Cerrar sesión", "Sign out")) {
            app.signOut()
        }
    }

    // MARK: Profile

    private func profileCard(_ s: Session) -> some View {
        HomeCard {
            HStack(spacing: 14) {
                Text(String(s.name.prefix(1)).uppercased())
                    .font(.title2.weight(.bold))
                    .foregroundStyle(palette.onAccent)
                    .frame(width: 52, height: 52)
                    .background(palette.accent, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name).font(.title3.weight(.bold)).lineLimit(1)
                    Text(s.email).foregroundStyle(palette.textMuted).lineLimit(1)
                    Text(s.cloud ? tr("Cuenta en la nube (Firebase)", "Cloud account (Firebase)")
                                 : tr("Cuenta local en este dispositivo", "Local account on this device"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accent)
                }
            }
        }
    }

    // MARK: Household

    @ViewBuilder
    private func householdSection(_ s: Session) -> some View {
        SectionTitle(tr("Hogar", "Household"))
        ListRow(data.household?.name ?? tr("Mi hogar", "My home"),
                subtitle: "\(data.household?.currency ?? "COP") · \(data.household?.timezone ?? "America/Bogota")",
                onTap: { renaming = true }) {
            Image(systemName: "house.fill").foregroundStyle(palette.accent)
        } accessory: {
            Image(systemName: "pencil")
                .foregroundStyle(palette.textMuted)
                .padding(.trailing, 8)
                .accessibilityLabel(tr("Editar nombre del hogar", "Edit household name"))
        }
        .staggeredAppear(1)
        if !data.members.isEmpty {
            SectionTitle(tr("Miembros", "Members"))
            ForEach(Array(data.members.enumerated()), id: \.element.userKey) { index, m in
                ListRow(m.displayName,
                        subtitle: m.userKey == s.userKey ? tr("Tú", "You") : nil,
                        trailing: m.role == "OWNER" ? tr("Propietario", "Owner") : tr("Miembro", "Member"),
                        trailingColor: m.role == "OWNER" ? palette.accent : palette.textMuted) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.title3)
                        .foregroundStyle(palette.textMuted)
                }
                .staggeredAppear(index + 2)
            }
        }
    }

    // MARK: Sync

    private var syncSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(tr("Sincronización", "Sync"))
            HomeCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: data.pending == 0 ? "checkmark.icloud.fill" : "icloud.and.arrow.up.fill")
                            .foregroundStyle(data.pending == 0 ? StatusColors.success : StatusColors.warning)
                            .contentTransition(.symbolEffect(.replace))
                        Text(data.pending == 0
                             ? tr("Todo sincronizado", "All synced")
                             : plural(Int(data.pending), tr("cambio pendiente", "change"), tr("cambios pendientes", "changes")) + tr(" de subir", " waiting to upload"))
                            .fontWeight(.semibold)
                            .contentTransition(.numericText())
                    }
                    if let error = data.lastError {
                        Text(tr("Último error: \(error)", "Last error: \(error)"))
                            .font(.footnote)
                            .foregroundStyle(StatusColors.danger)
                            .transition(.rise)
                    }
                    Text(tr("Los cambios se guardan primero en el teléfono y se suben solos cuando hay conexión.",
                            "Changes are saved on your phone first and upload automatically when you're online."))
                        .font(.footnote)
                        .foregroundStyle(palette.textMuted)
                    Button {
                        syncNow()
                    } label: {
                        HStack(spacing: 6) {
                            if app.working {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .symbolEffect(.bounce, value: syncTick)
                            }
                            Text(tr("Sincronizar ahora", "Sync now"))
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(palette.accent)
                    .disabled(app.working)
                    .padding(.top, 4)
                    .accessibilityIdentifier("settings.syncNow")
                }
                .motion(value: data.pending)
                .motion(value: data.lastError)
            }
        }
        .sensoryFeedback(.success, trigger: syncTick)
    }

    private func syncNow() {
        guard let sync = app.container.sync else { return }
        let notifier = app.container.notifier as? LocalNotifier
        let data = data
        let container = app.container
        app.run(tr("Sincronización completada.", "Sync complete."), done: {
            syncTick += 1
            notifier?.rescheduleAll()
            data.refresh(container)
        }) {
            _ = try await sync.sync()
        }
    }

    // MARK: Currency

    private var currencySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(tr("Moneda", "Currency"))
            let current = data.household?.currency ?? "COP"
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Money.supported, id: \.self) { code in
                        Chip("\(code) · \(Money.example(code))", selected: current == code) { setCurrency(code, current: current) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
            }
            .padding(.horizontal, -16)
            Text(tr("Cambia cómo se muestran los valores; no convierte los montos ya registrados.",
                    "Changes how amounts are displayed; existing amounts are not converted."))
                .font(.footnote)
                .foregroundStyle(palette.textMuted)
                .padding(.top, 4)
        }
    }

    private func setCurrency(_ code: String, current: String) {
        guard current != code else { return }
        let container = app.container
        let cloud = app.session?.cloud == true
        app.run(tr("Moneda cambiada a \(code).", "Currency changed to \(code).")) {
            try container.households.setCurrency(code)
            if cloud, let sync = container.sync { try? await sync.pushCurrency(code) }
        }
    }

    // MARK: Appearance

    private var accentPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AccentTheme.allCases) { accent in
                    let selected = appearance.accent == accent
                    Button {
                        Motion.animate { appearance.accent = accent }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(palette.dark ? accent.primary : accent.secondary)
                                .frame(width: 12, height: 12)
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark").font(.system(size: 7, weight: .black)).foregroundStyle(.white)
                                    }
                                }
                            Text(accent.title).font(.subheadline.weight(.medium)).lineLimit(1).fixedSize()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .foregroundStyle(selected ? palette.text : palette.textMuted)
                        .background(selected ? palette.accentContainer : Color.clear, in: Capsule())
                        .overlay(Capsule().strokeBorder(selected ? palette.accent.opacity(0.6) : palette.outline, lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(PressableStyle(scale: 0.94))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
        .padding(.horizontal, -16)
        .sensoryFeedback(.selection, trigger: appearance.accent)
    }

    // MARK: Notifications

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(tr("Notificaciones", "Notifications"))
            if let on = notificationsOn {
                Text(on ? tr("Activadas. Recibirás recordatorios y alertas.", "On. You'll get reminders and alerts.")
                        : tr("Desactivadas. Actívalas en los ajustes de iOS para recibir recordatorios.", "Off. Turn them on in iOS Settings to get reminders."))
                    .font(.subheadline)
                    .foregroundStyle(on ? palette.textMuted : StatusColors.warning)
                if !on, let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(tr("Abrir Ajustes", "Open Settings"), destination: url)
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
        .motion(value: notificationsOn)
    }

    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let on: Bool
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: on = true
        default: on = false
        }
        notificationsOn = on
    }

    // MARK: Sign out

    private var signOutButton: some View {
        Button(role: .destructive) { confirmSignOut = true } label: {
            Label(tr("Cerrar sesión", "Sign out"), systemImage: "rectangle.portrait.and.arrow.right")
                .frame(maxWidth: .infinity)
                .frame(height: 44)
        }
        .buttonStyle(.bordered)
        .tint(StatusColors.danger)
        .padding(.top, 16)
        .accessibilityIdentifier("settings.signOut")
    }

    private var signOutMessage: String {
        let pending = data.pending
        if app.session?.cloud == true && pending > 0 {
            return tr("Hay \(pending) cambios sin subir. Se subirán la próxima vez que inicies sesión en este teléfono.",
                      "\(pending) changes haven't been uploaded yet. They'll upload the next time you sign in on this phone.")
        }
        return tr("Tus datos quedan guardados.", "Your data stays saved.")
    }
}

// MARK: - Dashboard cards

/// Same card keys as Android's `DashCard` (stored in `DashboardPrefs.hidden`).
private struct SettingsDashboardCards: View {
    @ObservedObject var prefs: DashboardPrefs

    private static var cards: [(String, String)] {
        [
            ("FINANCE", tr("Resumen del mes", "Monthly summary")),
            ("ALERTS", tr("Alertas", "Alerts")),
            ("ACTIONS", tr("Acciones rápidas", "Quick actions")),
            ("UPCOMING", tr("Próximos 7 días", "Next 7 days")),
            ("BUDGETS", tr("Presupuestos", "Budgets")),
            ("ACCOUNTS", tr("Cuentas", "Accounts")),
        ]
    }

    var body: some View {
        HomeCard(padding: 12) {
            VStack(spacing: 0) {
                ForEach(Self.cards, id: \.0) { key, title in
                    SwitchRow(title, isOn: Binding(get: { !prefs.hidden.contains(key) }, set: { _ in prefs.toggle(key) }))
                }
            }
        }
    }
}

// MARK: - Rename

private struct SettingsRenameForm: View {
    @EnvironmentObject var app: AppModel
    let cloud: Bool
    @State private var name: String

    init(initial: String, cloud: Bool) {
        self.cloud = cloud
        _name = State(initialValue: initial)
    }

    var body: some View {
        FormSheet(tr("Nombre del hogar", "Household name"), onSave: save) {
            TextInput(tr("Nombre", "Name"), text: $name)
        }
    }

    private func save() -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return tr("Escribe un nombre.", "Enter a name.") }
        let container = app.container
        if let error = app.attempt({ try container.households.rename(clean) }) { return error }
        app.say(tr("Hogar actualizado.", "Household updated."), kind: .success)
        if cloud, let sync = container.sync {
            Task { try? await sync.pushHouseholdName(clean) }
        }
        return nil
    }
}

// MARK: - Data

@MainActor
private final class SettingsData: ObservableObject {
    struct Snapshot: Equatable {
        var household: Household?
        var members: [Member] = []
        var pending: Int64 = 0
        var lastError: String?
    }
    @Published private(set) var snapshot = Snapshot()
    private var bag: AnyCancellable?

    var household: Household? { snapshot.household }
    var members: [Member] { snapshot.members }
    var pending: Int64 { snapshot.pending }
    var lastError: String? { snapshot.lastError }

    func bind(_ c: HomeContainer) {
        guard bag == nil else { return }
        let tables = Set(["household", "household_member", "sync_outbox"] + Schema.synced.map(\.table))
        bag = c.store.observe(tables) { SettingsData.load(c) }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] s in
                guard let self, s != self.snapshot else { return }
                Motion.animate { self.snapshot = s }
            }
    }

    /// Re-reads now (sync errors are written to the outbox without a change notification).
    func refresh(_ c: HomeContainer) {
        let s = SettingsData.load(c)
        if s != snapshot { Motion.animate { snapshot = s } }
    }

    nonisolated static func load(_ c: HomeContainer) -> Snapshot {
        let cloud = c.sessions.current?.cloud == true
        return Snapshot(household: (try? c.households.household()) ?? nil,
                        members: (try? c.households.members()) ?? [],
                        pending: cloud ? (c.sync?.pendingCount() ?? 0) : 0,
                        lastError: cloud ? c.sync?.lastError() : nil)
    }
}
