package com.homeos.homeos.presentation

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

/** Destinations. Top-level modules appear in the bottom bar or in "Más". */
sealed interface Route {
    enum class Top(val title: String, val icon: ImageVector, val description: String) : Route {
        DASHBOARD("Inicio", Icons.Filled.Home, "Resumen del hogar"),
        FINANCE("Finanzas", Icons.Filled.AccountBalanceWallet, "Movimientos, presupuestos, facturas"),
        SHOPPING("Compras", Icons.Filled.ShoppingCart, "Listas de mercado"),
        TASKS("Tareas", Icons.Filled.TaskAlt, "Pendientes y rutinas"),
        MORE("Más", Icons.Filled.Apps, "Todos los módulos"),
        INVENTORY("Inventario", Icons.Filled.Inventory2, "Existencias, vencimientos y alertas"),
        MEALS("Comidas", Icons.Filled.Restaurant, "Plan semanal y recetas"),
        CALENDAR("Calendario", Icons.Filled.CalendarMonth, "Todo lo programado"),
        REMINDERS("Recordatorios", Icons.Filled.NotificationsActive, "Avisos y rutinas"),
        LAUNDRY("Lavandería", Icons.Filled.LocalLaundryService, "Lavadas y ciclos"),
        WASTE("Residuos", Icons.Filled.Delete, "Horarios de recolección"),
        MAINTENANCE("Mantenimiento", Icons.Filled.Build, "Activos, reparaciones y preventivo"),
        DOCUMENTS("Documentos", Icons.Filled.Description, "Facturas, garantías y contratos"),
        REPORTS("Reportes", Icons.Filled.Assessment, "Resumen mensual"),
        ACTIVITY("Historial", Icons.Filled.History, "Actividad del hogar"),
        SETTINGS("Ajustes", Icons.Filled.Settings, "Hogar, apariencia y sincronización"),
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
        c.store.observe(*tables) { query() }.catch { e -> say(e.message ?: "No se pudieron cargar los datos.") }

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
    fun resetPassword(email: String) = run("Si la dirección está registrada, recibirás instrucciones para restablecer la contraseña.") { c.auth.resetPassword(email) }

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

    fun syncNow() = run("Sincronización completada.") { c.sync.sync(); c.reminderScheduler.rescheduleAll() }

    private fun friendly(e: Throwable): String {
        val msg = e.message
        return when {
            e is IllegalArgumentException || e is IllegalStateException -> msg ?: "No se pudo completar la operación."
            msg?.contains("PERMISSION_DENIED") == true -> "Firebase rechazó la operación. Revisa que las reglas de firestore.rules estén publicadas."
            msg?.contains("UNAVAILABLE") == true || msg?.contains("network", true) == true -> "No hay conexión. Los cambios se sincronizarán después."
            msg?.contains("CHECK constraint") == true -> "Algún valor no es válido."
            else -> msg ?: "No se pudo completar la operación."
        }
    }

    class Factory(private val c: AppContainer) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T = HomeViewModel(c) as T
    }
}
