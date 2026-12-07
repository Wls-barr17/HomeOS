package com.homeos.homeos.core

import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import java.util.UUID

val LOCALE_CO: Locale = Locale.Builder().setLanguage("es").setRegion("CO").build()

fun newId(): String = UUID.randomUUID().toString()

/** Money is stored as integer minor units (centavos), as in schema v1. */
object Money {
    fun parse(input: String): Long? {
        if (input.isBlank()) return null
        return runCatching {
            // Accept "12.500", "12500", "12500,50" and "12,500.50" style inputs.
            var s = input.trim().replace(" ", "").replace("$", "")
            val lastComma = s.lastIndexOf(','); val lastDot = s.lastIndexOf('.')
            val decimalSep = when {
                lastComma >= 0 && lastDot >= 0 -> if (lastComma > lastDot) ',' else '.'
                lastComma >= 0 -> if (s.length - lastComma - 1 in 1..2) ',' else null
                lastDot >= 0 -> if (s.length - lastDot - 1 in 1..2) '.' else null
                else -> null
            }
            s = if (decimalSep == null) s.replace(",", "").replace(".", "")
            else s.replace(if (decimalSep == ',') "." else ",", "").replace(decimalSep, '.')
            require(Regex("^\\d+(\\.\\d{1,2})?$").matches(s))
            BigDecimal(s).movePointRight(2).longValueExact()
        }.getOrNull()
    }

    /** Household currency used by every amount in the UI. Amounts are stored in minor units (cents) either way. */
    val SUPPORTED = listOf("COP", "USD")
    private val current = kotlinx.coroutines.flow.MutableStateFlow("COP")
    val currencyFlow: kotlinx.coroutines.flow.StateFlow<String> = current
    val currency: String get() = current.value
    fun setCurrency(code: String?) { current.value = code?.uppercase()?.takeIf { it in SUPPORTED } ?: "COP" }

    /**
     * COP: `$ 1.000.000` (dot thousands, decimals only when there are cents, with a comma).
     * USD: `US$ 1,000.00` (comma thousands, always two decimals).
     */
    fun format(minor: Long, currency: String = this.currency): String {
        val negative = minor < 0
        val abs = BigDecimal.valueOf(minor, 2).abs()
        val usd = currency == "USD"
        val showCents = usd || abs.remainder(BigDecimal.ONE).signum() != 0
        val units = abs.toBigInteger().toString().reversed().chunked(3).joinToString(if (usd) "," else ".").reversed()
        val cents = if (showCents) (if (usd) "." else ",") + abs.setScale(2, RoundingMode.UNNECESSARY).toPlainString().takeLast(2) else ""
        return (if (negative) "-" else "") + (if (usd) "US$ " else "$ ") + units + cents
    }

    /** Example used in labels and settings: "$ 1.000.000" / "US$ 1,000.00". */
    fun example(currency: String) = format(if (currency == "USD") 100_000 else 100_000_000, currency)

    fun editable(minor: Long?): String = minor?.let {
        if (it % 100 == 0L) (it / 100).toString() else BigDecimal.valueOf(it, 2).toPlainString()
    }.orEmpty()
}

/** Quantities are stored in thousandths (1.5 kg = 1500). */
object Qty {
    fun parse(input: String): Long? = runCatching {
        val s = input.trim().replace(',', '.')
        BigDecimal(s).movePointRight(3).setScale(0, RoundingMode.HALF_UP).longValueExact().also { require(it >= 0) }
    }.getOrNull()

    fun format(milli: Long): String = BigDecimal.valueOf(milli, 3).stripTrailingZeros().toPlainString()

    val UNITS = listOf("un", "g", "kg", "ml", "l", "paquete", "caja", "bolsa", "lata", "botella", "docena")
}

object Dates {
    val zone: ZoneId get() = ZoneId.of("America/Bogota")
    private val display = DateTimeFormatter.ofPattern("d MMM yyyy", LOCALE_CO)
    private val displayShort = DateTimeFormatter.ofPattern("EEE d MMM", LOCALE_CO)
    private val input = DateTimeFormatter.ofPattern("d/M/yyyy")

    fun today(): LocalDate = LocalDate.now(zone)
    fun nowMs(): Long = System.currentTimeMillis()
    fun iso(d: LocalDate): String = d.toString()
    fun parseIso(s: String?): LocalDate? = s?.takeIf { it.isNotBlank() }?.let { runCatching { LocalDate.parse(it) }.getOrNull() }

    /** Parses user input as ISO (2026-12-31) or d/M/yyyy. */
    fun parseInput(s: String): LocalDate? {
        val t = s.trim(); if (t.isEmpty()) return null
        return runCatching { LocalDate.parse(t) }.getOrNull() ?: runCatching { LocalDate.parse(t, input) }.getOrNull()
    }

    fun show(d: LocalDate?): String = d?.format(display) ?: ""
    fun showIso(s: String?): String = parseIso(s)?.let { show(it) } ?: (s ?: "")
    fun showShort(d: LocalDate): String = d.format(displayShort).replaceFirstChar { it.titlecase(LOCALE_CO) }
    fun showMonth(m: YearMonth): String = m.month.getDisplayName(TextStyle.FULL, LOCALE_CO).replaceFirstChar { it.titlecase(LOCALE_CO) } + " " + m.year
    fun showDateTime(ms: Long): String = LocalDateTime.ofInstant(Instant.ofEpochMilli(ms), zone).format(DateTimeFormatter.ofPattern("d MMM yyyy, h:mm a", LOCALE_CO))
    fun toMs(d: LocalDate, t: LocalTime = LocalTime.of(9, 0)): Long = d.atTime(t).atZone(zone).toInstant().toEpochMilli()
    fun dateOf(ms: Long): LocalDate = Instant.ofEpochMilli(ms).atZone(zone).toLocalDate()
    fun timeOf(ms: Long): LocalTime = Instant.ofEpochMilli(ms).atZone(zone).toLocalTime()
    fun month(d: LocalDate = today()): String = YearMonth.from(d).toString()
    fun parseTime(s: String?): LocalTime? = s?.takeIf { it.isNotBlank() }?.let { runCatching { LocalTime.parse(it.trim()) }.getOrNull() }
}
