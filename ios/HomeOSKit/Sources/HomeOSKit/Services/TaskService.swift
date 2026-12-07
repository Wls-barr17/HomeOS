import Foundation

public final class TaskService {
    let store: Store
    let reminders: ReminderService
    public let tables: Set<String> = ["task", "reminder"]

    public init(store: Store, reminders: ReminderService) { self.store = store; self.reminders = reminders }

    public func open() throws -> [HomeTask] {
        try store.list(HomeTask.self, "status IN ('TODO','IN_PROGRESS')",
                       order: "due_on IS NULL, due_on, CASE priority WHEN 'URGENT' THEN 0 WHEN 'HIGH' THEN 1 WHEN 'NORMAL' THEN 2 ELSE 3 END")
    }
    public func done(limit: Int = 50) throws -> [HomeTask] {
        try store.list(HomeTask.self, "status IN ('DONE','CANCELLED')", order: "completed_at DESC", limit: limit)
    }
    public func dueBetween(_ from: String, _ to: String) throws -> [HomeTask] {
        try store.list(HomeTask.self, "status IN ('TODO','IN_PROGRESS') AND due_on BETWEEN ? AND ?", [from, to], order: "due_on")
    }
    public func overdue() throws -> [HomeTask] {
        try store.list(HomeTask.self, "status IN ('TODO','IN_PROGRESS') AND due_on < ?", [Dates.today().iso], order: "due_on")
    }
    public func completedIn(_ month: String) throws -> Int {
        try store.list(HomeTask.self, "status = 'DONE' AND completed_at IS NOT NULL").filter { Dates.month(Dates.dateOf($0.completedAt!)) == month }.count
    }

    /// Saves a task; `remind` creates/updates a reminder at the due date and time (09:00 by default).
    @discardableResult
    public func save(_ task: HomeTask, remind: Bool) throws -> HomeTask {
        try store.tx {
            try require(!task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, tr("Escribe el título de la tarea.", "Enter a title for the task."))
            var t = task
            if task.recurrenceRule != nil && task.seriesId == nil { t.seriesId = task.id }
            let saved = try store.save(t)
            try syncReminder(saved, remind)
            return saved
        }
    }

    public func hasReminder(_ taskId: String) throws -> Bool { try reminders.forSource(.TASK, taskId)?.active == true }

    private func syncReminder(_ t: HomeTask, _ remind: Bool) throws {
        guard remind, let due = LocalDate.parse(t.dueOn), t.status != .DONE, t.status != .CANCELLED else {
            try reminders.removeFor(.TASK, t.id); return
        }
        let time = LocalTime.parse(t.dueTime) ?? LocalTime(9, 0)
        try reminders.upsertFor(.TASK, t.id, t.title, t.description ?? tr("Tarea pendiente para hoy.", "Task due today."), Dates.toMs(due, time))
    }

    /// A4: completing a recurring task schedules the next occurrence. Returns the next task, if any.
    @discardableResult
    public func complete(_ id: String) throws -> HomeTask? {
        try store.tx {
            guard let t = try store.get(HomeTask.self, id) else { return nil }
            let remind = try hasReminder(id)
            var doneTask = t
            doneTask.status = .DONE; doneTask.completedAt = Dates.nowMs()
            try store.save(doneTask, activity: tr("Tarea completada: \(t.title)", "Task completed: \(t.title)"))
            try reminders.removeFor(.TASK, id)
            guard let rec = Recurrence.parse(t.recurrenceRule) else { return nil }
            let base = LocalDate.parse(t.dueOn) ?? Dates.today()
            var nextDue = rec.nextAfter(base, base)
            while nextDue < Dates.today() { nextDue = rec.nextAfter(base, nextDue) }
            var next = t
            next.id = newId(); next.status = .TODO; next.completedAt = nil; next.dueOn = nextDue.iso; next.seriesId = t.seriesId ?? t.id
            let saved = try save(next, remind: remind)
            try store.logAutomation("task", next.id, tr("Siguiente ocurrencia de “\(t.title)” para el \(Dates.show(nextDue))", "Next “\(t.title)” scheduled for \(Dates.show(nextDue))"))
            return saved
        }
    }

    /// "Done" pressed on a task reminder notification.
    @discardableResult
    public func completeFromReminder(_ reminderId: String) throws -> HomeTask? {
        guard let taskId = try reminders.forSourceOf(reminderId) else { return nil }
        return try complete(taskId)
    }

    public func reopen(_ id: String) throws {
        try store.tx {
            guard var t = try store.get(HomeTask.self, id) else { return }
            t.status = .TODO; t.completedAt = nil
            try store.save(t)
        }
    }

    public func setStatus(_ id: String, _ status: TaskStatus) throws {
        try store.tx {
            if status == .DONE { try complete(id); return }
            guard var t = try store.get(HomeTask.self, id) else { return }
            t.status = status
            try store.save(t)
        }
    }

    public func delete(_ id: String) throws {
        try store.tx {
            try store.softDelete("task", id)
            try reminders.removeFor(.TASK, id)
        }
    }
}
