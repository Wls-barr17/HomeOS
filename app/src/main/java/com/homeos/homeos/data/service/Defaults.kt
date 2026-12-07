package com.homeos.homeos.data.service

import com.homeos.homeos.core.I18n
import com.homeos.homeos.core.Lang
import com.homeos.homeos.core.tr
import com.homeos.homeos.data.db.Store
import com.homeos.homeos.data.db.T
import com.homeos.homeos.domain.CategoryKind

/**
 * Names of the records the app creates by itself (seed data), in both languages.
 *
 * Code never looks these up by a literal name: it uses [matches], which accepts either language, so automations keep
 * working after the user switches language.
 */
enum class Defaults(val es: String, val en: String, val color: String? = null, val kind: CategoryKind? = null) {
    // Accounts
    CASH("Efectivo", "Cash"),
    SAVINGS("Ahorros", "Savings"),

    // Expense categories
    GROCERIES("Mercado", "Groceries", "green", CategoryKind.EXPENSE),
    UTILITIES("Servicios públicos", "Utilities", "blue", CategoryKind.EXPENSE),
    RENT("Arriendo/Administración", "Rent & HOA fees", "purple", CategoryKind.EXPENSE),
    TRANSPORT("Transporte", "Transportation", "orange", CategoryKind.EXPENSE),
    HEALTH("Salud", "Health", "red", CategoryKind.EXPENSE),
    CLEANING("Aseo y hogar", "Cleaning & household", "teal", CategoryKind.EXPENSE),
    MAINTENANCE("Mantenimiento", "Maintenance", "brown", CategoryKind.EXPENSE),
    ENTERTAINMENT("Entretenimiento", "Entertainment", "pink", CategoryKind.EXPENSE),
    SUBSCRIPTIONS("Suscripciones", "Subscriptions", "indigo", CategoryKind.EXPENSE),
    EDUCATION("Educación", "Education", "cyan", CategoryKind.EXPENSE),
    OTHER_EXPENSE("Otros", "Other", "gray", CategoryKind.EXPENSE),

    // Income categories
    SALARY("Salario", "Salary", "green", CategoryKind.INCOME),
    OTHER_INCOME("Otros ingresos", "Other income", "teal", CategoryKind.INCOME),

    // Storage locations
    FRIDGE("Nevera", "Fridge"),
    FREEZER("Congelador", "Freezer"),
    PANTRY("Despensa", "Pantry"),
    BATHROOM("Baño", "Bathroom"),
    LAUNDRY_ROOM("Lavandería", "Laundry room"),

    // Shopping lists
    GROCERY_LIST("Mercado", "Groceries"),
    HOME_LIST("Compras del hogar", "Home shopping"),
    ;

    /** Name in the active language. */
    val label: String get() = tr(es, en)
    fun nameIn(lang: Lang) = if (lang == Lang.ES) es else en
    fun matches(name: String?) = name != null && (name.equals(es, ignoreCase = true) || name.equals(en, ignoreCase = true))
    /** The first of [items] named like this default, in either language. */
    fun <X> firstIn(items: List<X>, name: (X) -> String): X? = items.firstOrNull { matches(name(it)) }

    companion object {
        val ACCOUNTS = listOf(CASH, SAVINGS)
        val EXPENSE_CATEGORIES = entries.filter { it.kind == CategoryKind.EXPENSE }
        val INCOME_CATEGORIES = entries.filter { it.kind == CategoryKind.INCOME }
        val LOCATIONS = listOf(FRIDGE, FREEZER, PANTRY, BATHROOM, LAUNDRY_ROOM)
        val LISTS = listOf(GROCERY_LIST, HOME_LIST)

        /** "Hogar de Laura" / "Laura's home". */
        fun householdName(firstName: String) = tr("Hogar de $firstName", "$firstName's home")

        private val HOUSEHOLD_ES = Regex("^Hogar de (.+)$")
        private val HOUSEHOLD_EN = Regex("^(.+)'s home$")

        /** The default household name in [lang], or null if [name] is not a default name. */
        fun householdNameIn(name: String, lang: Lang): String? {
            val first = HOUSEHOLD_ES.matchEntire(name)?.groupValues?.get(1) ?: HOUSEHOLD_EN.matchEntire(name)?.groupValues?.get(1) ?: return null
            return if (lang == Lang.ES) "Hogar de $first" else "$first's home"
        }

        /**
         * Renames the seed records of the current household to [lang] (accounts, categories, locations, lists and the
         * default household name). Records the user named differently are left alone. Returns how many were renamed.
         */
        fun relocalize(store: Store, households: HouseholdService, lang: Lang = I18n.lang): Int = store.tx {
            var n = 0
            fun target(name: String, pool: List<Defaults>) = pool.firstOrNull { it.matches(name) }?.nameIn(lang)?.takeIf { it != name }
            store.list(T.account).forEach { a -> target(a.name, ACCOUNTS)?.let { store.save(T.account, a.copy(name = it)); n++ } }
            store.list(T.category).forEach { c ->
                val pool = if (c.kind == CategoryKind.EXPENSE) EXPENSE_CATEGORIES else INCOME_CATEGORIES
                target(c.name, pool)?.let { store.save(T.category, c.copy(name = it)); n++ }
            }
            store.list(T.location).forEach { l -> target(l.name, LOCATIONS)?.let { store.save(T.location, l.copy(name = it)); n++ } }
            store.list(T.list).forEach { l -> target(l.name, LISTS)?.let { store.save(T.list, l.copy(name = it)); n++ } }
            households.household()?.let { h -> householdNameIn(h.name, lang)?.takeIf { it != h.name }?.let { households.rename(it); n++ } }
            n
        }
    }
}
