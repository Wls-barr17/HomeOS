import SwiftUI
import Combine
import HomeOSKit

// MARK: - Live query (shared by Tasks, Reminders, Calendar, Laundry and Waste)

/// Holds the latest value of `store.observe(tables) { query }` and re-emits after every write to those tables
/// (local saves and Firestore sync). The first value lands without animation; later changes spring in.
@MainActor
final class TasksLiveQuery<Value: Equatable>: ObservableObject {
    @Published private(set) var value: Value
    @Published private(set) var loaded = false
    private var subscription: AnyCancellable?
    private var key: AnyHashable?

    init(_ initial: Value) { value = initial }

    /// Subscribes once per `key` (pass e.g. the visible month to re-query when it changes).
    func bind(key: AnyHashable = AnyHashable(0), _ publisher: () -> AnyPublisher<Value, Never>) {
        guard subscription == nil || self.key != key else { return }
        self.key = key
        subscription = publisher().sink { [weak self] new in
            guard let self else { return }
            if !self.loaded {
                self.value = new
                self.loaded = true
            } else if new != self.value {
                Motion.animate { self.value = new }
            }
        }
    }
}

extension String {
    /// Trimmed text, nil when blank (Android's `ifBlank { null }`).
    fileprivate var blankToNil: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

// MARK: - Tasks

/// Due-date groups (Android's OVERDUE/TODAY/THIS_WEEK/LATER/NO_DATE).
private enum TaskGroup: Int, CaseIterable {
    case overdue, today, week, later, none
    var label: String {
        switch self {
        case .overdue: tr("Atrasadas", "Overdue")
        case .today: tr("Hoy", "Today")
        case .week: tr("Esta semana", "This week")
        case .later: tr("Más adelante", "Later")
        case .none: tr("Sin fecha", "No date")
        }
    }
    static func of(_ task: HomeTask, today: LocalDate) -> TaskGroup {
        guard let d = LocalDate.parse(task.dueOn) else { return .none }
        if d < today { return .overdue }
        if d == today { return .today }
        if d <= today.plusDays(7) { return .week }
        return .later
    }
}

/// Quick filters over the task list.
private enum TaskFilter: Hashable {
    case all, mine, priority, repeating
}

private enum TaskEditorTarget: Identifiable {
    case new
    case edit(HomeTask)
    var id: String {
        switch self { case .new: "new"; case .edit(let t): t.id }
    }
    var task: HomeTask? { if case .edit(let t) = self { return t }; return nil }
}

struct TasksScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @StateObject private var open = TasksLiveQuery<[HomeTask]>([])
    @StateObject private var done = TasksLiveQuery<[HomeTask]>([])
    @StateObject private var members = TasksLiveQuery<[Member]>([])
    @State private var tab = 0
    @State private var filter: TaskFilter = .all
    @State private var editor: TaskEditorTarget?
    /// Tasks whose check-off animation is playing before they move to "Done".
    @State private var checking: Set<String> = []

    private var tasks: TaskService { app.container.tasks }

    var body: some View {
        ScreenScaffold(tr("Tareas", "Tasks"), fab: Fab(tr("Tarea", "Task")) { editor = .new }) {
            VStack(spacing: 0) {
                SegmentedTabs(titles: [tr("Pendientes (\(open.value.count))", "To do (\(open.value.count))"), tr("Completadas", "Done")],
                              selection: $tab)
                FilterChips(options: filterOptions, selection: $filter)
                    .padding(.vertical, 8)
                HomeList {
                    if tab == 0 { openRows } else { doneRows }
                    Color.clear.frame(height: 80).homeRow()
                }
                .refreshable { await refresh() }
                .animation(Motion.spring, value: tab)
                .animation(Motion.spring, value: filter)
            }
        }
        .sheet(item: $editor) { target in
            TaskFormSheet(existing: target.task)
        }
        .onAppear(perform: bind)
    }

    private func bind() {
        let store = app.container.store, tasks = self.tasks, households = app.container.households
        open.bind { store.observe(tasks.tables) { try tasks.open() } }
        done.bind { store.observe(tasks.tables) { try tasks.done() } }
        members.bind { store.observe(households.tables) { try households.members() } }
    }

    private func refresh() async {
        if let sync = app.container.sync { _ = try? await sync.sync() }
    }

    private var filterOptions: [(TaskFilter, String)] {
        var list: [(TaskFilter, String)] = [(.all, tr("Todas", "All"))]
        if members.value.count > 1 || hasAssigned { list.append((.mine, tr("Mías", "Mine"))) }
        list.append((.priority, tr("Prioritarias", "Priority")))
        list.append((.repeating, tr("Recurrentes", "Repeating")))
        return list
    }

    private var hasAssigned: Bool { open.value.contains { $0.assigneeKey != nil } || done.value.contains { $0.assigneeKey != nil } }

    private func matches(_ t: HomeTask) -> Bool {
        switch filter {
        case .all: true
        case .mine: t.assigneeKey != nil && t.assigneeKey == app.session?.userKey
        case .priority: t.priority >= .HIGH
        case .repeating: t.recurrenceRule != nil
        }
    }

