package com.homeos.homeos.data.service

import com.homeos.homeos.core.tr
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Recurrence
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.*
import java.io.File
import java.time.LocalTime

/** Laundry, waste collection and manual calendar events. */
class HomeService(private val store: Store, private val reminders: ReminderService, private val finance: FinanceService) {
    fun loads(limit: Int = 100) = store.list(T.laundry, order = "started_at DESC", limit = limit)
    fun activeLoads() = store.list(T.laundry, "status <> 'DONE'", order = "started_at")

    fun saveLoad(l: LaundryLoad): LaundryLoad = store.tx {
        val saved = store.save(T.laundry, l)
        val minutes = l.cycleMinutes
        if (l.status != LaundryStatus.DONE && minutes != null && minutes > 0) {
            reminders.upsertFor(SourceType.LAUNDRY, l.id, tr("Lavada lista: ${l.clothingType.label}", "Load ready: ${l.clothingType.label}"), tr("El ciclo${l.cycle?.let { " $it" } ?: ""} terminó.", "The${l.cycle?.let { " $it" } ?: ""} cycle is done."), l.startedAt + minutes * 60_000L)
        } else reminders.removeFor(SourceType.LAUNDRY, l.id)
        saved
    }

    fun advanceLoad(l: LaundryLoad) = saveLoad(when (l.status) {
        LaundryStatus.WASHING -> l.copy(status = LaundryStatus.DRYING)
        LaundryStatus.DRYING -> l.copy(status = LaundryStatus.DONE, finishedAt = Dates.nowMs())
        LaundryStatus.DONE -> l
    })

    fun deleteLoad(id: String) = store.tx { store.softDelete("laundry_load", id); reminders.removeFor(SourceType.LAUNDRY, id) }

    // ───── Residuos ─────
    fun wasteSchedules() = store.list(T.waste, order = "waste_type")

    fun saveWaste(w: WasteSchedule): WasteSchedule = store.tx {
        require(Recurrence.parse(w.recurrenceRule) != null) { tr("Elige cada cuánto pasa la recolección.", "Choose how often pickup happens.") }
        val saved = store.save(T.waste, w)
        syncWasteReminder(saved)
        saved
    }

    fun deleteWaste(id: String) = store.tx { store.softDelete("waste_schedule", id); reminders.removeFor(SourceType.WASTE, id) }

    fun nextCollection(w: WasteSchedule): java.time.LocalDate? {
        val rec = Recurrence.parse(w.recurrenceRule) ?: return null
        val anchor = Dates.parseIso(w.anchorOn) ?: return null
        val today = Dates.today()
        return if (rec.matches(anchor, today)) today else rec.nextAfter(anchor, today)
    }

    private fun syncWasteReminder(w: WasteSchedule) {
        if (!w.active) { reminders.removeFor(SourceType.WASTE, w.id); return }
        val next = nextCollection(w) ?: return
        val time = Dates.parseTime(w.collectionTime) ?: LocalTime.of(7, 0)
        var at = Dates.toMs(next, time) - w.remindMinutesBefore * 60_000L
        if (at < Dates.nowMs()) {
            val rec = Recurrence.parse(w.recurrenceRule)!!
            at = Dates.toMs(rec.nextAfter(Dates.parseIso(w.anchorOn)!!, next), time) - w.remindMinutesBefore * 60_000L
        }
        reminders.upsertFor(SourceType.WASTE, w.id, tr("Sacar residuos: ${w.wasteType.label}", "Take out the trash: ${w.wasteType.label}"), tr("La recolección pasa a las ${time}.", "Pickup is at ${time}."), at, w.recurrenceRule)
    }

    // ───── Eventos ─────
    fun events() = store.list(T.event, order = "starts_at")
    fun saveEvent(e: CalendarEvent, remindMinutesBefore: Int?) = store.tx {
        val saved = store.save(T.event, e)
        if (remindMinutesBefore != null && e.startsAt - remindMinutesBefore * 60_000L > Dates.nowMs())
            reminders.upsertFor(SourceType.EVENT, e.id, e.title, e.location ?: e.description, e.startsAt - remindMinutesBefore * 60_000L, e.recurrenceRule)
        else reminders.removeFor(SourceType.EVENT, e.id)
        saved
    }
    fun deleteEvent(id: String) = store.tx { store.softDelete("calendar_event", id); reminders.removeFor(SourceType.EVENT, id) }
}

