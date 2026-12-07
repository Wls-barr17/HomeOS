package com.homeos.homeos.presentation

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import com.homeos.homeos.domain.AccentTheme
import com.homeos.homeos.domain.AppearanceSettings
import com.homeos.homeos.domain.ThemeMode

/** Central HOMEOS visual tokens, including GitHub-inspired surfaces and animated accents. */
@Composable
fun HomeOSTheme(settings: AppearanceSettings, content: @Composable () -> Unit) {
    val dark = when (settings.mode) {
        ThemeMode.DARK -> true
        ThemeMode.LIGHT -> false
        ThemeMode.SYSTEM -> isSystemInDarkTheme()
    }
    val accent = settings.accent
    val brightAccent = Color(accent.primaryArgb)
    val darkAccent = Color(accent.secondaryArgb)
    val accentSoft = Color(accent.softArgb)
    val primaryTarget = if (dark) brightAccent else darkAccent
    val backgroundTarget = if (dark) Color(0xFF0D1117) else Color(0xFFF6F8FA)
    val surfaceTarget = if (dark) Color(0xFF161B22) else Color.White
    val primary by animateColorAsState(primaryTarget, tween(260), label = "homeos-primary")
    val background by animateColorAsState(backgroundTarget, tween(260), label = "homeos-background")
    val surface by animateColorAsState(surfaceTarget, tween(260), label = "homeos-surface")
    val accentContainer = if (dark) accentSoft.copy(alpha = 0.20f) else accentSoft.copy(alpha = 0.15f)
    val onAccent = if (primary.luminance() > 0.42f) Color(0xFF0D1117) else Color.White

    val scheme = if (dark) {
        darkColorScheme(
            primary = primary,
            onPrimary = onAccent,
            primaryContainer = accentContainer,
            onPrimaryContainer = Color(0xFFF0F6FC),
            secondary = Color(accent.secondaryArgb),
            onSecondary = Color.White,
            tertiary = accentSoft,
            background = background,
            onBackground = Color(0xFFF0F6FC),
            surface = surface,
            onSurface = Color(0xFFF0F6FC),
            surfaceVariant = Color(0xFF21262D),
            onSurfaceVariant = Color(0xFF8B949E),
            outline = Color(0xFF30363D),
            outlineVariant = Color(0xFF30363D),
            error = Color(0xFFFF7B72),
            secondaryContainer = accentContainer,
            onSecondaryContainer = Color(0xFFF0F6FC),
            tertiaryContainer = accentContainer,
            onTertiaryContainer = Color(0xFFF0F6FC),
            surfaceTint = Color.Transparent,
            surfaceContainerLowest = background,
            surfaceContainerLow = surface,
            surfaceContainer = surface,
            surfaceContainerHigh = Color(0xFF1C2128),
            surfaceContainerHighest = Color(0xFF21262D),
            inverseSurface = Color(0xFFF0F6FC),
            inverseOnSurface = Color(0xFF0D1117),
        )
    } else {
        lightColorScheme(
            primary = primary,
            onPrimary = Color.White,
            primaryContainer = accentContainer,
            onPrimaryContainer = Color(0xFF1F2328),
            secondary = Color(accent.secondaryArgb),
            onSecondary = Color.White,
            tertiary = Color(accent.softArgb),
            background = background,
            onBackground = Color(0xFF1F2328),
            surface = surface,
            onSurface = Color(0xFF1F2328),
            surfaceVariant = Color(0xFFEAEEF2),
            onSurfaceVariant = Color(0xFF636C76),
            outline = Color(0xFFD0D7DE),
            outlineVariant = Color(0xFFD0D7DE),
            error = Color(0xFFCF222E),
            secondaryContainer = accentContainer,
            onSecondaryContainer = Color(0xFF1F2328),
            tertiaryContainer = accentContainer,
            onTertiaryContainer = Color(0xFF1F2328),
            surfaceTint = Color.Transparent,
            surfaceContainerLowest = Color.White,
            surfaceContainerLow = Color.White,
            surfaceContainer = Color.White,
            surfaceContainerHigh = Color(0xFFF6F8FA),
            surfaceContainerHighest = Color(0xFFEAEEF2),
        )
    }

    // Status/navigation bar icons must contrast with the app background (some OEM skins don't follow the theme).
    val view = androidx.compose.ui.platform.LocalView.current
    if (!view.isInEditMode) androidx.compose.runtime.SideEffect {
        val window = (view.context as? android.app.Activity)?.window ?: return@SideEffect
        androidx.core.view.WindowCompat.getInsetsController(window, view).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
    }

    MaterialTheme(colorScheme = scheme, content = content)
}

/** Four palette definitions drive selected indicators and previews. */
fun AccentTheme.previewColor(): Color = Color(primaryArgb)
