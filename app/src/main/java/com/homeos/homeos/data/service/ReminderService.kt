package com.homeos.homeos.data.service

import com.homeos.homeos.core.tr
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Recurrence
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.Reminder
import com.homeos.homeos.domain.SourceType

/** Reminders: standalone, or derived from bills, tasks, waste schedules, maintenance and laundry. */
class ReminderService(private val store: Store) {
    fun all() = store.list(T.reminder, order = "active DESC, remind_at")

    fun save(r: Reminder) = store.save(T.reminder, r)
    fun delete(id: String) = store.softDelete("reminder", id)

    fun forSource(type: SourceType, sourceId: String): Reminder? =
        store.list(T.reminder, "source_type = ? AND source_id = ?", listOf(type.name, sourceId)).firstOrNull()

    /** Creates or updates the reminder that belongs to a source entity. */
    fun upsertFor(type: SourceType, sourceId: String, title: String, body: String?, remindAt: Long, rule: String? = null, active: Boolean = true) {
        val existing = forSource(type, sourceId)
        val r = (existing ?: Reminder(householdId = store.hid, title = title, remindAt = remindAt, sourceType = type, sourceId = sourceId))
            .copy(title = title, body = body, remindAt = remindAt, recurrenceRule = rule, active = active)
        if (existing == null || existing != r) store.save(T.reminder, r)
    }

    /** For a reminder attached to a task, the task id. */
    fun forSourceOf(reminderId: String): String? =
        store.get(T.reminder, reminderId)?.takeIf { it.sourceType == SourceType.TASK }?.sourceId

    fun removeFor(type: SourceType, sourceId: String) {
        forSource(type, sourceId)?.let { store.softDelete("reminder", it.id) }
    }

    /** Called when an alarm fires: advance recurring reminders, deactivate one-shot ones. */
    fun fired(id: String): Reminder? = store.tx {
        val r = store.get(T.reminder, id) ?: return@tx null
        val rec = Recurrence.parse(r.recurrenceRule)
        val updated = if (rec == null) r.copy(active = false) else {
            val anchorDate = Dates.dateOf(r.remindAt)
            var next = rec.nextAfter(anchorDate, anchorDate)
            while (Dates.toMs(next, Dates.timeOf(r.remindAt)) <= Dates.nowMs()) next = rec.nextAfter(anchorDate, next)
            r.copy(remindAt = Dates.toMs(next, Dates.timeOf(r.remindAt)))
        }
        store.save(T.reminder, updated, tr("Recordatorio enviado: ${r.title}", "Reminder sent: ${r.title}"))
        r
    }

    fun snooze(id: String, minutes: Int) = store.tx {
        store.get(T.reminder, id)?.let { store.save(T.reminder, it.copy(remindAt = Dates.nowMs() + minutes * 60_000L, active = true), tr("Recordatorio pospuesto: ${it.title}", "Reminder snoozed: ${it.title}")) }
    }

    /** Active reminders due within the next [days] days (used by the alarm scheduler). */
    fun upcoming(days: Int = 30): List<Reminder> =
        store.list(T.reminder, "active = 1 AND remind_at <= ?", listOf(Dates.nowMs() + days * 86_400_000L), "remind_at")
}
