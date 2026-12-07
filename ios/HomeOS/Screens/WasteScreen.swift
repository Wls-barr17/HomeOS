import SwiftUI
import HomeOSKit

/// Waste pickup schedules (Android's WasteScreen): each schedule with its repetition, time and next collection,
/// plus a reminder before the truck comes.
struct WasteScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @StateObject private var schedules = TasksLiveQuery<[WasteSchedule]>([])
    @State private var editor: WasteEditorTarget?
    @State private var toggleTick = 0

    var body: some View {
        ScreenScaffold(tr("Gestión de residuos", "Waste management"), fab: Fab(tr("Horario", "Schedule")) { editor = .new }) {
            HomeList {
                if let upcoming = nextPickup {
                    nextCard(upcoming.0, upcoming.1).homeRow(top: 8, bottom: 6)
                }
                if schedules.loaded && schedules.value.isEmpty {
                    EmptyState("trash.fill", title: tr("Sin horarios de recolección", "No pickup schedules yet"),
                               message: tr("Registra cuándo pasa el camión de ordinarios, aprovechables u orgánicos y te recordaremos sacar la basura.",
                                           "Add when the trash, recycling or organics truck comes by and we'll remind you to take the bins out."))
                        .homeRow(top: 8)
                }
                ForEach(schedules.value) { w in row(w) }
                Color.clear.frame(height: 80).homeRow()
            }
            .refreshable {
                if let sync = app.container.sync { _ = try? await sync.sync() }
            }
        }
        .sensoryFeedback(.selection, trigger: toggleTick)
        .sheet(item: $editor) { target in WasteFormSheet(existing: target.schedule) }
        .onAppear {
            let store = app.container.store, home = app.container.home
            schedules.bind { store.observe(["waste_schedule"]) { try home.wasteSchedules() } }
        }
    }

    /// Soonest collection among active schedules.
    private var nextPickup: (WasteSchedule, LocalDate)? {
        schedules.value.filter(\.active)
            .compactMap { w in app.container.home.nextCollection(w).map { (w, $0) } }
            .min { $0.1 < $1.1 }
    }

    private func nextCard(_ w: WasteSchedule, _ date: LocalDate) -> some View {
        HomeCard(highlight: true) {
            HStack(spacing: 14) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(wasteColor(w.wasteType))
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Próxima recolección", "Next pickup"))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(palette.textMuted)
                    Text(w.wasteType.label)
                        .font(.headline)
                        .contentTransition(.numericText())
                    Text(Dates.showShort(date) + (w.collectionTime.map { " · \($0)" } ?? ""))
                        .font(.subheadline)
                        .foregroundStyle(palette.textMuted)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 8)
                Pill(relative(date), color: wasteColor(w.wasteType))
            }
        }
        .transition(.rise)
    }

    private func relative(_ date: LocalDate) -> String {
        let days = Dates.today().daysUntil(date)
        switch days {
        case ...0: return tr("Hoy", "Today")
        case 1: return tr("Mañana", "Tomorrow")
        default: return tr("En \(days) días", "In \(days) days")
        }
    }

    private func row(_ w: WasteSchedule) -> some View {
        var parts = [Recurrence.describe(w.recurrenceRule)]
        if let t = w.collectionTime { parts.append(tr("a las \(t)", "at \(t)")) }
        if let next = app.container.home.nextCollection(w) { parts.append(tr("Próxima: \(Dates.showShort(next))", "Next: \(Dates.showShort(next))")) }
        if let n = w.notes { parts.append(n) }
        return ListRow(w.wasteType.label, subtitle: parts.joined(separator: " · "),
                       dot: w.active ? wasteColor(w.wasteType) : StatusColors.muted, muted: !w.active, onTap: { editor = .edit(w) })
            .transition(.listItem)
            .homeRow()
            .rowSwipeActions(edit: { editor = .edit(w) }, delete: { delete(w) })
            .rowLeadingAction(w.active ? tr("Pausar", "Pause") : tr("Activar", "Resume"),
                              systemImage: w.active ? "pause.fill" : "play.fill",
                              tint: w.active ? StatusColors.warning : StatusColors.success) { toggleActive(w) }
    }

    private func toggleActive(_ w: WasteSchedule) {
        toggleTick += 1
        var x = w
        x.active.toggle()
        app.run { try app.container.home.saveWaste(x) }
    }

    private func delete(_ w: WasteSchedule) {
        app.run { try app.container.home.deleteWaste(w.id) }
    }
}

/// Dot color per waste type (Android's `wasteColor`).
private func wasteColor(_ t: WasteType) -> Color {
    switch t {
    case .GENERAL: StatusColors.muted
    case .RECYCLABLE: StatusColors.of("blue")
    case .ORGANIC: StatusColors.success
    case .HAZARDOUS: StatusColors.danger
    case .BULKY: StatusColors.of("orange")
    }
}

