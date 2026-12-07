package com.homeos.homeos.data.service

import android.content.ContentValues
import android.content.Context
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.newId
import com.homeos.homeos.data.db.Scope
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.data.db.e
import com.homeos.homeos.data.db.l
import com.homeos.homeos.data.db.s
import com.homeos.homeos.data.db.sn
import com.homeos.homeos.domain.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Signed-in identity. userKey = Firebase UID, or "local:<users.id>" in local mode. */
data class Session(
    val userKey: String, val name: String, val email: String, val householdId: String,
    val cloud: Boolean, val localUserId: Long? = null,
) { val firebaseUid: String? get() = if (cloud) userKey else null }

class SessionManager(context: Context, prefsName: String = "homeos_session_v2") {
    private val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
    private val _session = MutableStateFlow(load())
    val session: StateFlow<Session?> = _session.asStateFlow()
    val current: Session? get() = _session.value
    fun scope(): Scope? = current?.let { Scope(it.householdId, it.userKey, it.cloud) }

    fun set(s: Session) {
        prefs.edit().putString("user_key", s.userKey).putString("name", s.name).putString("email", s.email)
            .putString("household_id", s.householdId).putBoolean("cloud", s.cloud).putLong("local_user_id", s.localUserId ?: -1).apply()
        _session.value = s
    }

    fun clear() { prefs.edit().clear().apply(); _session.value = null }

    private fun load(): Session? {
        val key = prefs.getString("user_key", null) ?: return null
        val hid = prefs.getString("household_id", null) ?: return null
        return Session(key, prefs.getString("name", "").orEmpty(), prefs.getString("email", "").orEmpty(), hid,
            prefs.getBoolean("cloud", false), prefs.getLong("local_user_id", -1).takeIf { it >= 0 })
    }
}

/** A legacy v1 record, from SQLite `records` or Firestore `users/{uid}/modules/…`. */
data class LegacyRecord(val module: String, val title: String, val details: String, val amountMinor: Long, val kind: String, val status: String, val dueDate: String, val createdAt: Long)

class HouseholdService(private val store: Store, private val sessions: SessionManager) {
    fun household(): Household? = store.db.rawQuery("SELECT * FROM household WHERE id = ?", arrayOf(store.hid)).use { c ->
        if (c.moveToFirst()) Household(c.s("id"), c.s("name"), c.s("currency"), c.s("timezone"), c.sn("owner_uid")) else null
    }

    fun householdFor(userKey: String): String? = store.db.rawQuery(
        "SELECT m.household_id FROM household_member m JOIN household h ON h.id = m.household_id WHERE m.user_key = ? AND h.deleted_at IS NULL ORDER BY m.joined_at LIMIT 1",
        arrayOf(userKey),
    ).use { if (it.moveToFirst()) it.getString(0) else null }

    /** Inserts a household row coming from the cloud or created locally (not through the outbox). */
    fun upsertHousehold(h: Household, member: Member?) {
        val now = Dates.nowMs()
        val db = store.db
        val v = ContentValues().apply {
            put("id", h.id); put("name", h.name); put("currency", h.currency); put("timezone", h.timezone); put("owner_uid", h.ownerUid)
            put("updated_at", now)
        }
        if (db.update("household", v, "id = ?", arrayOf(h.id)) == 0) {
            v.put("created_at", now); v.put("created_by", member?.userKey); db.insertOrThrow("household", null, v)
        }
        member?.let {
            db.insertWithOnConflict("household_member", null, ContentValues().apply {
                put("household_id", it.householdId); put("user_key", it.userKey); put("display_name", it.displayName)
                put("role", it.role); put("joined_at", now)
            }, android.database.sqlite.SQLiteDatabase.CONFLICT_IGNORE)
        }
    }

    /** Changes how amounts are shown. Stored values are not converted. */
    fun setCurrency(code: String) {
        require(code in com.homeos.homeos.core.Money.SUPPORTED) { "Moneda no soportada." }
        store.tx {
            store.db.execSQL("UPDATE household SET currency = ?, updated_at = ?, version = version + 1 WHERE id = ?", arrayOf<Any>(code, Dates.nowMs(), store.hid))
            store.logAutomation("household", store.hid, "Moneda del hogar: $code")
        }
        applyCurrency()
        store.notifyChanged(setOf("household"))
    }

    /** Points the app-wide money formatter at the current household's currency. */
    fun applyCurrency() = com.homeos.homeos.core.Money.setCurrency(runCatching { household()?.currency }.getOrNull())

    fun rename(name: String) {
        require(name.isNotBlank()) { "Escribe un nombre para el hogar." }
        store.tx {
            store.db.execSQL("UPDATE household SET name = ?, updated_at = ?, version = version + 1 WHERE id = ?", arrayOf<Any>(name.trim(), Dates.nowMs(), store.hid))
            store.logAutomation("household", store.hid, "Hogar renombrado: ${name.trim()}")
        }
        store.notifyChanged(setOf("household"))
    }

