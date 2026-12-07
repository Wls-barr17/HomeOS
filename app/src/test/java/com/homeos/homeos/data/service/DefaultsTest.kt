package com.homeos.homeos.data.service

import com.homeos.homeos.core.I18n
import com.homeos.homeos.core.Lang
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DefaultsTest {
    @Test fun seedNamesMatchInEitherLanguage() {
        assertTrue(Defaults.GROCERIES.matches("Mercado"))
        assertTrue(Defaults.GROCERIES.matches("groceries"))
        assertFalse(Defaults.GROCERIES.matches("Mercado Libre"))
        assertEquals("Pantry", Defaults.PANTRY.nameIn(Lang.EN))
        assertEquals("Despensa", Defaults.PANTRY.nameIn(Lang.ES))
        data class Loc(val name: String)
        assertEquals(Loc("Despensa"), Defaults.PANTRY.firstIn(listOf(Loc("Nevera"), Loc("Despensa"))) { it.name })
    }

    @Test fun everyDefaultHasBothNamesAndCategoriesHaveColors() {
        Defaults.entries.forEach { assertTrue(it.name, it.es.isNotBlank() && it.en.isNotBlank()) }
        (Defaults.EXPENSE_CATEGORIES + Defaults.INCOME_CATEGORIES).forEach { assertTrue(it.name, it.color != null) }
        assertEquals(11, Defaults.EXPENSE_CATEGORIES.size)
        assertEquals(2, Defaults.INCOME_CATEGORIES.size)
    }

    @Test fun defaultHouseholdNameSwitchesLanguage() {
        assertEquals("Laura's home", Defaults.householdNameIn("Hogar de Laura", Lang.EN))
        assertEquals("Hogar de Laura", Defaults.householdNameIn("Laura's home", Lang.ES))
        assertEquals("Hogar de Laura", Defaults.householdNameIn("Hogar de Laura", Lang.ES))
        assertNull(Defaults.householdNameIn("Casa Laura", Lang.EN)) // named by the user: untouched
        try {
            I18n.set(Lang.ES); assertEquals("Hogar de Ana", Defaults.householdName("Ana"))
            I18n.set(Lang.EN); assertEquals("Ana's home", Defaults.householdName("Ana"))
        } finally {
            I18n.set(Lang.EN)
        }
    }
}
