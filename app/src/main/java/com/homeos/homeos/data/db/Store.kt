package com.homeos.homeos.data.db

import com.homeos.homeos.core.tr
import android.content.ContentValues
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.newId
import com.homeos.homeos.data.HomeDatabase
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import org.json.JSONObject

/** Who is writing and in which household. */
data class Scope(val householdId: String, val actorKey: String, val cloud: Boolean)

/**
 * Single write path for all synced tables. In one SQLite transaction it:
 * stamps bookkeeping columns, writes the row, appends to sync_outbox (cloud sessions)
 * and activity_log, then notifies observers after commit.
 */
class Store(val database: HomeDatabase, private val scopeProvider: () -> Scope?) {
    private val changes = MutableSharedFlow<Set<String>>(extraBufferCapacity = 64)
    private val pending = ThreadLocal<MutableSet<String>?>()
    var onCommitted: ((Set<String>) -> Unit)? = null

    val db: SQLiteDatabase get() = database.writableDatabase
    val scope: Scope get() = scopeProvider() ?: error(tr("No hay una sesión activa.", "No active session."))
    val hid: String get() = scope.householdId

    // ───── Transactions ─────
    fun <R> tx(block: () -> R): R {
        val outer = pending.get() == null
        if (outer) pending.set(mutableSetOf())
        val database = db
        database.beginTransaction()
        try {
            val result = block()
            database.setTransactionSuccessful()
            return result
        } finally {
            database.endTransaction()
            if (outer) {
                val touched = pending.get().orEmpty().toSet()
                pending.set(null)
                if (touched.isNotEmpty()) {
                    changes.tryEmit(touched)
                    onCommitted?.invoke(touched)
                }
            }
        }
    }

    fun notifyChanged(tables: Set<String>) { changes.tryEmit(tables) }
    private fun touch(table: String) { pending.get()?.add(table) ?: changes.tryEmit(setOf(table)) }

    // ───── Writes ─────
    fun <T : Any> save(table: Table<T>, e: T, activity: String? = null): T = tx {
        val now = Dates.nowMs()
        val id = table.id(e)
        val values = ContentValues().also { table.write(e, it) }
        val existing = db.rawQuery("SELECT version, created_at FROM ${table.name} WHERE id = ?", arrayOf(id)).use { c ->
            if (c.moveToFirst()) c.getInt(0) to c.getLong(1) else null
        }
        values.put("updated_at", now)
        values.putNull("deleted_at")
        if (existing == null) {
            values.put("created_at", now); values.put("created_by", scope.actorKey); values.put("version", 1)
            db.insertOrThrow(table.name, null, values)
        } else {
            values.put("version", existing.first + 1)
            db.update(table.name, values, "id = ?", arrayOf(id))
        }
        afterWrite(table.name, id, if (existing == null) "CREATE" else "UPDATE", activity ?: defaultSummary(table, e, existing == null))
        e
    }

    fun softDelete(tableName: String, id: String, summary: String? = null) = tx {
        val now = Dates.nowMs()
        val v = ContentValues().apply { put("deleted_at", now); put("updated_at", now) }
        val changed = db.update(tableName, v, "id = ? AND household_id = ? AND deleted_at IS NULL", arrayOf(id, hid))
        if (changed > 0) {
            db.execSQL("UPDATE $tableName SET version = version + 1 WHERE id = ?", arrayOf(id))
            afterWrite(tableName, id, "DELETE", summary ?: tr("Eliminación · ${T.ENTITY_LABELS[tableName] ?: tableName}", "Deleted · ${T.ENTITY_LABELS[tableName] ?: tableName}"))
        }
    }

    /** Free-form activity entry for automations (e.g. "Purchase closed: expense + inventory"). */
    fun logAutomation(entityType: String, entityId: String, summary: String) = tx { log(entityType, entityId, "AUTOMATION", summary) }

    private fun afterWrite(tableName: String, id: String, action: String, summary: String) {
        enqueue(tableName, id)
        log(tableName, id, action, summary)
        touch(tableName)
    }

