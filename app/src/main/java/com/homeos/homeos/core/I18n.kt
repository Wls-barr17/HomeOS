package com.homeos.homeos.core

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.util.Locale

/** App languages. English is the default; Spanish is kept for users who prefer it. */
enum class Lang(val code: String, val locale: Locale, val title: String) {
    EN("en", Locale.US, "English"),
    ES("es", Locale.Builder().setLanguage("es").setRegion("CO").build(), "Español"),
    ;

    companion object {
        fun of(code: String?) = entries.firstOrNull { it.code == code } ?: EN
    }
}

/**
 * Active UI language. The choice is per device (Settings → Language) and is applied before the first screen is drawn.
 * Screens re-render when it changes because the root composable is keyed on [langFlow].
 */
object I18n {
    private val current = MutableStateFlow(Lang.EN)
    val langFlow: StateFlow<Lang> = current
    val lang: Lang get() = current.value
    val locale: Locale get() = lang.locale
    fun set(l: Lang) { current.value = l }
}

/**
 * Inline translation: Spanish first, English second, so both versions of a text live side by side in the code
 * and string templates work unchanged: `tr("$n tareas", "$n tasks")`.
 */
fun tr(es: String, en: String): String = if (I18n.lang == Lang.ES) es else en
