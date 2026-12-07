package com.homeos.homeos.presentation

import com.homeos.homeos.core.tr
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Home
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.homeos.homeos.domain.HomeModule
import com.homeos.homeos.presentation.components.HomeCard
import com.homeos.homeos.presentation.components.ScreenScaffold
import com.homeos.homeos.presentation.components.SectionTitle
import com.homeos.homeos.presentation.screens.*

@Composable
fun HomeOSRoot(vm: HomeViewModel) {
    val session by vm.session.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(Unit) { vm.messages.collect { snackbar.showSnackbar(it) } }

    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background, contentColor = MaterialTheme.colorScheme.onBackground) {
        // Changing the household currency or the language re-renders every text on screen.
        val currency by com.homeos.homeos.core.Money.currencyFlow.collectAsStateWithLifecycle()
        val lang by com.homeos.homeos.core.I18n.langFlow.collectAsStateWithLifecycle()
        Box(Modifier.fillMaxSize()) {
            key(currency, lang) { if (session == null) AuthScreen(vm) else MainShell(vm) }
            SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(bottom = 88.dp))
        }
    }
}

@Composable
private fun MainShell(vm: HomeViewModel) {
    BackHandler(enabled = vm.canGoBack) { vm.back() }
    val topOfStack = vm.stack.lastOrNull { it is Route.Top && it in Route.BOTTOM } as? Route.Top
    val selected = when {
        vm.stack.size == 1 -> Route.Top.DASHBOARD
        vm.stack.getOrNull(1) in Route.BOTTOM -> vm.stack[1] as Route.Top
        else -> topOfStack ?: Route.Top.MORE
    }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val wide = maxWidth >= 600.dp
        if (wide) {
            Row(Modifier.fillMaxSize()) {
                NavigationRail(containerColor = MaterialTheme.colorScheme.surface) {
                    Spacer(Modifier.height(12.dp))
                    Route.BOTTOM.forEach { r ->
                        NavigationRailItem(selected = selected == r, onClick = { vm.tab(r) }, icon = { Icon(r.icon, null) }, label = { Text(r.title) })
                    }
                }
                Box(Modifier.weight(1f)) { Destination(vm) }
            }
        } else {
            Scaffold(
                bottomBar = {
                    NavigationBar(containerColor = MaterialTheme.colorScheme.surface) {
                        Route.BOTTOM.forEach { r ->
                            NavigationBarItem(selected = selected == r, onClick = { vm.tab(r) }, icon = { Icon(r.icon, null) }, label = { Text(r.title) })
                        }
                    }
                },
            ) { padding -> Box(Modifier.padding(bottom = padding.calculateBottomPadding())) { Destination(vm) } }
        }
    }
}

@Composable
private fun Destination(vm: HomeViewModel) {
    when (val r = vm.current) {
        Route.Top.DASHBOARD -> DashboardScreen(vm)
        Route.Top.FINANCE -> FinanceScreen(vm)
        Route.Top.SHOPPING -> ShoppingScreen(vm)
        Route.Top.TASKS -> TasksScreen(vm)
        Route.Top.MORE -> MoreScreen(vm)
        Route.Top.INVENTORY -> InventoryScreen(vm)
        Route.Top.MEALS -> MealsScreen(vm)
        Route.Top.CALENDAR -> CalendarScreen(vm)
        Route.Top.REMINDERS -> RemindersScreen(vm)
        Route.Top.LAUNDRY -> LaundryScreen(vm)
        Route.Top.WASTE -> WasteScreen(vm)
        Route.Top.MAINTENANCE -> MaintenanceScreen(vm)
        Route.Top.DOCUMENTS -> DocumentsScreen(vm)
        Route.Top.REPORTS -> ReportsScreen(vm)
        Route.Top.ACTIVITY -> ActivityScreen(vm)
        Route.Top.SETTINGS -> SettingsScreen(vm)
        is Route.ShoppingList -> ShoppingListScreen(vm, r.id)
        is Route.Recipe -> RecipeScreen(vm, r.id)
        is Route.Legacy -> LegacyModuleScreen(vm, r.module)
    }
}

