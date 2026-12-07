package com.homeos.homeos.data

import android.content.Context
import com.google.android.gms.tasks.Tasks
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseNetworkException
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseAuthInvalidCredentialsException
import com.google.firebase.auth.FirebaseAuthInvalidUserException
import com.google.firebase.auth.FirebaseAuthUserCollisionException
import com.google.firebase.auth.FirebaseAuthWeakPasswordException
import com.google.firebase.auth.UserProfileChangeRequest
import com.google.firebase.firestore.FirebaseFirestore
import com.homeos.homeos.domain.FinanceSummary
import com.homeos.homeos.domain.HomeModule
import com.homeos.homeos.domain.HomeRecord
import com.homeos.homeos.domain.HomeUser
import java.util.Locale
import java.util.concurrent.ExecutionException

/** Firebase Authentication + owner-scoped Firestore. All methods run on HomeController's worker. */
class FirebaseHomeRepository(context: Context) {
    private val appContext = context.applicationContext

    val isConfigured: Boolean
        get() = runCatching {
            appContext.resources.getIdentifier("google_app_id", "string", appContext.packageName) != 0 &&
                FirebaseApp.initializeApp(appContext) != null
        }.getOrDefault(false)

    private val auth by lazy { FirebaseAuth.getInstance() }
    private val firestore by lazy { FirebaseFirestore.getInstance() }

    fun currentUser(): HomeUser? = auth.currentUser?.let { user ->
        HomeUser(0L, user.displayName?.takeIf(String::isNotBlank) ?: user.email.orEmpty().substringBefore('@'), user.email.orEmpty(), user.uid)
    }

    fun signIn(email: String, password: CharArray): Result<HomeUser> = try {
        require(EMAIL_REGEX.matches(email.trim())) { "Escribe un correo válido." }
        require(password.size >= MIN_PASSWORD_LENGTH) { "La contraseña debe tener al menos 8 caracteres." }
        val user = Tasks.await(auth.signInWithEmailAndPassword(email.trim(), String(password))).user
            ?: error("No se pudo confirmar la sesión.")
        Result.success(user.toHomeUser())
    } catch (error: Exception) {
        Result.failure(userMessage(error))
    } finally {
        password.fill('\u0000')
    }

    fun register(name: String, email: String, password: CharArray): Result<HomeUser> = try {
        val cleanName = name.trim()
        val cleanEmail = email.trim().lowercase(Locale.ROOT)
        require(cleanName.length in 2..80) { "Escribe un nombre entre 2 y 80 caracteres." }
        require(EMAIL_REGEX.matches(cleanEmail)) { "Escribe un correo válido." }
        require(password.size in MIN_PASSWORD_LENGTH..128) { "La contraseña debe tener entre 8 y 128 caracteres." }

        val user = Tasks.await(auth.createUserWithEmailAndPassword(cleanEmail, String(password))).user
            ?: error("No se pudo crear la cuenta.")
        try {
            val profile = UserProfileChangeRequest.Builder().setDisplayName(cleanName).build()
            Tasks.await(user.updateProfile(profile))
            Tasks.await(firestore.collection(USERS).document(user.uid).set(mapOf(
                "displayName" to cleanName,
                "email" to cleanEmail,
                "createdAt" to System.currentTimeMillis(),
            )))
            Result.success(user.toHomeUser().copy(name = cleanName))
        } catch (error: Exception) {
            // Avoid leaving an account that appears registered when its cloud profile could not be created.
            runCatching { Tasks.await(user.delete()) }
            throw error
        }
    } catch (error: Exception) {
        Result.failure(userMessage(error))
    } finally {
        password.fill('\u0000')
    }

    fun signOut() = auth.signOut()

    fun sendPasswordReset(email: String): Result<Unit> = try {
        val cleanEmail = email.trim()
        require(EMAIL_REGEX.matches(cleanEmail)) { "Escribe primero el correo de tu cuenta." }
        Tasks.await(auth.sendPasswordResetEmail(cleanEmail))
        Result.success(Unit)
    } catch (error: Exception) {
        Result.failure(userMessage(error))
    }

