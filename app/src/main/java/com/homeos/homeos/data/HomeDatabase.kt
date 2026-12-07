package com.homeos.homeos.data

import com.homeos.homeos.core.tr
import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.homeos.homeos.core.PasswordHasher
import com.homeos.homeos.data.db.Schema
import com.homeos.homeos.domain.FinanceSummary
import com.homeos.homeos.domain.HomeModule
import com.homeos.homeos.domain.HomeRecord
import com.homeos.homeos.domain.HomeRepository
import com.homeos.homeos.domain.HomeUser
import java.util.Locale

/** SQLite database for this single-device edition. All queries are scoped to a user ID. */
class HomeDatabase(
    context: Context,
    databaseName: String = DATABASE_NAME,
) : SQLiteOpenHelper(context, databaseName, null, DATABASE_VERSION), HomeRepository {
    override fun onConfigure(db: SQLiteDatabase) {
        super.onConfigure(db)
        db.setForeignKeyConstraintsEnabled(true)
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("""CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            email TEXT NOT NULL UNIQUE COLLATE NOCASE,
            salt BLOB NOT NULL,
            password_hash BLOB NOT NULL,
            created_at INTEGER NOT NULL
        )""".trimIndent())
        db.execSQL("""CREATE TABLE records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            module TEXT NOT NULL,
            title TEXT NOT NULL,
            details TEXT NOT NULL DEFAULT '',
            amount_minor INTEGER NOT NULL DEFAULT 0,
            kind TEXT NOT NULL DEFAULT 'expense',
            status TEXT NOT NULL DEFAULT 'Pendiente',
            due_date TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
        )""".trimIndent())
        db.execSQL("CREATE INDEX records_by_user_module ON records(user_id, module, updated_at DESC)")
        createV2(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        // Explicit, additive migrations only: user data is never dropped.
        if (oldVersion < 2) createV2(db)
    }

    /** v2 adds typed household tables; legacy `records` rows are migrated per user at sign-in (LegacyMigration). */
    private fun createV2(db: SQLiteDatabase) {
        db.execSQL("ALTER TABLE records ADD COLUMN migrated_entity TEXT")
        Schema.CREATE.forEach { db.execSQL(it.trimIndent()) }
    }

    override fun register(name: String, email: String, password: CharArray): Result<HomeUser> {
        return try {
            val cleanName = name.trim()
            val cleanEmail = email.trim().lowercase(Locale.ROOT)
            require(cleanName.length in 2..80) { tr("Escribe un nombre entre 2 y 80 caracteres.", "Enter a name between 2 and 80 characters.") }
            require(EMAIL_REGEX.matches(cleanEmail)) { tr("Escribe un correo válido.", "Enter a valid email.") }
            require(password.size in 8..128) { tr("La contraseña debe tener al menos 8 caracteres.", "Password must be at least 8 characters.") }

            val credentials = PasswordHasher.create(password)
            val values = ContentValues().apply {
                put("name", cleanName)
                put("email", cleanEmail)
                put("salt", credentials.salt)
                put("password_hash", credentials.hash)
                put("created_at", System.currentTimeMillis())
            }
            val id = writableDatabase.insertOrThrow("users", null, values)
            Result.success(HomeUser(id, cleanName, cleanEmail))
        } catch (_: android.database.sqlite.SQLiteConstraintException) {
            Result.failure(IllegalArgumentException(tr("Ya existe una cuenta con ese correo en este dispositivo.", "An account with that email already exists on this device.")))
        } catch (error: Exception) {
            Result.failure(error)
        } finally {
            password.fill('\u0000')
        }
    }

    override fun signIn(email: String, password: CharArray): Result<HomeUser> {
        val cleanEmail = email.trim().lowercase(Locale.ROOT)
        return try {
            readableDatabase.query(
                "users", arrayOf("id", "name", "email", "salt", "password_hash"),
                "email = ?", arrayOf(cleanEmail), null, null, null, "1",
            ).use { cursor ->
                if (!cursor.moveToFirst()) return Result.failure(IllegalArgumentException(tr("Correo o contraseña incorrectos.", "Incorrect email or password.")))
                val valid = PasswordHasher.verify(password, cursor.getBlob(3), cursor.getBlob(4))
                if (!valid) return Result.failure(IllegalArgumentException(tr("Correo o contraseña incorrectos.", "Incorrect email or password.")))
                Result.success(HomeUser(cursor.getLong(0), cursor.getString(1), cursor.getString(2)))
            }
        } catch (error: Exception) {
            Result.failure(error)
        } finally {
            password.fill('\u0000')
        }
    }

    override fun userById(id: Long): HomeUser? = readableDatabase.query(
        "users", arrayOf("id", "name", "email"), "id = ?", arrayOf(id.toString()), null, null, null, "1",
    ).use { cursor ->
        if (!cursor.moveToFirst()) null else HomeUser(cursor.getLong(0), cursor.getString(1), cursor.getString(2))
    }

    override fun records(userId: Long, module: HomeModule): List<HomeRecord> = readableDatabase.query(
        "records", RECORD_COLUMNS, "user_id = ? AND module = ? AND migrated_entity IS NULL", // migrated rows live in typed tables
        arrayOf(userId.toString(), module.key), null, null, "updated_at DESC, id DESC",
    ).use { cursor -> buildList { while (cursor.moveToNext()) add(cursor.toRecord()) } }

    override fun saveRecord(userId: Long, record: HomeRecord) {
        require(record.title.trim().isNotEmpty()) { tr("Escribe un título.", "Enter a title.") }
        val now = System.currentTimeMillis()
        val values = ContentValues().apply {
            put("user_id", userId)
            put("module", record.module.key)
            put("title", record.title.trim())
            put("details", record.details.trim())
            put("amount_minor", record.amountMinor.coerceAtLeast(0))
            put("kind", record.kind)
            put("status", record.status)
            put("due_date", record.dueDate)
            put("updated_at", now)
            if (record.id == 0L) put("created_at", now)
        }
        if (record.id == 0L) {
            writableDatabase.insertOrThrow("records", null, values)
        } else {
            val changed = writableDatabase.update("records", values, "id = ? AND user_id = ?", arrayOf(record.id.toString(), userId.toString()))
            require(changed == 1) { tr("No se encontró el registro para actualizar.", "Couldn't find the record to update.") }
        }
    }

    override fun deleteRecord(userId: Long, recordId: Long) {
        writableDatabase.delete("records", "id = ? AND user_id = ?", arrayOf(recordId.toString(), userId.toString()))
    }

    override fun financeSummary(userId: Long): FinanceSummary {
        var income = 0L
        var expenses = 0L
        var savings = 0L
        var avoided = 0L
        readableDatabase.query(
            "records", arrayOf("kind", "SUM(amount_minor)"),
            "user_id = ? AND module = ?", arrayOf(userId.toString(), HomeModule.FINANCE.key),
            "kind", null, null,
        ).use { cursor ->
            while (cursor.moveToNext()) {
                when (cursor.getString(0)) {
                    "income" -> income = cursor.getLong(1)
                    "saving" -> savings = cursor.getLong(1)
                    "avoided" -> avoided = cursor.getLong(1)
                    "expense" -> expenses = cursor.getLong(1)
                }
            }
        }
        return FinanceSummary(income, expenses, savings, avoided)
    }

    private fun android.database.Cursor.toRecord() = HomeRecord(
        id = getLong(0),
        module = HomeModule.entries.firstOrNull { it.key == getString(1) } ?: HomeModule.TASKS,
        title = getString(2),
        details = getString(3),
        amountMinor = getLong(4),
        kind = getString(5),
        status = getString(6),
        dueDate = getString(7),
    )

    companion object {
        private const val DATABASE_NAME = "homeos_local.db"
        private const val DATABASE_VERSION = 2
        private val EMAIL_REGEX = Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
        private val RECORD_COLUMNS = arrayOf("id", "module", "title", "details", "amount_minor", "kind", "status", "due_date")
    }
}
