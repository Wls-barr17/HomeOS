package com.homeos.homeos.presentation

import com.homeos.homeos.core.tr
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.homeos.homeos.AppContainer
import com.homeos.homeos.domain.HomeModule
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Destinations. Top-level modules appear in the bottom bar or in "More". */
sealed interface Route {
    enum class Top(
        private val esTitle: String, private val enTitle: String, val icon: ImageVector,
        private val esDescription: String, private val enDescription: String,
    ) : Route {
        DASHBOARD("Inicio", "Home", Icons.Filled.Home, "Resumen del hogar", "Household overview"),
        FINANCE("Finanzas", "Finance", Icons.Filled.AccountBalanceWallet, "Movimientos, presupuestos, facturas", "Transactions, budgets, bills"),
        SHOPPING("Compras", "Shopping", Icons.Filled.ShoppingCart, "Listas de mercado", "Grocery lists"),
        TASKS("Tareas", "Tasks", Icons.Filled.TaskAlt, "Pendientes y rutinas", "To-dos and routines"),
        MORE("Más", "More", Icons.Filled.Apps, "Todos los módulos", "All modules"),
        INVENTORY("Inventario", "Inventory", Icons.Filled.Inventory2, "Existencias, vencimientos y alertas", "Stock, expiry dates and alerts"),
        MEALS("Comidas", "Meals", Icons.Filled.Restaurant, "Plan semanal y recetas", "Weekly plan and recipes"),
        CALENDAR("Calendario", "Calendar", Icons.Filled.CalendarMonth, "Todo lo programado", "Everything scheduled"),
        REMINDERS("Recordatorios", "Reminders", Icons.Filled.NotificationsActive, "Avisos y rutinas", "Alerts and routines"),
        LAUNDRY("Lavandería", "Laundry", Icons.Filled.LocalLaundryService, "Lavadas y ciclos", "Loads and cycles"),
        WASTE("Residuos", "Waste", Icons.Filled.Delete, "Horarios de recolección", "Collection schedules"),
        MAINTENANCE("Mantenimiento", "Maintenance", Icons.Filled.Build, "Activos, reparaciones y preventivo", "Assets, repairs and preventive care"),
        DOCUMENTS("Documentos", "Documents", Icons.Filled.Description, "Facturas, garantías y contratos", "Invoices, warranties and contracts"),
        REPORTS("Reportes", "Reports", Icons.Filled.Assessment, "Resumen mensual", "Monthly summary"),
        ACTIVITY("Historial", "History", Icons.Filled.History, "Actividad del hogar", "Household activity"),
        SETTINGS("Ajustes", "Settings", Icons.Filled.Settings, "Hogar, apariencia y sincronización", "Household, appearance and sync"),
        ;

        val title: String get() = tr(esTitle, enTitle)
        val description: String get() = tr(esDescription, enDescription)
    }
    data class ShoppingList(val id: String) : Route
    data class Recipe(val id: String) : Route
    data class Legacy(val module: HomeModule) : Route

    companion object {
        val BOTTOM = listOf(Top.DASHBOARD, Top.FINANCE, Top.SHOPPING, Top.TASKS, Top.MORE)
        fun fromTarget(target: String?): Route? = when (target) {
            "finance" -> Top.FINANCE; "inventory" -> Top.INVENTORY; "tasks" -> Top.TASKS; "reports" -> Top.REPORTS
            "maintenance" -> Top.MAINTENANCE; "documents" -> Top.DOCUMENTS; "waste" -> Top.WASTE; "laundry" -> Top.LAUNDRY
            "reminders" -> Top.REMINDERS; "shopping" -> Top.SHOPPING; else -> null
        }
    }
}

class HomeViewModel(val c: AppContainer) : ViewModel() {
    val session = c.sessions.session
    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages = _messages.asSharedFlow()
    var working by mutableStateOf(false)
        private set

    // ───── Navigation ─────
    val stack = mutableStateListOf<Route>(Route.Top.DASHBOARD)
    val current: Route get() = stack.last()
    val canGoBack: Boolean get() = stack.size > 1
    fun go(r: Route) { if (current != r) stack.add(r) }
    fun tab(r: Route.Top) { stack.clear(); stack.add(Route.Top.DASHBOARD); if (r != Route.Top.DASHBOARD) stack.add(r) }
    fun back() { if (stack.size > 1) stack.removeAt(stack.lastIndex) }
    val backAction: (() -> Unit)? get() = if (canGoBack) ::back else null

    fun say(text: String) { _messages.tryEmit(text) }

    /** Observes the database; errors become messages instead of crashes. */
    fun <R> observe(vararg tables: String, query: () -> R): Flow<R> =
        c.store.observe(*tables) { query() }.catch { e -> say(e.message ?: tr("No se pudieron cargar los datos.", "Couldn't load the data.")) }

    /** Runs a write off the main thread; [done] runs on the main thread after success. */
    fun run(success: String? = null, done: (() -> Unit)? = null, block: suspend () -> Unit) {
        viewModelScope.launch {
            working = true
            try {
                withContext(Dispatchers.IO) { block() }
                success?.let(::say)
                done?.invoke()
            } catch (e: Exception) {
                say(friendly(e))
            } finally { working = false }
        }
    }

    fun <R> load(block: () -> R, onResult: (R) -> Unit) {
        viewModelScope.launch {
            try { onResult(withContext(Dispatchers.IO) { block() }) } catch (e: Exception) { say(friendly(e)) }
        }
    }

    // ───── Auth ─────
    var authError by mutableStateOf<String?>(null)

    fun signIn(email: String, password: String) = auth { c.auth.signIn(email, password) }
    fun register(name: String, email: String, password: String) = auth { c.auth.register(name, email, password) }
    fun resetPassword(email: String) = run(tr("Si la dirección está registrada, recibirás instrucciones para restablecer la contraseña.", "If that address is registered, you'll receive instructions to reset your password.")) { c.auth.resetPassword(email) }

    private fun auth(block: suspend () -> Unit) {
        authError = null
        viewModelScope.launch {
            working = true
            try {
                withContext(Dispatchers.IO) { block() }
                stack.clear(); stack.add(Route.Top.DASHBOARD)
                c.onSessionStarted()
            } catch (e: Exception) { authError = friendly(e) } finally { working = false }
        }
    }

    fun signOut() {
        c.signOut()
        stack.clear(); stack.add(Route.Top.DASHBOARD)
    }

    fun syncNow() = run(tr("Sincronización completada.", "Sync complete.")) { c.sync.sync(); c.reminderScheduler.rescheduleAll() }

    private fun friendly(e: Throwable): String {
        val msg = e.message
        return when {
            e is IllegalArgumentException || e is IllegalStateException -> msg ?: tr("No se pudo completar la operación.", "Couldn't complete the operation.")
            msg?.contains("PERMISSION_DENIED") == true -> tr("Firebase rechazó la operación. Revisa que las reglas de firestore.rules estén publicadas.", "Firebase rejected the operation. Make sure the firestore.rules rules are deployed.")
            msg?.contains("UNAVAILABLE") == true || msg?.contains("network", true) == true -> tr("No hay conexión. Los cambios se sincronizarán después.", "You're offline. Changes will sync later.")
            msg?.contains("CHECK constraint") == true -> tr("Algún valor no es válido.", "Some value isn't valid.")
            else -> msg ?: tr("No se pudo completar la operación.", "Couldn't complete the operation.")
        }
    }

    class Factory(private val c: AppContainer) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T = HomeViewModel(c) as T
    }
}