/** Assets, repairs (A8) and preventive maintenance. */
class MaintenanceService(private val store: Store, private val reminders: ReminderService, private val finance: FinanceService) {
    val tables = arrayOf("asset", "repair", "maintenance_plan", "document")

    fun assets() = store.list(T.asset, order = "name COLLATE NOCASE")
    fun repairs() = store.list(T.repair, order = "CASE status WHEN 'RESOLVED' THEN 1 WHEN 'CANCELLED' THEN 2 ELSE 0 END, reported_on DESC")
    fun plans() = store.list(T.plan, order = "active DESC, next_due_on")
    fun openRepairs() = store.list(T.repair, "status NOT IN ('RESOLVED','CANCELLED')")
    fun warrantiesExpiring(days: Long = 30) = store.list(T.asset, "warranty_until IS NOT NULL AND warranty_until BETWEEN ? AND ?",
        listOf(Dates.today().toString(), Dates.today().plusDays(days).toString()), "warranty_until")

    fun saveAsset(a: Asset) = store.save(T.asset, a)
    fun deleteAsset(id: String) = store.softDelete("asset", id)

    /** A8: a resolved repair with a cost generates (once) a linked maintenance expense. */
    fun saveRepair(r: Repair, accountId: String?): Repair = store.tx {
        val resolved = if (r.status == RepairStatus.RESOLVED && r.resolvedOn == null) r.copy(resolvedOn = Dates.today().toString()) else r
        val saved = store.save(T.repair, resolved)
        val cost = resolved.costMinor
        if (resolved.status == RepairStatus.RESOLVED && cost != null && cost > 0 && accountId != null) {
            val existing = store.list(T.txn, "source_type = 'REPAIR' AND source_id = ?", listOf(r.id)).firstOrNull()
            val cat = finance.categories(CategoryKind.EXPENSE).let { cats -> (Defaults.MAINTENANCE.firstIn(cats) { it.name } ?: cats.first()).id }
            val txn = (existing ?: Txn(householdId = store.hid, type = TxnType.EXPENSE, amountMinor = cost, accountId = accountId, categoryId = cat,
                occurredOn = resolved.resolvedOn!!, sourceType = "REPAIR", sourceId = r.id))
                .copy(amountMinor = cost, description = tr("Reparación: ${r.title}", "Repair: ${r.title}"), merchant = r.provider)
            finance.saveTransaction(txn)
            if (existing == null) store.logAutomation("repair", r.id, tr("Costo de la reparación “${r.title}” registrado como gasto", "Cost of repair “${r.title}” recorded as an expense"))
        }
        if (resolved.status == RepairStatus.SCHEDULED && resolved.scheduledOn != null) {
            Dates.parseIso(resolved.scheduledOn)?.let { reminders.upsertFor(SourceType.REPAIR, r.id, tr("Reparación: ${r.title}", "Repair: ${r.title}"), resolved.provider, Dates.toMs(it, LocalTime.of(8, 0))) }
        } else reminders.removeFor(SourceType.REPAIR, r.id)
        saved
    }
    fun deleteRepair(id: String) = store.tx { store.softDelete("repair", id); reminders.removeFor(SourceType.REPAIR, id) }

    fun savePlan(p: MaintenancePlan): MaintenancePlan = store.tx {
        val saved = store.save(T.plan, p)
        syncPlanReminder(saved)
        saved
    }