    fun members(): List<Member> = store.query("SELECT * FROM household_member WHERE household_id = ?", listOf(store.hid)) {
        Member(it.s("household_id"), it.s("user_key"), it.s("display_name"), it.s("role"))
    }

    fun activity(limit: Int = 200): List<ActivityEntry> = store.query(
        "SELECT * FROM activity_log WHERE household_id = ? AND deleted_at IS NULL ORDER BY created_at DESC LIMIT $limit", listOf(store.hid),
    ) { ActivityEntry(it.s("id"), it.s("entity_type"), it.s("action"), it.s("summary"), it.sn("actor_key"), it.l("created_at")) }

    /** Default accounts, categories, locations and a first shopping list. Requires an active session. */
    fun seed() = store.tx {
        if (store.list(T.category).isNotEmpty()) return@tx
        val hid = store.hid
        listOf("Efectivo" to AccountType.CASH, "Ahorros" to AccountType.SAVINGS).forEach { (n, t) -> store.save(T.account, Account(householdId = hid, name = n, type = t)) }
        DEFAULT_EXPENSE.forEach { (n, c) -> store.save(T.category, Category(householdId = hid, name = n, kind = CategoryKind.EXPENSE, color = c, isDefault = true)) }
        DEFAULT_INCOME.forEach { (n, c) -> store.save(T.category, Category(householdId = hid, name = n, kind = CategoryKind.INCOME, color = c, isDefault = true)) }
        DEFAULT_LOCATIONS.forEachIndexed { i, n -> store.save(T.location, StorageLocation(householdId = hid, name = n, sortOrder = i)) }
        store.save(T.list, ShoppingList(householdId = hid, name = "Mercado"))
    }

    /** Creates a household for a new user and makes it the active session. */
    fun createFor(userKey: String, name: String, email: String, cloud: Boolean, localUserId: Long?): Session {
        val h = Household(name = "Hogar de ${name.substringBefore(' ')}", ownerUid = if (cloud) userKey else null)
        upsertHousehold(h, Member(h.id, userKey, name, "OWNER"))
        val s = Session(userKey, name, email, h.id, cloud, localUserId)
        sessions.set(s)
        seed()
        return s
    }

    // ───── Legacy v1 → v2 migration (DATABASE.md §6) ─────

    fun localLegacyRecords(localUserId: Long): List<Pair<Long, LegacyRecord>> = store.query(
        "SELECT * FROM records WHERE user_id = ? AND migrated_entity IS NULL AND module IN (${MIGRATABLE.joinToString { "'$it'" }})",
        listOf(localUserId),
    ) { c -> c.l("id") to LegacyRecord(c.s("module"), c.s("title"), c.s("details"), c.l("amount_minor"), c.s("kind"), c.s("status"), c.s("due_date"), c.l("created_at")) }

    fun migrateLocal(localUserId: Long): Int = store.tx {
        val rows = localLegacyRecords(localUserId)
        rows.forEach { (rowId, r) ->
            if (isAvoidedExpense(r)) {
                // v1 stored avoided expenses inside "finance"; they now live in the generic "Gastos evitados" module.
                store.db.execSQL("UPDATE records SET module = ? WHERE id = ?", arrayOf<Any>(HomeModule.AVOIDED.key, rowId))
                return@forEach
            }
            val tag = migrate(r) ?: return@forEach
            store.db.execSQL("UPDATE records SET migrated_entity = ? WHERE id = ?", arrayOf<Any>(tag, rowId))
        }
        if (rows.isNotEmpty()) store.logAutomation("household", store.hid, "${rows.size} registros anteriores migrados a los nuevos módulos")
        rows.size
    }

