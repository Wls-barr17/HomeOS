package com.homeos.homeos.data.sync

import com.homeos.homeos.core.tr
import android.content.ContentValues
import com.google.firebase.Timestamp
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Query
import com.homeos.homeos.data.db.Schema
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.service.HouseholdService
import com.homeos.homeos.domain.Household
import com.homeos.homeos.domain.Member
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.tasks.await
import org.json.JSONObject
import java.util.Date

data class SyncResult(val pushed: Int, val pulled: Int)

/**
 * SQLite ↔ Firestore. Push: outbox → WriteBatch (latest state per entity, server timestamp).
 * Pull: per collection, documents with server_updated_at > cursor (with a small overlap),
 * applied with update-then-insert (never REPLACE, which would cascade-delete children).
 * Rows with pending local changes are not overwritten; the next push wins (last write wins).
 */
class SyncEngine(private val store: Store, private val households: HouseholdService) {
    private val mutex = Mutex()
    private val firestore by lazy { FirebaseFirestore.getInstance() }
    private val columnsCache = mutableMapOf<String, Set<String>>()

    suspend fun sync(): SyncResult = mutex.withLock {
        val pushed = push()
        pushHouseholdMeta()
        val pulled = pull()
        store.notifyChanged(setOf("sync_outbox"))
        SyncResult(pushed, pulled)
    }

    private fun householdDoc() = firestore.collection("households").document(store.hid)

    // ───── Push ─────
    private suspend fun push(): Int {
        var total = 0
        while (true) {
            val rows = store.query("SELECT id, collection, entity_id, payload FROM sync_outbox WHERE household_id = ? ORDER BY id LIMIT 400", listOf(store.hid)) {
                Triple(it.getLong(0), it.getString(1), it.getString(2) to it.getString(3))
            }
            if (rows.isEmpty()) return total
            val batch = firestore.batch()
            rows.forEach { (_, collection, entity) ->
                val data = jsonToMap(JSONObject(entity.second)).toMutableMap()
                data["server_updated_at"] = FieldValue.serverTimestamp()
                batch.set(householdDoc().collection(collection).document(entity.first), data)
            }
            try {
                batch.commit().await()
            } catch (e: Exception) {
                val ids = rows.joinToString(",") { it.first.toString() }
                store.db.execSQL("UPDATE sync_outbox SET attempts = attempts + 1, last_error = ? WHERE id IN ($ids)", arrayOf(e.message?.take(300)))
                throw e
            }
            store.db.execSQL("DELETE FROM sync_outbox WHERE id IN (${rows.joinToString(",") { it.first.toString() }})")
            total += rows.size
        }
    }