    /** Marks preventive maintenance as done: advances the next date, optionally with an expense. */
    fun completePlan(id: String, costMinor: Long?, accountId: String?) = store.tx {
        val p = store.get(T.plan, id) ?: return@tx
        val rec = Recurrence.parse(p.recurrenceRule) ?: return@tx
        val due = Dates.parseIso(p.nextDueOn) ?: Dates.today()
        var next = rec.nextAfter(due, due)
        while (!next.isAfter(Dates.today())) next = rec.nextAfter(due, next)
        val updated = store.save(T.plan, p.copy(nextDueOn = next.toString()), tr("Mantenimiento realizado: ${p.title}", "Maintenance done: ${p.title}"))
        if (costMinor != null && costMinor > 0 && accountId != null) {
            val cat = finance.categories(CategoryKind.EXPENSE).let { cats -> (Defaults.MAINTENANCE.firstIn(cats) { it.name } ?: cats.first()).id }
            finance.saveTransaction(Txn(householdId = store.hid, type = TxnType.EXPENSE, amountMinor = costMinor, accountId = accountId, categoryId = cat,
                occurredOn = Dates.today().toString(), description = tr("Mantenimiento: ${p.title}", "Maintenance: ${p.title}"), sourceType = "MAINTENANCE", sourceId = p.id))
        }
        syncPlanReminder(updated)
        store.logAutomation("maintenance_plan", p.id, tr("Próximo mantenimiento de “${p.title}”: ${Dates.show(next)}", "Next maintenance for “${p.title}”: ${Dates.show(next)}"))
    }

    fun deletePlan(id: String) = store.tx { store.softDelete("maintenance_plan", id); reminders.removeFor(SourceType.MAINTENANCE, id) }

    private fun syncPlanReminder(p: MaintenancePlan) {
        val due = Dates.parseIso(p.nextDueOn)
        if (!p.active || due == null) { reminders.removeFor(SourceType.MAINTENANCE, p.id); return }
        reminders.upsertFor(SourceType.MAINTENANCE, p.id, tr("Mantenimiento: ${p.title}", "Maintenance: ${p.title}"), tr("Programado para hoy.", "Scheduled for today."), Dates.toMs(due, LocalTime.of(9, 0)))
    }
}

/** Documents are copied into app-private storage; metadata syncs, files stay on the device. */
class DocumentService(private val store: Store, private val context: Context) {
    fun documents() = store.list(T.document, order = "created_at DESC")
    fun expiring(days: Long = 30) = store.list(T.document, "expires_on IS NOT NULL AND expires_on BETWEEN ? AND ?",
        listOf(Dates.today().toString(), Dates.today().plusDays(days).toString()), "expires_on")

    fun import(uri: Uri, title: String, type: DocType, issuedOn: String?, expiresOn: String?, linkedType: String?, linkedId: String?): HomeDocument {
        val resolver = context.contentResolver
        var name = tr("documento", "document"); var size = 0L
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { c ->
            if (c.moveToFirst()) { name = c.getString(0) ?: name; size = if (c.isNull(1)) 0 else c.getLong(1) }
        }
        val mime = resolver.getType(uri) ?: "application/octet-stream"
        val doc = HomeDocument(householdId = store.hid, title = title.ifBlank { name }, type = type, fileName = name, mimeType = mime,
            sizeBytes = size, localPath = "", issuedOn = issuedOn, expiresOn = expiresOn, linkedType = linkedType, linkedId = linkedId)
        val dir = File(context.filesDir, "documents").apply { mkdirs() }
        val ext = name.substringAfterLast('.', "").take(8).let { if (it.isBlank()) "" else ".$it" }
        val file = File(dir, doc.id + ext)
        resolver.openInputStream(uri)?.use { input -> file.outputStream().use { input.copyTo(it) } } ?: error(tr("No se pudo leer el archivo.", "Couldn't read the file."))
        return store.save(T.document, doc.copy(localPath = file.absolutePath, sizeBytes = file.length()))
    }

    fun save(d: HomeDocument) = store.save(T.document, d)
    fun delete(d: HomeDocument) = store.tx {
        store.softDelete("document", d.id)
        File(d.localPath).takeIf { it.exists() }?.delete()
    }
    fun file(d: HomeDocument): File? = File(d.localPath).takeIf { it.exists() }
}