    /** Maps one legacy record into typed tables. Returns "table:id" or null when it stays generic. */
    fun migrate(r: LegacyRecord): String? = store.tx {
        val hid = store.hid
        val date = Dates.parseInput(r.dueDate)
        val fallbackDate = date ?: Dates.dateOf(r.createdAt)
        val notes = r.details.takeIf { it.isNotBlank() }
        fun account(type: AccountType) = store.list(T.account, "archived = 0").let { all -> all.firstOrNull { it.type == type } ?: all.first() }
        fun category(name: String, kind: CategoryKind) = store.list(T.category, "name = ? COLLATE NOCASE AND kind = ?", listOf(name, kind.name)).firstOrNull()
            ?: store.save(T.category, Category(householdId = hid, name = name, kind = kind))
        when (r.module) {
            "finance", "payments" -> {
                if (r.amountMinor <= 0 || r.kind == "avoided") return@tx null
                val txn = when (if (r.module == "payments") "expense" else r.kind) {
                    "income" -> Txn(householdId = hid, type = TxnType.INCOME, amountMinor = r.amountMinor, accountId = account(AccountType.CASH).id,
                        categoryId = category("Otros ingresos", CategoryKind.INCOME).id, occurredOn = fallbackDate.toString(), description = r.title)
                    "saving" -> Txn(householdId = hid, type = TxnType.TRANSFER, amountMinor = r.amountMinor, accountId = account(AccountType.CASH).id,
                        toAccountId = account(AccountType.SAVINGS).id, occurredOn = fallbackDate.toString(), description = r.title)
                    else -> Txn(householdId = hid, type = TxnType.EXPENSE, amountMinor = r.amountMinor, accountId = account(AccountType.CASH).id,
                        categoryId = category("Otros", CategoryKind.EXPENSE).id, occurredOn = fallbackDate.toString(), description = r.title)
                }
                "fin_transaction:" + store.save(T.txn, txn).id
            }
            "subscriptions" -> "bill:" + store.save(T.bill, Bill(householdId = hid, name = r.title, payee = notes,
                categoryId = category("Suscripciones", CategoryKind.EXPENSE).id, expectedAmountMinor = r.amountMinor.takeIf { it > 0 },
                recurrenceRule = "FREQ=MONTHLY;BYMONTHDAY=${fallbackDate.dayOfMonth}", nextDueOn = (date ?: Dates.today()).toString(),
                active = r.status != "Pausado" && r.status != "Completado")).id
            "budgets" -> {
                if (r.amountMinor <= 0) return@tx null
                val cat = category(r.title, CategoryKind.EXPENSE)
                "budget:" + store.save(T.budget, Budget(householdId = hid, month = Dates.month(), categoryId = cat.id, limitMinor = r.amountMinor)).id
            }
            "groceries", "home_shopping" -> {
                val listName = if (r.module == "groceries") "Mercado" else "Compras del hogar"
                val list = store.list(T.list, "name = ? AND status = 'ACTIVE'", listOf(listName)).firstOrNull()
                    ?: store.save(T.list, ShoppingList(householdId = hid, name = listName))
                val product = store.list(T.product, "name = ? COLLATE NOCASE", listOf(r.title.trim())).firstOrNull()
                    ?: store.save(T.product, Product(householdId = hid, name = r.title.trim()))
                val status = when (r.status) { "Comprado" -> ItemStatus.PURCHASED; "Descartado" -> ItemStatus.SKIPPED; else -> ItemStatus.PENDING }
                "shopping_item:" + store.save(T.item, ShoppingItem(householdId = hid, listId = list.id, productId = product.id, name = product.name,
                    estimatedPriceMinor = r.amountMinor.takeIf { it > 0 }, status = status, purchasedAt = if (status == ItemStatus.PURCHASED) r.createdAt else null)).id
            }
            "inventory", "pantry" -> {
                val product = store.list(T.product, "name = ? COLLATE NOCASE", listOf(r.title.trim())).firstOrNull()
                    ?: store.save(T.product, Product(householdId = hid, name = r.title.trim(), category = notes?.take(40)))
                val loc = store.list(T.location, "name = ?", listOf(if (r.module == "pantry") "Despensa" else "Lavandería")).firstOrNull()
                "inventory_item:" + store.save(T.inventory, InventoryItem(householdId = hid, productId = product.id, locationId = loc?.id,
                    quantityMilli = 1000, unit = "un", expiresOn = if (r.module == "pantry") date?.toString() else null)).id
            }
            "tasks" -> "task:" + store.save(T.task, HomeTask(householdId = hid, title = r.title, description = notes, dueOn = date?.toString(),
                status = when (r.status) { "Completado" -> TaskStatus.DONE; "En progreso" -> TaskStatus.IN_PROGRESS; else -> TaskStatus.TODO },
                completedAt = if (r.status == "Completado") r.createdAt else null)).id
            "reminders" -> "reminder:" + store.save(T.reminder, Reminder(householdId = hid, title = r.title, body = notes,
                remindAt = Dates.toMs(date ?: Dates.today()), active = date != null && !date.isBefore(Dates.today()) && r.status != "Completado")).id
            else -> null
        }
    }

    companion object {
        fun isAvoidedExpense(r: LegacyRecord) = r.module == "finance" && r.kind == "avoided"
        val MIGRATABLE = listOf("finance", "payments", "subscriptions", "budgets", "groceries", "home_shopping", "inventory", "pantry", "tasks", "reminders")
        val DEFAULT_EXPENSE = listOf(
            "Mercado" to "green", "Servicios públicos" to "blue", "Arriendo/Administración" to "purple", "Transporte" to "orange",
            "Salud" to "red", "Aseo y hogar" to "teal", "Mantenimiento" to "brown", "Entretenimiento" to "pink",
            "Suscripciones" to "indigo", "Educación" to "cyan", "Otros" to "gray",
        )
        val DEFAULT_INCOME = listOf("Salario" to "green", "Otros ingresos" to "teal")
        val DEFAULT_LOCATIONS = listOf("Nevera", "Congelador", "Despensa", "Baño", "Lavandería")
    }
}