    private fun log(entityType: String, entityId: String, action: String, summary: String) {
        val now = Dates.nowMs()
        val logId = newId()
        db.insertOrThrow("activity_log", null, ContentValues().apply {
            put("id", logId); put("household_id", hid); put("actor_key", scope.actorKey); put("entity_type", entityType)
            put("entity_id", entityId); put("action", action); put("summary", summary.take(200))
            put("created_by", scope.actorKey); put("created_at", now); put("updated_at", now)
        })
        enqueue("activity_log", logId)
        touch("activity_log")
    }

    private fun enqueue(tableName: String, id: String) {
        if (!scope.cloud) return
        val collection = Schema.SYNCED.firstOrNull { it.first == tableName }?.second ?: return
        val payload = db.rawQuery("SELECT * FROM $tableName WHERE id = ?", arrayOf(id)).use { c ->
            if (c.moveToFirst()) rowToJson(c) else null
        } ?: return
        // Only the latest state of an entity needs to be pushed.
        db.delete("sync_outbox", "household_id = ? AND collection = ? AND entity_id = ?", arrayOf(hid, collection, id))
        db.insertOrThrow("sync_outbox", null, ContentValues().apply {
            put("household_id", hid); put("collection", collection); put("entity_id", id)
            put("payload", payload.toString()); put("created_at", Dates.nowMs())
        })
    }

    private fun <T : Any> defaultSummary(table: Table<T>, e: T, created: Boolean): String {
        val label = T.ENTITY_LABELS[table.name] ?: table.name
        return "${if (created) tr("Alta", "Added") else tr("Edición", "Edited")} · $label: ${table.label(e)}"
    }

    // ───── Reads ─────
    fun <T : Any> get(table: Table<T>, id: String): T? =
        db.rawQuery("SELECT * FROM ${table.name} WHERE id = ? AND household_id = ? AND deleted_at IS NULL", arrayOf(id, hid)).use { c ->
            if (c.moveToFirst()) table.read(c) else null
        }

    fun <T : Any> list(table: Table<T>, where: String? = null, args: List<Any?> = emptyList(), order: String? = null, limit: Int? = null): List<T> {
        val sql = buildString {
            append("SELECT * FROM ${table.name} WHERE household_id = ? AND deleted_at IS NULL")
            if (!where.isNullOrBlank()) append(" AND (").append(where).append(")")
            if (order != null) append(" ORDER BY ").append(order)
            if (limit != null) append(" LIMIT ").append(limit)
        }
        return db.rawQuery(sql, (listOf(hid) + args).map { it?.toString() }.toTypedArray()).use { c ->
            buildList { while (c.moveToNext()) add(table.read(c)) }
        }
    }

    fun longQuery(sql: String, vararg args: Any?): Long =
        db.rawQuery(sql, args.map { it?.toString() }.toTypedArray()).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else 0L }

    fun <R> query(sql: String, args: List<Any?>, read: (Cursor) -> R): List<R> =
        db.rawQuery(sql, args.map { it?.toString() }.toTypedArray()).use { c -> buildList { while (c.moveToNext()) add(read(c)) } }

    /** Re-runs [query] whenever any of [tables] changes. Runs on IO. */
    fun <R> observe(vararg tables: String, query: () -> R): Flow<R> {
        val set = tables.toSet()
        return changes.filter { changed -> changed.any { it in set } }
            .map { }
            .onStart { emit(Unit) }
            .conflate()
            .map { query() }
            .flowOn(Dispatchers.IO)
    }

    companion object {
        fun rowToJson(c: Cursor): JSONObject = JSONObject().apply {
            for (i in 0 until c.columnCount) {
                val name = c.getColumnName(i)
                when (c.getType(i)) {
                    Cursor.FIELD_TYPE_NULL -> put(name, JSONObject.NULL)
                    Cursor.FIELD_TYPE_INTEGER -> put(name, c.getLong(i))
                    Cursor.FIELD_TYPE_FLOAT -> put(name, c.getDouble(i))
                    else -> put(name, c.getString(i))
                }
            }
        }
    }
}
