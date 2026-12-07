package com.homeos.homeos.domain

/** Appearance mode selected by the user. */
enum class ThemeMode(val storageKey: String, val title: String) {
    DARK("dark", "Oscuro"),
    LIGHT("light", "Claro"),
    SYSTEM("system", "Sistema"),
}

/** HOMEOS accent options; semantic success/error colors remain independent. */
enum class AccentTheme(
    val storageKey: String,
    val title: String,
    val primaryArgb: Long,
    val secondaryArgb: Long,
    val softArgb: Long,
) {
    GREEN("green", "Verde", 0xFF3FB950L, 0xFF238636L, 0xFF2EA043L),
    BLUE("blue", "Azul", 0xFF58A6FFL, 0xFF1F6FEBL, 0xFF388BFDL),
    RED("red", "Rojo", 0xFFF85149L, 0xFFDA3633L, 0xFFFF7B72L),
    YELLOW("yellow", "Amarillo", 0xFFD29922L, 0xFF9E6A03L, 0xFFE3B341L),
}

/** Persisted user appearance preferences. */
data class AppearanceSettings(
    val mode: ThemeMode = ThemeMode.DARK,
    val accent: AccentTheme = AccentTheme.GREEN,
)
