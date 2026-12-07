import SwiftUI
import HomeOSKit

/// Unified calendar (Android's CalendarScreen): month grid with colored dots per kind, agenda for the selected day
/// (`calendar.agenda`) and manual events with an optional reminder.
struct CalendarScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var agenda = TasksLiveQuery<[AgendaItem]>([])
    @State private var month: YearMonth = Dates.today().yearMonth
    @State private var selected: LocalDate = Dates.today()
    /// +1 when moving forward in time, -1 backwards (direction of the month slide).
    @State private var direction = 1
    @State private var editor: CalendarEventTarget?
    @Namespace private var ns

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        ScreenScaffold(tr("Calendario", "Calendar"), fab: Fab(tr("Evento", "Event")) { editor = .new(selected) }, actions: {
            if month != Dates.today().yearMonth || selected != Dates.today() {
                IconAction("calendar.badge.clock", label: tr("Hoy", "Today")) { goToday() }
                    .transition(.scale.combined(with: .opacity))
            }
        }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    monthSelector
                    weekdayHeader
                    grid
                        .id(month)
                        .transition(monthTransition)
                        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
                            guard abs(v.translation.width) > abs(v.translation.height), abs(v.translation.width) > 40 else { return }
                            changeMonth(v.translation.width < 0 ? 1 : -1)
                        })
                    SectionTitle(Dates.showShort(selected))
                        .contentTransition(.numericText())
                    dayAgenda
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 96)
            }
            .clipped()
            .refreshable {
                if let sync = app.container.sync { _ = try? await sync.sync() }
            }
        }
        .sheet(item: $editor) { target in
            CalendarEventSheet(existing: target.event, day: target.day)
        }
        .onAppear(perform: bind)
        .onChange(of: month) { _, _ in bind() }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func bind() {
        let calendar = app.container.calendar, store = app.container.store, m = month
        agenda.bind(key: AnyHashable(m.description)) { store.observe(calendar.tables) { try calendar.agenda(m.first, m.last) } }
    }

    private var byDay: [LocalDate: [AgendaItem]] { Dictionary(grouping: agenda.value, by: \.date) }

    private var monthTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: direction > 0 ? .leading : .trailing).combined(with: .opacity))
    }

    private var monthSelector: some View {
        HStack {
            IconAction("chevron.left", label: tr("Mes anterior", "Previous month")) { changeMonth(-1) }
            Text(Dates.showMonth(month))
                .font(.headline)
                .frame(maxWidth: .infinity)
                .contentTransition(.numericText(countsDown: direction < 0))
            IconAction("chevron.right", label: tr("Mes siguiente", "Next month")) { changeMonth(1) }
        }
        .padding(.vertical, 4)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 4) {
            ForEach(Array(Dates.weekdayInitials.enumerated()), id: \.offset) { _, d in
                Text(d)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.textMuted)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var cells: [LocalDate?] {
        let first = month.first
        let offset = first.dayOfWeek - 1
        return Array(repeating: nil, count: offset) + (1...first.lengthOfMonth).map { LocalDate(month.year, month.month, $0) }
    }

    private var grid: some View {
        let today = Dates.today()
        let days = byDay
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                if let day {
                    dayCell(day, today: today, kinds: distinctKinds(days[day] ?? []))
                } else {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                }
            }
        }
    }

    private func distinctKinds(_ items: [AgendaItem]) -> [AgendaKind] {
        var seen: [AgendaKind] = []
        for i in items where !seen.contains(i.kind) { seen.append(i.kind) }
        return Array(seen.prefix(4))
    }

    private func dayCell(_ day: LocalDate, today: LocalDate, kinds: [AgendaKind]) -> some View {
        let isSelected = day == selected
        let isToday = day == today
        return Button {
            Motion.animate { selected = day }
        } label: {
            VStack(spacing: 4) {
                Text("\(day.day)")
                    .font(.body.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? palette.accent : palette.text)
                HStack(spacing: 2) {
                    ForEach(kinds, id: \.self) { k in Dot(color: calendarAgendaColor(k), size: 5) }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.surface)
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.accentContainer)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.accent.opacity(0.5), lineWidth: 1))
                            .matchedGeometryEffect(id: "selectedDay", in: ns)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .accessibilityLabel(Dates.showShort(day))
        .accessibilityValue(kinds.map(\.label).joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var dayAgenda: some View {
        let items = byDay[selected] ?? []
        if items.isEmpty {
            Text(tr("Nada programado este día.", "Nothing scheduled for this day."))
                .foregroundStyle(palette.textMuted)
                .transition(.opacity)
        }
        VStack(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                ListRow(item.title, subtitle: ([item.kind.label] + [item.detail].compactMap { $0 }).joined(separator: " · "),
                        dot: calendarAgendaColor(item.kind), onTap: { open(item) })
                    .staggeredAppear(index)
                    .transition(.listItem)
            }
        }
        .id(selected)
        .transition(.opacity)
    }

    private func open(_ item: AgendaItem) {
        switch item.kind {
        case .EVENT:
            let id = item.refId
            app.load({ try app.container.home.events().first { $0.id == id } }) { event in
                if let event { editor = .edit(event, item.date) }
            }
        case .TASK: app.go(.tasks)
        case .BILL: app.go(.finance)
        case .MEAL: app.go(.meals)
        case .WASTE: app.go(.waste)
        case .MAINTENANCE, .REPAIR: app.go(.maintenance)
        case .LAUNDRY: app.go(.laundry)
        case .REMINDER: app.go(.reminders)
        }
    }

    private func changeMonth(_ delta: Int) {
        direction = delta
        let next = month.plus(delta)
        Motion.animate {
            month = next
            selected = next == Dates.today().yearMonth ? Dates.today() : next.first
        }
    }

    private func goToday() {
        let today = Dates.today()
        direction = today.yearMonth < month ? -1 : 1
        Motion.animate {
            month = today.yearMonth
            selected = today
        }
    }
}