private enum WasteEditorTarget: Identifiable {
    case new
    case edit(WasteSchedule)
    var id: String {
        switch self { case .new: "new"; case .edit(let w): w.id }
    }
    var schedule: WasteSchedule? { if case .edit(let w) = self { return w }; return nil }
}

/// Android's WasteDialog: weekly on set days or monthly, every N weeks/months, from an anchor date.
private struct WasteFormSheet: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    let existing: WasteSchedule?

    @State private var type: WasteType
    @State private var anchor: LocalDate?
    @State private var days: Set<Int>
    @State private var weekly: Bool
    @State private var interval: String
    @State private var time: LocalTime?
    @State private var before: String
    @State private var notes: String
    @State private var active: Bool

    init(existing: WasteSchedule?) {
        self.existing = existing
        let rec = Recurrence.parse(existing?.recurrenceRule)
        let start = LocalDate.parse(existing?.anchorOn) ?? Dates.today()
        _type = State(initialValue: existing?.wasteType ?? .GENERAL)
        _anchor = State(initialValue: start)
        _days = State(initialValue: (rec?.byDay.isEmpty == false) ? rec!.byDay : [start.dayOfWeek])
        _weekly = State(initialValue: rec?.freq != .MONTHLY)
        _interval = State(initialValue: "\(rec?.interval ?? 1)")
        _time = State(initialValue: LocalTime.parse(existing?.collectionTime ?? "07:00"))
        _before = State(initialValue: "\(existing?.remindMinutesBefore ?? 60)")
        _notes = State(initialValue: existing?.notes ?? "")
        _active = State(initialValue: existing?.active ?? true)
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Horario de recolección", "Pickup schedule") : tr("Editar horario", "Edit schedule"),
                  onSave: save, onDelete: existing.map { e in { delete(e) } }) {
            Dropdown(tr("Tipo de residuo", "Waste type"), options: WasteType.allCases.map { ($0, $0.label) }, selection: $type)
            Dropdown(tr("Frecuencia", "Frequency"),
                     options: [(true, tr("Semanal (días fijos)", "Weekly (set days)")), (false, tr("Mensual", "Monthly"))],
                     selection: Binding(get: { weekly }, set: { v in Motion.animate { weekly = v } }))
            NumberField(weekly ? tr("Cada cuántas semanas", "Every how many weeks") : tr("Cada cuántos meses", "Every how many months"), text: $interval)
            if weekly {
                HStack(spacing: 4) {
                    ForEach(1...7, id: \.self) { d in
                        let on = days.contains(d)
                        Button {
                            var next = days
                            if on { next.remove(d) } else { next.insert(d) }
                            Motion.animate { days = next }
                        } label: {
                            Text(String((Recurrence.short[d] ?? "").prefix(2)))
                                .font(.subheadline.weight(on ? .semibold : .regular))
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .foregroundStyle(on ? palette.text : palette.textMuted)
                                .background(on ? palette.accentContainer : Color.clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(on ? palette.accent.opacity(0.6) : palette.outline, lineWidth: 1))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressableStyle(scale: 0.9))
                        .sensoryFeedback(.selection, trigger: on)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .transition(.rise)
            }
            DateField(weekly ? tr("Desde", "Starting") : tr("Día de la primera recolección", "First pickup date"), date: $anchor, clearable: false)
            TimeField(tr("Hora en que pasa (HH:MM)", "Pickup time (HH:MM)"), time: $time)
            NumberField(tr("Avisarme minutos antes", "Remind me minutes before"), text: $before)
            TextInput(tr("Notas (opcional)", "Notes (optional)"), text: $notes)
            SwitchRow(tr("Activo", "Active"), isOn: $active)
        }
    }

    private func save() -> String? {
        guard let t = time else { return tr("La hora debe tener el formato HH:MM.", "Time must be in HH:MM format.") }
        if weekly && days.isEmpty { return tr("Elige al menos un día.", "Choose at least one day.") }
        let start = anchor ?? Dates.today()
        let n = max(1, Int(interval) ?? 1)
        let rule = weekly ? Recurrence(freq: .WEEKLY, interval: n, byDay: days).toRule()
                          : Recurrence(freq: .MONTHLY, interval: n, byMonthDay: start.day).toRule()
        let notesText = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let error = app.attempt {
            var w: WasteSchedule
            if let existing { w = existing } else {
                w = WasteSchedule(householdId: try app.container.store.hid, wasteType: type, recurrenceRule: rule, anchorOn: start.iso)
            }
            w.wasteType = type
            w.recurrenceRule = rule
            w.anchorOn = start.iso
            w.collectionTime = t.description
            w.remindMinutesBefore = Int(before) ?? 60
            w.notes = notesText.isEmpty ? nil : notesText
            w.active = active
            try app.container.home.saveWaste(w)
        }
        if error == nil { app.say(tr("Horario guardado.", "Schedule saved."), kind: .success) }
        return error
    }

    private func delete(_ w: WasteSchedule) {
        app.run { try app.container.home.deleteWaste(w.id) }
    }
}
