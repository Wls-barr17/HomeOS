package com.homeos.homeos.data

import android.content.Context
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.homeos.homeos.domain.AccentTheme
import com.homeos.homeos.domain.AppearanceSettings
import com.homeos.homeos.domain.ThemeMode
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.map
import java.io.IOException

private val Context.appearanceDataStore by preferencesDataStore(name = "homeos_appearance")

/** Reads and persists accessible app appearance choices with Preferences DataStore. */
class AppearanceRepository(private val context: Context) {
    val settings: Flow<AppearanceSettings> = context.appearanceDataStore.data
        .catch { error ->
            if (error is IOException) emit(androidx.datastore.preferences.core.emptyPreferences()) else throw error
        }
        .map { values ->
            AppearanceSettings(
                mode = ThemeMode.entries.firstOrNull { it.storageKey == values[MODE_KEY] } ?: ThemeMode.DARK,
                accent = AccentTheme.entries.firstOrNull { it.storageKey == values[ACCENT_KEY] } ?: AccentTheme.GREEN,
            )
        }

    suspend fun setMode(mode: ThemeMode) {
        context.appearanceDataStore.edit { it[MODE_KEY] = mode.storageKey }
    }

    suspend fun setAccent(accent: AccentTheme) {
        context.appearanceDataStore.edit { it[ACCENT_KEY] = accent.storageKey }
    }

    private companion object {
        val MODE_KEY = stringPreferencesKey("theme_mode")
        val ACCENT_KEY = stringPreferencesKey("accent_theme")
    }
}
