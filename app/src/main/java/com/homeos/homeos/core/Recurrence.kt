package com.homeos.homeos.core

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/**
 * Subset of RFC 5545 RRULE used across the app:
 * FREQ=DAILY|WEEKLY|MONTHLY|YEARLY; INTERVAL=n; BYDAY=MO,TU…; BYMONTHDAY=n.
 * Occurrences are computed from an anchor date (the first occurrence).
 */
data class Recurrence(
    val freq: Freq,
    val interval: Int = 1,
    val byDay: Set<DayOfWeek> = emptySet(),
    val byMonthDay: Int? = null,
) {
    enum class Freq { DAILY, WEEKLY, MONTHLY, YEARLY }

    fun toRule(): String = buildString {
        append("FREQ=").append(freq.name)
        if (interval > 1) append(";INTERVAL=").append(interval)
        if (byDay.isNotEmpty()) append(";BYDAY=").append(byDay.sorted().joinToString(",") { CODES.getValue(it) })
        byMonthDay?.let { append(";BYMONTHDAY=").append(it) }
    }

    /** First occurrence strictly after [after], for a series anchored at [anchor]. */
    fun nextAfter(anchor: LocalDate, after: LocalDate): LocalDate =
        firstOnOrAfter(anchor, maxOf(anchor, after.plusDays(1)))

    /** All occurrences within [from, to] inclusive. */
    fun between(anchor: LocalDate, from: LocalDate, to: LocalDate, limit: Int = 400): List<LocalDate> {
        val out = mutableListOf<LocalDate>()
        var d = firstOnOrAfter(anchor, if (from.isBefore(anchor)) anchor else from)
        while (!d.isAfter(to) && out.size < limit) {
            out += d
            d = firstOnOrAfter(anchor, d.plusDays(1))
        }
        return out
    }

    private fun firstOnOrAfter(anchor: LocalDate, start: LocalDate): LocalDate {
        var d = start
        repeat(3700) {
            if (matches(anchor, d)) return d
            d = d.plusDays(1)
        }
        return d
    }

    fun matches(anchor: LocalDate, d: LocalDate): Boolean {
        if (d.isBefore(anchor)) return false
        return when (freq) {
            Freq.DAILY -> ChronoUnit.DAYS.between(anchor, d) % interval == 0L
            Freq.WEEKLY -> {
                val days = byDay.ifEmpty { setOf(anchor.dayOfWeek) }
                val weeks = ChronoUnit.WEEKS.between(anchor.with(DayOfWeek.MONDAY), d.with(DayOfWeek.MONDAY))
                d.dayOfWeek in days && weeks % interval == 0L
            }
            Freq.MONTHLY -> {
                val months = ChronoUnit.MONTHS.between(anchor.withDayOfMonth(1), d.withDayOfMonth(1))
                val wanted = byMonthDay ?: anchor.dayOfMonth
                val effective = minOf(wanted, d.lengthOfMonth())
                months % interval == 0L && d.dayOfMonth == effective
            }
            Freq.YEARLY -> {
                val years = d.year - anchor.year
                val effectiveDay = minOf(anchor.dayOfMonth, d.withMonth(anchor.monthValue).lengthOfMonth())
                years % interval == 0 && d.monthValue == anchor.monthValue && d.dayOfMonth == effectiveDay
            }
        }
    }

    fun describe(): String {
        val unit = when (freq) {
            Freq.DAILY -> if (interval == 1) "Cada día" else "Cada $interval días"
            Freq.WEEKLY -> if (interval == 1) "Cada semana" else "Cada $interval semanas"
            Freq.MONTHLY -> if (interval == 1) "Cada mes" else "Cada $interval meses"
            Freq.YEARLY -> if (interval == 1) "Cada año" else "Cada $interval años"
        }
        val days = if (byDay.isNotEmpty()) " (" + byDay.sorted().joinToString(", ") { SHORT.getValue(it) } + ")" else ""
        val md = byMonthDay?.let { " (día $it)" } ?: ""
        return unit + days + md
    }

    companion object {
        private val CODES = mapOf(
            DayOfWeek.MONDAY to "MO", DayOfWeek.TUESDAY to "TU", DayOfWeek.WEDNESDAY to "WE", DayOfWeek.THURSDAY to "TH",
            DayOfWeek.FRIDAY to "FR", DayOfWeek.SATURDAY to "SA", DayOfWeek.SUNDAY to "SU",
        )
        val SHORT = mapOf(
            DayOfWeek.MONDAY to "lun", DayOfWeek.TUESDAY to "mar", DayOfWeek.WEDNESDAY to "mié", DayOfWeek.THURSDAY to "jue",
            DayOfWeek.FRIDAY to "vie", DayOfWeek.SATURDAY to "sáb", DayOfWeek.SUNDAY to "dom",
        )

        fun parse(rule: String?): Recurrence? {
            if (rule.isNullOrBlank()) return null
            val parts = rule.removePrefix("RRULE:").split(';').mapNotNull {
                val kv = it.split('='); if (kv.size == 2) kv[0].trim().uppercase() to kv[1].trim().uppercase() else null
            }.toMap()
            val freq = runCatching { Freq.valueOf(parts["FREQ"] ?: return null) }.getOrNull() ?: return null
            val interval = parts["INTERVAL"]?.toIntOrNull()?.coerceAtLeast(1) ?: 1
            val byDay = parts["BYDAY"]?.split(',')?.mapNotNull { code -> CODES.entries.firstOrNull { it.value == code.trim() }?.key }?.toSet().orEmpty()
            val byMonthDay = parts["BYMONTHDAY"]?.toIntOrNull()?.takeIf { it in 1..31 }
            return Recurrence(freq, interval, byDay, byMonthDay)
        }

        fun describe(rule: String?): String = parse(rule)?.describe() ?: "No se repite"

        /** Presets offered in forms. */
        val PRESETS: List<Pair<String?, String>> = listOf(
            null to "No se repite",
            "FREQ=DAILY" to "Cada día",
            "FREQ=WEEKLY" to "Cada semana",
            "FREQ=WEEKLY;INTERVAL=2" to "Cada 2 semanas",
            "FREQ=MONTHLY" to "Cada mes",
            "FREQ=MONTHLY;INTERVAL=2" to "Cada 2 meses",
            "FREQ=MONTHLY;INTERVAL=3" to "Cada 3 meses",
            "FREQ=MONTHLY;INTERVAL=6" to "Cada 6 meses",
            "FREQ=YEARLY" to "Cada año",
        )
    }
}
