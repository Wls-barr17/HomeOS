package com.homeos.homeos.data.service

import com.homeos.homeos.data.FirebaseHomeRepository
import com.homeos.homeos.data.HomeDatabase
import com.homeos.homeos.data.sync.SyncEngine
import com.homeos.homeos.domain.HomeModule
import com.homeos.homeos.domain.HomeRecord
import com.homeos.homeos.domain.HomeUser
import com.homeos.homeos.domain.Member

/**
 * Local accounts (PBKDF2, v1) when Firebase is not configured; Firebase Auth otherwise.
 * After sign-in the user's household is found (locally, then in the cloud) or created.
 */
class AuthService(
    private val database: HomeDatabase,
    private val cloud: FirebaseHomeRepository,
    private val cloudConfigured: () -> Boolean,
    private val sessions: SessionManager,
    private val households: HouseholdService,
    private val sync: SyncEngine,
) {
    val usesCloud: Boolean get() = cloudConfigured()

    suspend fun signIn(email: String, password: String): Session =
        if (usesCloud) cloudSession(cloud.signIn(email, password.toCharArray()).getOrThrow())
        else localSession(database.signIn(email, password.toCharArray()).getOrThrow())

    suspend fun register(name: String, email: String, password: String): Session =
        if (usesCloud) cloudSession(cloud.register(name, email, password.toCharArray()).getOrThrow())
        else localSession(database.register(name, email, password.toCharArray()).getOrThrow())

    fun resetPassword(email: String) = cloud.sendPasswordReset(email).getOrThrow()

    fun signOut() {
        if (sessions.current?.cloud == true) runCatching { cloud.signOut() }
        sessions.clear()
    }

    /** On start-up: a cloud session whose Firebase user disappeared is closed. */
    fun validate() {
        val s = sessions.current ?: return
        if (s.cloud && (!usesCloud || cloud.currentUser()?.firebaseUid != s.userKey)) sessions.clear()
    }

    /** Identity used by legacy (generic) modules. */
    fun legacyUser(): HomeUser? = sessions.current?.let { s -> HomeUser(s.localUserId ?: 0L, s.name, s.email, s.firebaseUid) }

    private fun localSession(user: HomeUser): Session {
        val key = "local:${user.id}"
        val hid = households.householdFor(key)
        val session = if (hid != null) Session(key, user.name, user.email, hid, false, user.id).also(sessions::set)
        else households.createFor(key, user.name, user.email, cloud = false, localUserId = user.id)
        households.migrateLocal(user.id)
        return session
    }

    private suspend fun cloudSession(user: HomeUser): Session {
        val uid = requireNotNull(user.firebaseUid)
        val local = households.householdFor(uid)
        val session = when {
            local != null -> Session(uid, user.name, user.email, local, true).also(sessions::set)
            else -> {
                val remote = runCatching { sync.findCloudHousehold(uid) }.getOrNull()
                if (remote != null) {
                    households.upsertHousehold(remote.first, remote.second)
                    Session(uid, user.name, user.email, remote.first.id, true).also(sessions::set)
                } else {
                    val s = households.createFor(uid, user.name, user.email, cloud = true, localUserId = null)
                    sync.publishHousehold(households.household()!!, Member(s.householdId, uid, user.name, "OWNER"), user.email)
                    s
                }
            }
        }
        runCatching {
            sync.legacyCloudRecords(uid, HouseholdService.MIGRATABLE)?.let { records ->
                val user = legacyUser()
                records.forEach { r ->
                    if (HouseholdService.isAvoidedExpense(r) && user != null) {
                        cloud.saveRecord(user, HomeRecord(0, HomeModule.AVOIDED, r.title, r.details, r.amountMinor, r.kind, r.status, r.dueDate))
                    } else households.migrate(r)
                }
                sync.markLegacyMigrated(uid)
            }
        }
        runCatching { sync.sync() }
        return session
    }
}
