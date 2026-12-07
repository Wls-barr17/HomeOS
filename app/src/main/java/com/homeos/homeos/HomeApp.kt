package com.homeos.homeos

import android.app.Application
import android.content.Context
import com.homeos.homeos.data.AppearanceRepository
import com.homeos.homeos.data.FirebaseHomeRepository
import com.homeos.homeos.data.HomeDatabase
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.service.*
import com.homeos.homeos.data.sync.DailyWorker
import com.homeos.homeos.data.sync.SyncEngine
import com.homeos.homeos.data.sync.SyncWorker
import com.homeos.homeos.notifications.Notifier
import com.homeos.homeos.notifications.ReminderScheduler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

class HomeApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        // The language must be set before anything formats text (seed data, notifications, first screen).
        com.homeos.homeos.core.I18n.set(LanguagePrefs(this).lang)
        container = AppContainer(this)
        container.start()
    }
}

/** Manual dependency container (no annotation processing needed). */
class AppContainer(
    context: Context,
    databaseName: String = "homeos_local.db",
    sessionPrefs: String = "homeos_session_v2",
    languagePrefs: String = LanguagePrefs.DEFAULT_NAME,
) {
    private val app = context.applicationContext
    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    val database = HomeDatabase(app, databaseName)
    val sessions = SessionManager(app, sessionPrefs)
    val store = Store(database) { sessions.scope() }
    val appearance = AppearanceRepository(app)
    val notifier = Notifier(app)
    private val firebase = FirebaseHomeRepository(app)
    val legacyCloud: FirebaseHomeRepository get() = firebase
    val cloudConfigured: Boolean by lazy { firebase.isConfigured }
    val lastSyncError = MutableStateFlow<String?>(null)
    val dashboardPrefs = DashboardPrefs(app)
    val language = LanguagePrefs(app, languagePrefs)

    val reminders = ReminderService(store)
    val finance = FinanceService(store, reminders) { title, body -> notifier.alert(title, body, "finance") }
    val inventory = InventoryService(store)
    val shopping = ShoppingService(store, inventory, finance)
    val tasks = TaskService(store, reminders)
    val meals = MealService(store, inventory, shopping)
    val home = HomeService(store, reminders, finance)
    val maintenance = MaintenanceService(store, reminders, finance)
    val documents = DocumentService(store, app)
    val calendar = CalendarService(store, home)
    val dashboard = DashboardService(store, finance, inventory, tasks, calendar, maintenance, documents)
    val reports = ReportService(store, finance, tasks)
    val households = HouseholdService(store, sessions)
    val sync = SyncEngine(store, households)
    val auth = AuthService(database, firebase, { cloudConfigured }, sessions, households, sync)
    val reminderScheduler = ReminderScheduler(app) { if (sessions.current != null) reminders else null }

    fun start() {
        store.onCommitted = { touched ->
            if ("reminder" in touched) appScope.launch { runCatching { reminderScheduler.rescheduleAll() } }
            if (sessions.current?.cloud == true && cloudConfigured) SyncWorker.requestSoon(app)
        }
        appScope.launch {
            runCatching { auth.validate() }
            onSessionStarted()
        }
    }

    /** Called after sign-in and at app start with a restored session. */
    fun onSessionStarted() {
        val s = sessions.current ?: return
        households.applyCurrency()
        // Upgrades from 2.1 (Spanish only) and households created in the other language: rename the seed records once.
        runCatching { if (language.dataLangFor(s.householdId) != language.lang) relocalizeData() }
        runCatching {
            if (s.cloud && cloudConfigured) { SyncWorker.schedulePeriodic(app); SyncWorker.requestSoon(app) }
            DailyWorker.schedule(app)
        }
        appScope.launch { runCatching { reminderScheduler.rescheduleAll() } }
    }

    /** Switches the UI language and renames the household's default records (Groceries ⇄ Mercado…). */
    fun setLanguage(lang: com.homeos.homeos.core.Lang) {
        language.lang = lang
        com.homeos.homeos.core.I18n.set(lang)
        notifier.createChannels()
        if (sessions.current != null) relocalizeData()
    }

    private fun relocalizeData() {
        val s = sessions.current ?: return
        Defaults.relocalize(store, households, language.lang)
        language.setDataLang(s.householdId, language.lang)
    }

    fun signOut() {
        reminderScheduler.cancelAll()
        runCatching { SyncWorker.cancelAll(app) }
        auth.signOut()
        com.homeos.homeos.core.Money.setCurrency(null)
    }
}

/** UI language (per device) and the language each household's default records were last named in. */
class LanguagePrefs(context: Context, name: String = DEFAULT_NAME) {
    private val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
    var lang: com.homeos.homeos.core.Lang
        get() = com.homeos.homeos.core.Lang.of(prefs.getString("lang", null))
        set(value) { prefs.edit().putString("lang", value.code).apply() }
    // Households created before 2.2 were seeded in Spanish.
    fun dataLangFor(householdId: String) = com.homeos.homeos.core.Lang.of(prefs.getString("data_$householdId", "es"))
    fun setDataLang(householdId: String, lang: com.homeos.homeos.core.Lang) { prefs.edit().putString("data_$householdId", lang.code).apply() }
    companion object { const val DEFAULT_NAME = "homeos_language" }
}

/** Dashboard customization (hidden cards), stored per device. */
class DashboardPrefs(context: Context) {
    private val prefs = context.getSharedPreferences("homeos_dashboard", Context.MODE_PRIVATE)
    val hidden = MutableStateFlow(prefs.getStringSet("hidden", emptySet()).orEmpty())
    fun toggle(card: String) {
        val next = hidden.value.toMutableSet().apply { if (!add(card)) remove(card) }
        prefs.edit().putStringSet("hidden", next).apply()
        hidden.value = next
    }
}