    @ViewBuilder private var openRows: some View {
        let today = Dates.today()
        let visible = open.value.filter(matches)
        if open.loaded && open.value.isEmpty {
            EmptyState("checkmark.circle", title: tr("Todo al día", "All caught up"),
                       message: tr("Crea tareas del hogar con prioridad, fecha y repetición.", "Create household tasks with priority, due date and repeat."))
                .homeRow(top: 8)
        } else if open.loaded && visible.isEmpty {
            noMatches.homeRow(top: 8)
        }
        let groups = Dictionary(grouping: visible) { TaskGroup.of($0, today: today) }
        ForEach(TaskGroup.allCases, id: \.self) { group in
            if let list = groups[group], !list.isEmpty {
                SectionTitle(group.label) {
                    Text("\(list.count)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(group == .overdue ? StatusColors.danger : palette.textMuted)
                        .contentTransition(.numericText())
                }
                .homeRow(top: 0, bottom: 0)
                ForEach(list) { task in row(task) }
            }
        }
    }

    @ViewBuilder private var doneRows: some View {
        let visible = done.value.filter(matches)
        if done.loaded && !done.value.isEmpty && visible.isEmpty { noMatches.homeRow(top: 8) }
        ForEach(visible) { task in row(task) }
    }

    private var noMatches: some View {
        Text(tr("Ninguna tarea coincide con el filtro.", "No tasks match this filter."))
            .font(.subheadline)
            .foregroundStyle(palette.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
    }

    private func row(_ task: HomeTask) -> some View {
        let closed = task.status == .DONE || task.status == .CANCELLED
        let overdue = !closed && (LocalDate.parse(task.dueOn).map { $0 < Dates.today() } ?? false)
        return CheckRow(task.title, subtitle: detail(task), checked: closed || checking.contains(task.id),
                        onToggle: { toggle(task, closed: closed) }, onTap: { editor = .edit(task) }) {
            HStack(spacing: 6) {
                if overdue { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(StatusColors.danger).font(.footnote) }
                switch task.priority {
                case .URGENT: Pill(tr("Urgente", "Urgent"), color: StatusColors.danger)
                case .HIGH: Pill(tr("Alta", "High"), color: StatusColors.warning)
                default: EmptyView()
                }
                if task.recurrenceRule != nil {
                    Image(systemName: "repeat")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.textMuted)
                        .accessibilityLabel(tr("Recurrente", "Repeats"))
                }
            }
        }
        .transition(.listItem)
        .homeRow()
        .rowSwipeActions(edit: { editor = .edit(task) }, delete: { delete(task) })
        .rowLeadingAction(closed ? tr("Reabrir", "Reopen") : tr("Hecha", "Done"),
                          systemImage: closed ? "arrow.uturn.backward" : "checkmark",
                          tint: closed ? StatusColors.info : StatusColors.success) { toggle(task, closed: closed) }
        .contextMenu { menu(task, closed: closed) }
    }

    @ViewBuilder private func menu(_ task: HomeTask, closed: Bool) -> some View {
        Button { editor = .edit(task) } label: { Label(tr("Editar", "Edit"), systemImage: "pencil") }
        Menu {
            ForEach(TaskStatus.allCases, id: \.self) { s in
                Button {
                    setStatus(task, s)
                } label: {
                    if task.status == s { Label(s.label, systemImage: "checkmark") } else { Text(s.label) }
                }
            }
        } label: {
            Label(tr("Estado", "Status"), systemImage: "circle.dashed")
        }
        Button(role: .destructive) { delete(task) } label: { Label(tr("Eliminar", "Delete"), systemImage: "trash") }
    }

    private func detail(_ task: HomeTask) -> String {
        var parts: [String] = []
        if let due = task.dueOn { parts.append(Dates.showIso(due) + (task.dueTime.map { " \($0)" } ?? "")) }
        if let area = task.area { parts.append(area) }
        if task.status == .IN_PROGRESS { parts.append(task.status.label) }
        if let rule = task.recurrenceRule { parts.append(Recurrence.describe(rule)) }
        if let key = task.assigneeKey, let m = members.value.first(where: { $0.userKey == key }) { parts.append(m.displayName) }
        return parts.joined(separator: " · ")
    }

    private func toggle(_ task: HomeTask, closed: Bool) {
        if closed {
            app.run { try app.container.tasks.reopen(task.id) }
            return
        }
        guard !checking.contains(task.id) else { return }
        Motion.animate(Motion.pop) { _ = checking.insert(task.id) }
        Task { @MainActor in
            // Let the check-off play before the row moves to "Done".
            try? await Task.sleep(for: .milliseconds(420))
            var next: HomeTask?
            app.run(nil, done: {
                if let next {
                    app.say(tr("Hecha. Próxima: \(Dates.showIso(next.dueOn))", "Done. Next: \(Dates.showIso(next.dueOn))"), kind: .success)
                }
            }) {
                next = try app.container.tasks.complete(task.id)
            }
            try? await Task.sleep(for: .milliseconds(300))
            checking.remove(task.id)
        }
    }

    private func setStatus(_ task: HomeTask, _ status: TaskStatus) {
        guard status != task.status else { return }
        if status == .DONE { toggle(task, closed: false); return }
        app.run { try app.container.tasks.setStatus(task.id, status) }
    }

    private func delete(_ task: HomeTask) {
        app.run(tr("Tarea eliminada.", "Task deleted.")) { try app.container.tasks.delete(task.id) }
    }
}

// MARK: - Task form (Android's TaskDialog; also usable from other screens)

/// Create/edit sheet for a task: title, description, area, priority, assignee, status, due date and time,
/// repetition and a reminder on the due date.
struct TaskFormSheet: View {
    @EnvironmentObject var app: AppModel
    let existing: HomeTask?

