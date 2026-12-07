import Foundation

/// Reminders: standalone, or derived from bills, tasks, waste schedules, maintenance and laundry.
/// The kit keeps the `reminder` table; the app turns `scheduled(from:limit:)` into local notifications.
public final class ReminderService {
    let store: Store
    public let tables: Set<String> = ["reminder"]

    public init(store: Store) { self.store = store }

    public func all() throws -> [Reminder] { try store.list(Reminder.self, order: "active DESC, remind_at") }

    @discardableResult public func save(_ r: Reminder) throws -> Reminder { try store.save(r) }
    public func delete(_ id: String) throws { try store.softDelete("reminder", id) }

    public func forSource(_ type: SourceType, _ sourceId: String) throws -> Reminder? {
        try store.list(Reminder.self, "source_type = ? AND source_id = ?", [type.rawValue, sourceId]).first
    }

    /// Creates or updates the reminder that belongs to a source entity.
    public func upsertFor(_ type: SourceType, _ sourceId: String, _ title: String, _ body: String?, _ remindAt: Int64, rule: String? = nil, active: Bool = true) throws {
        let existing = try forSource(type, sourceId)
        let hid = try store.hid
        var r = existing ?? Reminder(householdId: hid, title: title, remindAt: remindAt, sourceType: type, sourceId: sourceId)
        r.title = title; r.body = body; r.remindAt = remindAt; r.recurrenceRule = rule; r.active = active
        if existing == nil || existing != r { try store.save(r) }
    }

    /// For a reminder attached to a task, the task id.
    public func forSourceOf(_ reminderId: String) throws -> String? {
        guard let r = try store.get(Reminder.self, reminderId), r.sourceType == .TASK else { return nil }
        return r.sourceId
    }

    public func removeFor(_ type: SourceType, _ sourceId: String) throws {
        if let r = try forSource(type, sourceId) { try store.softDelete("reminder", r.id) }
    }

    /// Next occurrence strictly in the future (after `now`) of a recurring reminder, keeping its time of day.
    func nextOccurrence(_ r: Reminder, _ rec: Recurrence, after now: Int64) -> Int64 {
        let anchorDate = Dates.dateOf(r.remindAt)
        let time = Dates.timeOf(r.remindAt)
        var next = rec.nextAfter(anchorDate, anchorDate)
        var guardCount = 0
        while Dates.toMs(next, time) <= now && guardCount < 5000 { next = rec.nextAfter(anchorDate, next); guardCount += 1 }
        return Dates.toMs(next, time)
    }

    /// Called when a notification is delivered: advance recurring reminders, deactivate one-shot ones.
    @discardableResult
    public func fired(_ id: String) throws -> Reminder? {
        try store.tx {
            guard let r = try store.get(Reminder.self, id) else { return nil }
            var updated = r
            if let rec = Recurrence.parse(r.recurrenceRule) {
                updated.remindAt = nextOccurrence(r, rec, after: Dates.nowMs())
            } else {
                updated.active = false
            }
            try store.save(updated, activity: tr("Recordatorio enviado: \(r.title)", "Reminder sent: \(r.title)"))
            return r
        }
    }

    public func snooze(_ id: String, minutes: Int) throws {
        try store.tx {
            guard var r = try store.get(Reminder.self, id) else { return }
            r.remindAt = Dates.nowMs() + Int64(minutes) * 60_000; r.active = true
            try store.save(r, activity: tr("Recordatorio pospuesto: \(r.title)", "Reminder snoozed: \(r.title)"))
        }
    }

    /// "Done" from a notification: same bookkeeping as a delivered reminder (recurring ones advance, one-shot ones end).
    /// For task reminders, also call `TaskService.completeFromReminder`.
    public func complete(_ id: String) throws { try fired(id) }

    /// Active reminders due within the next `days` days (Android's alarm window).
    public func upcoming(days: Int = 30) throws -> [Reminder] {
        try store.list(Reminder.self, "active = 1 AND remind_at <= ?", [Dates.nowMs() + Int64(days) * 86_400_000], order: "remind_at")
    }

    /// What the app should schedule as local notifications, soonest first (at most `limit`; iOS keeps 64 pending).
    /// One-shot reminders missed in the last 24 h are returned with their original time (the app fires them right away,
    /// as Android does); recurring reminders whose stored time has passed are projected to their next occurrence.
    public func scheduled(from: Int64, limit: Int = 60) throws -> [Reminder] {
        var out: [Reminder] = []
        for r in try store.list(Reminder.self, "active = 1", order: "remind_at") {
            guard let rec = Recurrence.parse(r.recurrenceRule) else {
                if r.remindAt > from - 86_400_000 { out.append(r) }
                continue
            }
            if r.remindAt > from {
                out.append(r)
            } else {
                var p = r
                p.remindAt = nextOccurrence(r, rec, after: from)
                out.append(p)
            }
        }
        return Array(out.sorted { $0.remindAt < $1.remindAt }.prefix(max(0, limit)))
    }
}
