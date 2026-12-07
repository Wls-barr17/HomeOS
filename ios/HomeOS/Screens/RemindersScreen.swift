import SwiftUI
import UserNotifications
import HomeOSKit

/// Reminders (Android's RemindersScreen): standalone and derived reminders, active first, with snooze and delete.
struct RemindersScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var all = TasksLiveQuery<[Reminder]>([])
    @State private var editor: ReminderEditorTarget?
    @State private var notificationsOff = false
    @State private var snoozeTick = 0

    var body: some View {
        ScreenScaffold(tr("Recordatorios", "Reminders"), fab: Fab(tr("Recordatorio", "Reminder")) { editor = .new }) {
            HomeList {
                if notificationsOff {
                    HomeCard(onTap: openSettings) {
                        Label(tr("Las notificaciones están desactivadas para la app. Actívalas en Ajustes de iOS para recibir recordatorios.",
                                 "Notifications are off for this app. Turn them on in iOS Settings to get reminders."),
                              systemImage: "bell.slash.fill")
                            .font(.subheadline)
                            .foregroundStyle(StatusColors.warning)
                    }
                    .transition(.rise)
                    .homeRow(top: 8)
                }
                if all.loaded && all.value.isEmpty {
                    EmptyState("bell.badge.fill", title: tr("Sin recordatorios", "No reminders"),
                               message: tr("Crea avisos sueltos o rutinas. Las facturas, tareas, residuos y mantenimientos crean los suyos automáticamente.",
                                           "Create one-off or recurring reminders. Bills, tasks, waste pickup and maintenance create their own automatically."))
                        .homeRow(top: 8)
                }
                let active = all.value.filter(\.active)
                let inactive = all.value.filter { !$0.active }
                if !active.isEmpty {
                    SectionTitle(tr("Activos", "Active")).homeRow(top: 0, bottom: 0)
                    ForEach(active) { r in row(r) }
                }
                if !inactive.isEmpty {
                    SectionTitle(tr("Pasados o pausados", "Past or paused")).homeRow(top: 0, bottom: 0)
                    ForEach(inactive) { r in row(r) }
                }
                Color.clear.frame(height: 80).homeRow()
            }
            .refreshable {
                if let sync = app.container.sync { _ = try? await sync.sync() }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: snoozeTick)
        .sheet(item: $editor) { target in ReminderFormSheet(existing: target.reminder) }
        .onAppear {
            let store = app.container.store, reminders = app.container.reminders
            all.bind { store.observe(reminders.tables) { try reminders.all() } }
        }
        .task(id: scenePhase) { await checkPermission() }
    }

    private func row(_ r: Reminder) -> some View {
        var parts = [Dates.showDateTime(r.remindAt)]
        if let rule = r.recurrenceRule { parts.append(Recurrence.describe(rule)) }
        if let s = r.sourceType { parts.append(reminderSourceLabel(s)) }
        if let body = r.body { parts.append(body) }
        return ListRow(r.title, subtitle: parts.joined(separator: " · "),
                       dot: r.active ? StatusColors.of(r.sourceType == nil ? "pink" : "blue") : StatusColors.muted,
                       muted: !r.active, onTap: { editor = .edit(r) })
            .transition(.listItem)
            .homeRow()
            .rowSwipeActions(edit: { editor = .edit(r) }, delete: { delete(r) })
            .rowLeadingAction(tr("Posponer 1 h", "Snooze 1 h"), systemImage: "zzz", tint: StatusColors.warning) { snooze(r, minutes: 60) }
            .contextMenu {
                Button { editor = .edit(r) } label: { Label(tr("Editar", "Edit"), systemImage: "pencil") }
                Menu {
                    Button(tr("10 minutos", "10 minutes")) { snooze(r, minutes: 10) }
                    Button(tr("1 hora", "1 hour")) { snooze(r, minutes: 60) }
                    Button(tr("3 horas", "3 hours")) { snooze(r, minutes: 180) }
                    Button(tr("Mañana", "Tomorrow")) { snooze(r, minutes: 1440) }
                } label: {
                    Label(tr("Posponer", "Snooze"), systemImage: "zzz")
                }
                Button(role: .destructive) { delete(r) } label: { Label(tr("Eliminar", "Delete"), systemImage: "trash") }
            }
    }

    private func snooze(_ r: Reminder, minutes: Int) {
        snoozeTick += 1
        app.run(tr("Recordatorio pospuesto.", "Reminder snoozed.")) { try app.container.reminders.snooze(r.id, minutes: minutes) }
    }

    private func delete(_ r: Reminder) {
        app.run(tr("Recordatorio eliminado.", "Reminder deleted.")) { try app.container.reminders.delete(r.id) }
    }

    private func checkPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let off = settings.authorizationStatus == .denied
        if off != notificationsOff { Motion.animate { notificationsOff = off } }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// Short name of the module a derived reminder comes from (Android's `sourceLabel`).
func reminderSourceLabel(_ s: SourceType) -> String {
    switch s {
    case .BILL: tr("Factura", "Bill")
    case .TASK: tr("Tarea", "Task")
    case .INVENTORY: tr("Inventario", "Inventory")
    case .WASTE: tr("Residuos", "Waste")
    case .MAINTENANCE: tr("Mantenimiento", "Maintenance")
    case .LAUNDRY: tr("Lavandería", "Laundry")
    case .EVENT: tr("Evento", "Event")
    case .REPAIR: tr("Reparación", "Repair")
    case .MEAL: tr("Comida", "Meal")
    }
}

private enum ReminderEditorTarget: Identifiable {
    case new
    case edit(Reminder)
    var id: String {
        switch self { case .new: "new"; case .edit(let r): r.id }
    }
    var reminder: Reminder? { if case .edit(let r) = self { return r }; return nil }
}

/// Android's ReminderDialog.
private struct ReminderFormSheet: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    let existing: Reminder?

    @State private var title: String
    @State private var bodyText: String
    @State private var date: LocalDate?
    @State private var time: LocalTime?
    @State private var rule: String?
    @State private var active: Bool

    init(existing: Reminder?) {
        self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _bodyText = State(initialValue: existing?.body ?? "")
        _date = State(initialValue: existing.map { Dates.dateOf($0.remindAt) } ?? Dates.today())
        _time = State(initialValue: existing.map { Dates.timeOf($0.remindAt) } ?? LocalTime(9, 0))
        _rule = State(initialValue: existing?.recurrenceRule)
        _active = State(initialValue: existing?.active ?? true)
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nuevo recordatorio", "New reminder") : tr("Recordatorio", "Reminder"),
                  onSave: save, onDelete: existing.map { e in { delete(e) } }) {
            if let source = existing?.sourceType {
                Text(tr("Creado automáticamente desde \(reminderSourceLabel(source).lowercased()). Si cambias la fuente, este aviso se actualizará.",
                        "Created automatically from a \(reminderSourceLabel(source).lowercased()). If you change the source, this reminder updates too."))
                    .font(.footnote)
                    .foregroundStyle(palette.textMuted)
            }
            TextInput(tr("Título", "Title"), text: $title)
            TextInput(tr("Detalle (opcional)", "Details (optional)"), text: $bodyText)
            DateField(tr("Fecha", "Date"), date: $date, clearable: false)
            TimeField(tr("Hora (HH:MM)", "Time (HH:MM)"), time: $time)
            RecurrencePicker(rule: $rule, anchor: date)
            SwitchRow(tr("Activo", "Active"), isOn: $active)
        }
    }

    private func save() -> String? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty { return tr("Escribe el título.", "Enter a title.") }
        guard let time else { return tr("La hora debe tener el formato HH:MM.", "Time must be in HH:MM format.") }
        let day = date ?? Dates.today()
        let detail = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let error = app.attempt {
            var r: Reminder
            if let existing { r = existing } else { r = Reminder(householdId: try app.container.store.hid, title: cleanTitle, remindAt: 0) }
            r.title = cleanTitle
            r.body = detail.isEmpty ? nil : detail
            r.remindAt = Dates.toMs(day, time)
            r.recurrenceRule = RecurrencePicker.pin(rule, day)
            r.active = active
            try app.container.reminders.save(r)
        }
        if error == nil { app.say(tr("Recordatorio guardado.", "Reminder saved."), kind: .success) }
        return error
    }

    private func delete(_ r: Reminder) {
        app.run(tr("Recordatorio eliminado.", "Reminder deleted.")) { try app.container.reminders.delete(r.id) }
    }
}
