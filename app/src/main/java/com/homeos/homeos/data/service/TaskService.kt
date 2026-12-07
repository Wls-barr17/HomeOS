package com.homeos.homeos.data.service

import com.homeos.homeos.core.tr
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Recurrence
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.*
import java.time.LocalTime

class TaskService(private val store: Store, private val reminders: ReminderService) {
    fun open() = store.list(T.task, "status IN ('TODO','IN_PROGRESS')", order = "due_on IS NULL, due_on, CASE priority WHEN 'URGENT' THEN 0 WHEN 'HIGH' THEN 1 WHEN 'NORMAL' THEN 2 ELSE 3 END")
    fun done(limit: Int = 50) = store.list(T.task, "status IN ('DONE','CANCELLED')", order = "completed_at DESC", limit = limit)
    fun dueBetween(from: String, to: String) = store.list(T.task, "status IN ('TODO','IN_PROGRESS') AND due_on BETWEEN ? AND ?", listOf(from, to), "due_on")
    fun overdue() = store.list(T.task, "status IN ('TODO','IN_PROGRESS') AND due_on < ?", listOf(Dates.today().toString()), "due_on")
    fun completedIn(month: String) =
        store.list(T.task, "status = 'DONE' AND completed_at IS NOT NULL").count { Dates.month(Dates.dateOf(it.completedAt!!)) == month }

    /** Saves a task; [remind] creates/updates a reminder at the due date and time (09:00 by default). */
    fun save(task: HomeTask, remind: Boolean): HomeTask = store.tx {
        require(task.title.isNotBlank()) { tr("Escribe el título de la tarea.", "Enter a title for the task.") }
        val t = if (task.recurrenceRule != null && task.seriesId == null) task.copy(seriesId = task.id) else task
        val saved = store.save(T.task, t)
        syncReminder(saved, remind)
        saved
    }

    fun hasReminder(taskId: String) = reminders.forSource(SourceType.TASK, taskId)?.active == true

    private fun syncReminder(t: HomeTask, remind: Boolean) {
        val due = Dates.parseIso(t.dueOn)
        if (!remind || due == null || t.status == TaskStatus.DONE || t.status == TaskStatus.CANCELLED) { reminders.removeFor(SourceType.TASK, t.id); return }
        val time = Dates.parseTime(t.dueTime) ?: LocalTime.of(9, 0)
        reminders.upsertFor(SourceType.TASK, t.id, t.title, t.description ?: tr("Tarea pendiente para hoy.", "Task due today."), Dates.toMs(due, time))
    }

    /** A4: completing a recurring task schedules the next occurrence. Returns the next task, if any. */
    fun complete(id: String): HomeTask? = store.tx {
        val t = store.get(T.task, id) ?: return@tx null
        val remind = hasReminder(id)
        store.save(T.task, t.copy(status = TaskStatus.DONE, completedAt = Dates.nowMs()), tr("Tarea completada: ${t.title}", "Task completed: ${t.title}"))
        reminders.removeFor(SourceType.TASK, id)
        val rec = Recurrence.parse(t.recurrenceRule) ?: return@tx null
        val base = Dates.parseIso(t.dueOn) ?: Dates.today()
        var nextDue = rec.nextAfter(base, base)
        while (nextDue.isBefore(Dates.today())) nextDue = rec.nextAfter(base, nextDue)
        val next = t.copy(id = com.homeos.homeos.core.newId(), status = TaskStatus.TODO, completedAt = null, dueOn = nextDue.toString(), seriesId = t.seriesId ?: t.id)
        save(next, remind)
        store.logAutomation("task", next.id, tr("Siguiente ocurrencia de “${t.title}” para el ${Dates.show(nextDue)}", "Next “${t.title}” scheduled for ${Dates.show(nextDue)}"))
        next
    }

    fun reopen(id: String) = store.tx { store.get(T.task, id)?.let { store.save(T.task, it.copy(status = TaskStatus.TODO, completedAt = null)) } }
    fun setStatus(id: String, status: TaskStatus) = store.tx {
        if (status == TaskStatus.DONE) complete(id) else store.get(T.task, id)?.let { store.save(T.task, it.copy(status = status)) }
    }
    fun delete(id: String) = store.tx { store.softDelete("task", id); reminders.removeFor(SourceType.TASK, id) }
}