/// Dot color per agenda kind (Android's `agendaColor`).
func calendarAgendaColor(_ kind: AgendaKind) -> Color {
    switch kind {
    case .BILL: StatusColors.warning
    case .TASK: StatusColors.info
    case .MEAL: StatusColors.success
    case .WASTE: StatusColors.of("teal")
    case .MAINTENANCE, .REPAIR: StatusColors.of("brown")
    case .EVENT: StatusColors.of("purple")
    case .LAUNDRY: StatusColors.of("cyan")
    case .REMINDER: StatusColors.of("pink")
    }
}

private enum CalendarEventTarget: Identifiable {
    case new(LocalDate)
    case edit(CalendarEvent, LocalDate)
    var id: String {
        switch self { case .new(let d): "new-\(d.iso)"; case .edit(let e, _): e.id }
    }
    var event: CalendarEvent? { if case .edit(let e, _) = self { return e }; return nil }
    var day: LocalDate {
        switch self { case .new(let d): d; case .edit(_, let d): d }
    }
}

/// Android's EventDialog, with a choice of how long before the event to be reminded.
private struct CalendarEventSheet: View {
    @EnvironmentObject var app: AppModel
    let existing: CalendarEvent?

    @State private var title: String
    @State private var location: String
    @State private var notes: String
    @State private var date: LocalDate?
    @State private var time: LocalTime?
    @State private var rule: String?
    @State private var remind: Bool
    @State private var before: Int

    init(existing: CalendarEvent?, day: LocalDate) {
        self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _location = State(initialValue: existing?.location ?? "")
        _notes = State(initialValue: existing?.description ?? "")
        _date = State(initialValue: existing.map { Dates.dateOf($0.startsAt) } ?? day)
        _time = State(initialValue: existing.flatMap { $0.allDay ? nil : Dates.timeOf($0.startsAt) })
        _rule = State(initialValue: existing?.recurrenceRule)
        _remind = State(initialValue: existing == nil)
        _before = State(initialValue: existing?.allDay == true ? 0 : 60)
    }

    private var beforeOptions: [(Int, String)] {
        [
            (0, time == nil ? tr("A las 9:00 del día", "At 9:00 that day") : tr("A la hora del evento", "At the time of the event")),
            (10, tr("10 minutos antes", "10 minutes before")),
            (30, tr("30 minutos antes", "30 minutes before")),
            (60, tr("Una hora antes", "One hour before")),
            (120, tr("2 horas antes", "2 hours before")),
            (1440, tr("Un día antes", "One day before")),
        ]
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nuevo evento", "New event") : tr("Editar evento", "Edit event"),
                  onSave: save, onDelete: existing.map { e in { delete(e) } }) {
            TextInput(tr("Título", "Title"), text: $title)
            DateField(tr("Fecha", "Date"), date: $date, clearable: false)
            TimeField(tr("Hora (vacío = todo el día)", "Time (empty = all day)"), time: $time)
            TextInput(tr("Lugar (opcional)", "Location (optional)"), text: $location)
            TextInput(tr("Notas (opcional)", "Notes (optional)"), text: $notes, multiline: true)
            RecurrencePicker(rule: $rule, anchor: date)
            SwitchRow(tr("Recordarme", "Remind me"),
                      detail: remind ? nil : tr("Una hora antes (o a las 9:00 si es todo el día)", "One hour before (or at 9:00 if all day)"),
                      isOn: Binding(get: { remind }, set: { v in Motion.animate { remind = v } }))
            if remind {
                Dropdown(tr("Avisarme", "Remind me"), options: beforeOptions, selection: $before)
                    .transition(.rise)
            }
        }
        .onAppear(perform: loadReminder)
        .onChange(of: time == nil) { _, allDay in
            // Same defaults as Android: one hour before, or at 9:00 for all-day events.
            if allDay && before == 60 { before = 0 } else if !allDay && before == 0 { before = 60 }
        }
    }

    /// Editing keeps the event's current reminder (and its offset) instead of dropping it.
    private func loadReminder() {
        guard let e = existing, let r = try? app.container.reminders.forSource(.EVENT, e.id) else { return }
        remind = r.active
        let minutes = Int((e.startsAt - r.remindAt) / 60_000)
        if minutes >= 0 {
            if !beforeOptions.contains(where: { $0.0 == minutes }) {
                before = beforeOptions.map(\.0).min { abs($0 - minutes) < abs($1 - minutes) } ?? 60
            } else {
                before = minutes
            }
        }
    }

    private func save() -> String? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty { return tr("Escribe el título.", "Enter a title.") }
        let day = date ?? Dates.today()
        let place = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let desc = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let minutes: Int? = remind ? before : nil
        let error = app.attempt {
            var e: CalendarEvent
            if let existing { e = existing } else { e = CalendarEvent(householdId: try app.container.store.hid, title: cleanTitle, startsAt: 0) }
            e.title = cleanTitle
            e.location = place.isEmpty ? nil : place
            e.description = desc.isEmpty ? nil : desc
            e.startsAt = Dates.toMs(day, time ?? LocalTime(9, 0))
            e.allDay = time == nil
            e.recurrenceRule = RecurrencePicker.pin(rule, day)
            try app.container.home.saveEvent(e, remindMinutesBefore: minutes)
        }
        if error == nil { app.say(tr("Evento guardado.", "Event saved."), kind: .success) }
        return error
    }

    private func delete(_ e: CalendarEvent) {
        app.run(tr("Evento eliminado.", "Event deleted.")) { try app.container.home.deleteEvent(e.id) }
    }
}