@Composable
private fun MoreScreen(vm: HomeViewModel) {
    val groups = listOf(
        tr("Hogar", "Home") to listOf(Route.Top.INVENTORY, Route.Top.MEALS, Route.Top.LAUNDRY, Route.Top.WASTE, Route.Top.MAINTENANCE),
        tr("Organización", "Organization") to listOf(Route.Top.CALENDAR, Route.Top.REMINDERS, Route.Top.DOCUMENTS),
        tr("Análisis", "Insights") to listOf(Route.Top.REPORTS, Route.Top.ACTIVITY),
        tr("Cuenta", "Account") to listOf(Route.Top.SETTINGS),
    )
    // v1 modules without a typed table stay visible while they still hold records, so no data is hidden.
    var legacy by remember { mutableStateOf(LEGACY_MODULES) }
    LaunchedEffect(Unit) {
        val user = vm.c.auth.legacyUser() ?: return@LaunchedEffect
        vm.load({
            // Local: any module with records not yet migrated. Cloud: copies of migrated modules stay in Firestore, so only retired ones.
            val candidates = if (user.firebaseUid != null) RETIRED_MODULES else HomeModule.entries.filter { it !in LEGACY_MODULES }
            LEGACY_MODULES + candidates.filter { m ->
                runCatching {
                    if (user.firebaseUid != null) vm.c.legacyCloud.records(user, m).isNotEmpty() else vm.c.database.records(user.id, m).isNotEmpty()
                }.getOrDefault(false)
            }
        }) { legacy = it }
    }
    ScreenScaffold(tr("Módulos", "Modules"), onBack = vm.backAction) { padding ->
        LazyVerticalGrid(
            columns = GridCells.Adaptive(160.dp),
            contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxSize().padding(padding),
        ) {
            groups.forEach { (title, routes) ->
                item(span = { GridItemSpan(maxLineSpan) }) { SectionTitle(title) }
                items(routes) { r ->
                    HomeCard(onClick = { vm.go(r) }) {
                        Icon(r.icon, null, tint = MaterialTheme.colorScheme.primary)
                        Spacer(Modifier.height(8.dp))
                        Text(r.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                        Text(r.description, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, minLines = 2)
                    }
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }) { SectionTitle(tr("Otros registros", "Other records")) }
            items(legacy) { m ->
                HomeCard(onClick = { vm.go(Route.Legacy(m)) }) {
                    Text(m.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    Text(m.description, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, minLines = 2)
                }
            }
        }
    }
}

/** Modules from v1 that have no dedicated screen yet keep the generic record form. */
val LEGACY_MODULES = listOf(HomeModule.HABITS, HomeModule.GOALS, HomeModule.AVOIDED)

/** v1 modules replaced by dedicated screens but not migrated automatically (savings, laundry, calendar…). */
val RETIRED_MODULES = HomeModule.entries.filter { it !in LEGACY_MODULES && it.key !in com.homeos.homeos.data.service.HouseholdService.MIGRATABLE }

@Composable
private fun AuthScreen(vm: HomeViewModel) {
    var registering by rememberSaveable { mutableStateOf(false) }
    var name by rememberSaveable { mutableStateOf("") }
    var email by rememberSaveable { mutableStateOf("") }
    var password by rememberSaveable { mutableStateOf("") }
    var confirmation by rememberSaveable { mutableStateOf("") }
    var showPassword by rememberSaveable { mutableStateOf(false) }
    var localError by remember { mutableStateOf<String?>(null) }
    val cloud = vm.c.auth.usesCloud

    BoxWithConstraints(Modifier.fillMaxSize()) {
        Column(
            Modifier.align(Alignment.Center).width(maxWidth.coerceAtMost(460.dp)).verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 32.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(22.dp), modifier = Modifier.size(64.dp)) {
                Box(contentAlignment = Alignment.Center) { Icon(Icons.Filled.Home, null, tint = MaterialTheme.colorScheme.primary) }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("HomeOS", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                LanguagePicker(vm)
            }
            Text(if (registering) tr("Crea tu cuenta", "Create your account") else tr("Centraliza, organiza y automatiza tu hogar.", "Organize, track and automate your home in one place."), style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (registering) OutlinedTextField(name, { name = it }, label = { Text(tr("Nombre", "Name")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(email, { email = it }, label = { Text(tr("Correo electrónico", "Email")) }, singleLine = true,
                keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = KeyboardType.Email), modifier = Modifier.fillMaxWidth())
            OutlinedTextField(password, { password = it }, label = { Text(tr("Contraseña", "Password")) }, singleLine = true,
                visualTransformation = if (showPassword) VisualTransformation.None else PasswordVisualTransformation(),
                trailingIcon = { TextButton(onClick = { showPassword = !showPassword }) { Text(if (showPassword) tr("Ocultar", "Hide") else tr("Ver", "Show")) } },
                modifier = Modifier.fillMaxWidth())
            if (registering) OutlinedTextField(confirmation, { confirmation = it }, label = { Text(tr("Confirmar contraseña", "Confirm password")) }, singleLine = true,
                visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
            (localError ?: vm.authError)?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            Button(
                onClick = {
                    localError = null
                    when {
                        registering && password != confirmation -> localError = tr("Las contraseñas no coinciden.", "Passwords don't match.")
                        registering -> { vm.register(name, email, password); password = ""; confirmation = "" }
                        else -> { vm.signIn(email, password); password = "" }
                    }
                },
                enabled = !vm.working, modifier = Modifier.fillMaxWidth().height(52.dp), shape = RoundedCornerShape(16.dp),
            ) {
                if (vm.working) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp) else Text(if (registering) tr("Crear cuenta", "Create account") else tr("Iniciar sesión", "Sign in"))
            }
            TextButton(onClick = { registering = !registering; localError = null }, modifier = Modifier.align(Alignment.CenterHorizontally)) {
                Text(if (registering) tr("Ya tengo una cuenta · Iniciar sesión", "Already have an account? Sign in") else tr("Crear una cuenta nueva", "Create a new account"))
            }
            if (cloud && !registering) TextButton(onClick = { vm.resetPassword(email) }, enabled = !vm.working, modifier = Modifier.align(Alignment.CenterHorizontally)) { Text(tr("Olvidé mi contraseña", "Forgot password?")) }
            Text(
                if (cloud) tr("Tu cuenta usa Firebase. Los datos se guardan en el teléfono y se sincronizan con tu hogar en la nube.", "Your account uses Firebase. Data is saved on your phone and synced with your household in the cloud.")
                else tr("Modo local: tu cuenta y tus datos se guardan solo en este dispositivo.", "Local mode: your account and data are stored only on this device."),
                color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall,
            )
        }
    }
}

/** English / Español chips; available before signing in and in Settings. */
@Composable
fun LanguagePicker(vm: HomeViewModel) {
    val current by com.homeos.homeos.core.I18n.langFlow.collectAsStateWithLifecycle()
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        com.homeos.homeos.core.Lang.entries.forEach { l ->
            FilterChip(
                selected = current == l,
                onClick = { if (current != l) vm.run(if (l == com.homeos.homeos.core.Lang.ES) "Idioma: Español." else "Language: English.") { vm.c.setLanguage(l) } },
                label = { Text(l.title) },
            )
        }
    }
}