    // ───── Pull ─────
    private suspend fun pull(): Int {
        // Household and members first.
        val hDoc = householdDoc().get().await()
        if (hDoc.exists()) {
            val members = householdDoc().collection("members").get().await().documents
            households.upsertHousehold(
                Household(store.hid, hDoc.getString("name") ?: tr("Hogar", "Home"), hDoc.getString("currency") ?: "COP", hDoc.getString("timezone") ?: "America/Bogota", hDoc.getString("owner_uid")),
                null,
            )
            members.forEach { m -> households.upsertHousehold(households.household()!!, Member(store.hid, m.id, m.getString("display_name") ?: tr("Miembro", "Member"), m.getString("role") ?: "MEMBER")) }
            // The cloud copy is now the local one: nothing pending for the household metadata.
            store.db.execSQL("UPDATE household SET server_updated_at = updated_at WHERE id = ?", arrayOf<Any>(store.hid))
            households.applyCurrency()
        }

        val fetched = mutableListOf<Triple<String, String, Map<String, Any?>>>()   // table, collection, data
        val cursors = mutableMapOf<String, Long>()
        for ((table, collection) in Schema.SYNCED) {
            val cursor = store.longQuery("SELECT cursor_ms FROM sync_state WHERE household_id = ? AND collection = ?", store.hid, collection)
            var since = Timestamp(Date((cursor - OVERLAP_MS).coerceAtLeast(0)))
            var max = cursor
            while (true) {
                val page = householdDoc().collection(collection).whereGreaterThan("server_updated_at", since)
                    .orderBy("server_updated_at", Query.Direction.ASCENDING).limit(PAGE.toLong()).get().await()
                page.documents.forEach { d ->
                    val data = d.data ?: return@forEach
                    fetched += Triple(table, collection, data)
                    (data["server_updated_at"] as? Timestamp)?.toDate()?.time?.let { if (it > max) max = it }
                }
                if (page.size() < PAGE) break
                since = page.documents.last().getTimestamp("server_updated_at") ?: break
            }
            cursors[collection] = max
        }

        var applied = 0
        val touched = mutableSetOf<String>()
        val db = store.db
        db.beginTransaction()
        try {
            // Parents may arrive after children across collections; check FKs at commit time.
            db.execSQL("PRAGMA defer_foreign_keys = ON")
            fetched.forEach { (table, collection, data) ->
                if (apply(table, collection, data)) { applied++; touched += table }
            }
            cursors.forEach { (collection, ms) ->
                db.execSQL("INSERT INTO sync_state(household_id, collection, cursor_ms) VALUES(?,?,?) ON CONFLICT(household_id, collection) DO UPDATE SET cursor_ms = excluded.cursor_ms",
                    arrayOf<Any>(store.hid, collection, ms))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        if (touched.isNotEmpty()) store.notifyChanged(touched + "household")
        return applied
    }

    private fun apply(table: String, collection: String, data: Map<String, Any?>): Boolean {
        val id = data["id"] as? String ?: return false
        if (data["household_id"] != store.hid) return false
        val pending = store.longQuery("SELECT COUNT(*) FROM sync_outbox WHERE household_id = ? AND collection = ? AND entity_id = ?", store.hid, collection, id) > 0
        if (pending) return false
        val remoteTs = (data["server_updated_at"] as? Timestamp)?.toDate()?.time ?: return false
        val localTs = store.query("SELECT server_updated_at FROM $table WHERE id = ?", listOf(id)) { if (it.isNull(0)) -1L else it.getLong(0) }.firstOrNull()
        if (localTs != null && localTs >= remoteTs) return false

        val cols = columns(table)
        val v = ContentValues()
        data.forEach { (k, value) ->
            if (k !in cols || k == "server_updated_at") return@forEach
            when (value) {
                null -> v.putNull(k)
                is String -> v.put(k, value)
                is Long -> v.put(k, value)
                is Int -> v.put(k, value)
                is Double -> v.put(k, value)
                is Boolean -> v.put(k, if (value) 1 else 0)
                else -> v.put(k, value.toString())
            }
        }
        v.put("server_updated_at", remoteTs)
        val db = store.db
        if (localTs == null) db.insertOrThrow(table, null, v) else db.update(table, v, "id = ?", arrayOf(id))
        return true
    }

    private fun columns(table: String): Set<String> = columnsCache.getOrPut(table) {
        store.query("PRAGMA table_info($table)", emptyList()) { it.getString(1) }.toSet()
    }

    /** Writes the household, its owner membership and the user's profile pointer in one batch. */
    suspend fun publishHousehold(h: Household, owner: Member, email: String) {
        val doc = firestore.collection("households").document(h.id)
        val batch = firestore.batch()
        batch.set(doc, mapOf("id" to h.id, "name" to h.name, "currency" to h.currency, "timezone" to h.timezone, "owner_uid" to owner.userKey,
            "created_at" to System.currentTimeMillis()))
        batch.set(doc.collection("members").document(owner.userKey), mapOf("role" to owner.role, "display_name" to owner.displayName, "joined_at" to System.currentTimeMillis()))
        batch.set(firestore.collection("users").document(owner.userKey), mapOf("displayName" to owner.displayName, "email" to email,
            "default_household_id" to h.id), com.google.firebase.firestore.SetOptions.merge())
        batch.commit().await()
    }

    /** Looks up the user's household in the cloud (new device / reinstall). */
    suspend fun findCloudHousehold(uid: String): Pair<Household, Member>? {
        val user = firestore.collection("users").document(uid).get().await()
        val hid = user.getString("default_household_id") ?: return null
        val h = firestore.collection("households").document(hid).get().await()
        if (!h.exists()) return null
        val m = firestore.collection("households").document(hid).collection("members").document(uid).get().await()
        return Household(hid, h.getString("name") ?: tr("Hogar", "Home"), h.getString("currency") ?: "COP", h.getString("timezone") ?: "America/Bogota", h.getString("owner_uid")) to
            Member(hid, uid, m.getString("display_name") ?: (user.getString("displayName") ?: tr("Yo", "Me")), m.getString("role") ?: "MEMBER")
    }

    /**
     * Household name/currency are not in the outbox: push them when edited locally since the last sync,
     * so the pull that follows does not overwrite an offline change.
     */
    private suspend fun pushHouseholdMeta() {
        val row = store.query("SELECT name, currency, updated_at, COALESCE(server_updated_at, 0) FROM household WHERE id = ?", listOf(store.hid)) {
            Triple(it.getString(0), it.getString(1), it.getLong(2) > it.getLong(3))
        }.firstOrNull() ?: return
        if (!row.third) return
        if (!householdDoc().get().await().exists()) return
        householdDoc().update(mapOf("name" to row.first, "currency" to row.second)).await()
        store.db.execSQL("UPDATE household SET server_updated_at = updated_at WHERE id = ?", arrayOf<Any>(store.hid))
    }

    suspend fun pushCurrency(code: String) {
        householdDoc().update(mapOf("currency" to code)).await()
    }

    suspend fun pushHouseholdName(name: String) {
        householdDoc().update(mapOf("name" to name)).await()
    }

    /** Legacy v1 cloud records (users/{uid}/modules/{module}/records), migrated once per account. */
    suspend fun legacyCloudRecords(uid: String, modules: List<String>): List<com.homeos.homeos.data.service.LegacyRecord>? {
        val user = firestore.collection("users").document(uid).get().await()
        if (user.contains("legacy_migrated_at")) return null
        return modules.flatMap { module ->
            firestore.collection("users").document(uid).collection("modules").document(module).collection("records").get().await().documents.map { d ->
                com.homeos.homeos.data.service.LegacyRecord(module, d.getString("title").orEmpty(), d.getString("details").orEmpty(), d.getLong("amountMinor") ?: 0,
                    d.getString("kind") ?: "expense", d.getString("status") ?: "Pendiente", d.getString("dueDate").orEmpty(), d.getLong("updatedAt") ?: System.currentTimeMillis())
            }
        }
    }

    suspend fun markLegacyMigrated(uid: String) {
        firestore.collection("users").document(uid).set(mapOf("legacy_migrated_at" to System.currentTimeMillis()), com.google.firebase.firestore.SetOptions.merge()).await()
    }

    fun pendingCount(): Long = store.longQuery("SELECT COUNT(*) FROM sync_outbox WHERE household_id = ?", store.hid)
    fun lastError(): String? = store.query("SELECT last_error FROM sync_outbox WHERE household_id = ? AND last_error IS NOT NULL ORDER BY id DESC LIMIT 1", listOf(store.hid)) { it.getString(0) }.firstOrNull()

    companion object {
        private const val OVERLAP_MS = 5_000L
        private const val PAGE = 300

        fun jsonToMap(o: JSONObject): Map<String, Any?> = o.keys().asSequence().associateWith { k ->
            when (val v = o.get(k)) {
                JSONObject.NULL -> null
                is Int -> v.toLong()
                else -> v
            }
        }
    }
}