    @State private var title: String
    @State private var description: String
    @State private var area: String
    @State private var priority: Priority
    @State private var status: TaskStatus
    @State private var due: LocalDate?
    @State private var time: LocalTime?
    @State private var rule: String?
    @State private var assignee: String?
    @State private var remind = false
    @State private var members: [Member] = []

    init(existing: HomeTask?) {
        self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _description = State(initialValue: existing?.description ?? "")
        _area = State(initialValue: existing?.area ?? "")
        _priority = State(initialValue: existing?.priority ?? .NORMAL)
        _status = State(initialValue: existing?.status ?? .TODO)
        _due = State(initialValue: existing == nil ? Dates.today() : LocalDate.parse(existing?.dueOn))
        _time = State(initialValue: LocalTime.parse(existing?.dueTime))
        _rule = State(initialValue: existing?.recurrenceRule)
        _assignee = State(initialValue: existing?.assigneeKey)
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva tarea", "New task") : tr("Editar tarea", "Edit task"),
                  onSave: save, onDelete: existing.map { e in { delete(e) } }) {
            TextInput(tr("Título", "Title"), text: $title, identifier: "task.title")
            TextInput(tr("Descripción (opcional)", "Description (optional)"), text: $description, multiline: true)
            TextInput(tr("Área o ambiente (Cocina, Baño…)", "Area or room (Kitchen, Bathroom…)"), text: $area)
            Dropdown(tr("Prioridad", "Priority"), options: Priority.allCases.map { ($0, $0.label) }, selection: $priority)
            if !members.isEmpty {
                Dropdown(tr("Responsable", "Assignee"), options: assigneeOptions, selection: $assignee)
            }
            if existing != nil {
                Dropdown(tr("Estado", "Status"), options: TaskStatus.allCases.map { ($0, $0.label) }, selection: $status)
            }
            DateField(tr("Fecha límite", "Due date"), date: $due)
            TimeField(time: $time)
            RecurrencePicker(rule: $rule, anchor: due)
            SwitchRow(tr("Recordarme", "Remind me"),
                      detail: tr("Notificación el día de la tarea (a la hora indicada o a las 9:00)", "Notification on the due date (at the set time or 9:00)"),
                      isOn: $remind)
        }
        .onAppear {
            members = (try? app.container.households.members()) ?? []
            if let e = existing { remind = (try? app.container.tasks.hasReminder(e.id)) ?? false }
        }
    }

    private var assigneeOptions: [(String?, String)] {
        var list: [(String?, String)] = [(nil, tr("Sin asignar", "Unassigned"))]
        list += members.map { (Optional($0.userKey), $0.displayName) }
        if let a = assignee, !members.contains(where: { $0.userKey == a }) { list.append((a, a)) }
        return list
    }

    private func save() -> String? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty { return tr("Escribe el título.", "Enter a title.") }
        if rule != nil && due == nil { return tr("Una tarea recurrente necesita fecha.", "A repeating task needs a due date.") }
        let wasDone = existing?.status == .DONE
        let remind = self.remind
        let error = app.attempt {
            var task: HomeTask
            if let existing { task = existing } else { task = HomeTask(householdId: try app.container.store.hid, title: cleanTitle) }
            task.title = cleanTitle
            task.description = description.blankToNil
            task.area = area.blankToNil
            task.priority = priority
            task.status = status
            task.dueOn = due?.iso
            task.dueTime = time?.description
            task.recurrenceRule = RecurrencePicker.pin(rule, due)
            task.assigneeKey = assignee
            if status == .DONE && !wasDone {
                task.status = .TODO
                try app.container.tasks.save(task, remind: remind)
                try app.container.tasks.complete(task.id)
            } else {
                try app.container.tasks.save(task, remind: remind)
            }
        }
        if error == nil { app.say(tr("Tarea guardada.", "Task saved."), kind: .success) }
        return error
    }

    private func delete(_ task: HomeTask) {
        app.run(tr("Tarea eliminada.", "Task deleted.")) { try app.container.tasks.delete(task.id) }
    }
}