    fun records(user: HomeUser, module: HomeModule): List<HomeRecord> {
        val uid = requireNotNull(user.firebaseUid)
        val snapshot = Tasks.await(firestore.collection(USERS).document(uid)
            .collection(MODULES).document(module.key).collection(RECORDS)
            .orderBy("updatedAt", com.google.firebase.firestore.Query.Direction.DESCENDING).get())
        return snapshot.documents.mapNotNull { document ->
            val id = document.id.toLongOrNull() ?: return@mapNotNull null
            HomeRecord(
                id = id,
                module = module,
                title = document.getString("title").orEmpty(),
                details = document.getString("details").orEmpty(),
                amountMinor = document.getLong("amountMinor") ?: 0,
                kind = document.getString("kind") ?: "expense",
                status = document.getString("status") ?: "Pendiente",
                dueDate = document.getString("dueDate").orEmpty(),
            )
        }
    }

    fun saveRecord(user: HomeUser, record: HomeRecord) {
        val uid = requireNotNull(user.firebaseUid)
        require(record.title.isNotBlank()) { "Escribe un título." }
        val data = mapOf(
            "module" to record.module.key,
            "title" to record.title.trim(),
            "details" to record.details.trim(),
            "amountMinor" to record.amountMinor.coerceAtLeast(0),
            "kind" to record.kind,
            "status" to record.status,
            "dueDate" to record.dueDate,
            "updatedAt" to System.currentTimeMillis(),
        )
        val collection = firestore.collection(USERS).document(uid)
            .collection(MODULES).document(record.module.key).collection(RECORDS)
        val id = if (record.id == 0L) generateRecordId() else record.id
        Tasks.await(collection.document(id.toString()).set(data))
    }

    fun deleteRecord(user: HomeUser, module: HomeModule, recordId: Long) {
        val uid = requireNotNull(user.firebaseUid)
        Tasks.await(firestore.collection(USERS).document(uid)
            .collection(MODULES).document(module.key).collection(RECORDS)
            .document(recordId.toString()).delete())
    }

    fun financeSummary(user: HomeUser): FinanceSummary {
        val uid = requireNotNull(user.firebaseUid)
        val snapshot = Tasks.await(firestore.collection(USERS).document(uid)
            .collection(MODULES).document(HomeModule.FINANCE.key).collection(RECORDS).get())
        var income = 0L
        var expenses = 0L
        var savings = 0L
        var avoided = 0L
        snapshot.documents.forEach { row ->
            val amount = row.getLong("amountMinor") ?: 0L
            when (row.getString("kind")) {
                "income" -> income += amount
                "saving" -> savings += amount
                "avoided" -> avoided += amount
                "expense" -> expenses += amount
            }
        }
        return FinanceSummary(income, expenses, savings, avoided)
    }

    private fun com.google.firebase.auth.FirebaseUser.toHomeUser() = HomeUser(
        id = 0L, // Firebase users are identified by firebaseUid, never by a hash of it.
        name = displayName?.takeIf(String::isNotBlank) ?: email.orEmpty().substringBefore('@'),
        email = email.orEmpty(),
        firebaseUid = uid,
    )

    private fun userMessage(error: Exception): IllegalStateException {
        val cause = (error as? ExecutionException)?.cause ?: error.cause ?: error
        val message = when (cause) {
            is FirebaseAuthUserCollisionException -> "Ya existe una cuenta con ese correo."
            is FirebaseAuthWeakPasswordException -> "La contraseña debe tener al menos 8 caracteres."
            is FirebaseAuthInvalidCredentialsException, is FirebaseAuthInvalidUserException -> "Correo o contraseña incorrectos."
            is FirebaseNetworkException -> "No hay conexión. Comprueba tu internet e inténtalo de nuevo."
            else -> "No se pudo completar la operación. Comprueba la conexión y la configuración de HOMEOS."
        }
        return IllegalStateException(message, cause)
    }

    private fun generateRecordId(): Long = System.currentTimeMillis() * 10_000L + (System.nanoTime() % 10_000L)

    private companion object {
        const val USERS = "users"
        const val MODULES = "modules"
        const val RECORDS = "records"
        const val MIN_PASSWORD_LENGTH = 8
        val EMAIL_REGEX = Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
    }
}
