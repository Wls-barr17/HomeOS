package com.homeos.homeos.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDate

class RecurrenceTest {
    private fun d(s: String) = LocalDate.parse(s)

    @Test fun parsesAndSerializesRules() {
        val r = Recurrence.parse("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH")!!
        assertEquals(Recurrence.Freq.WEEKLY, r.freq)
        assertEquals(2, r.interval)
        assertEquals(setOf(DayOfWeek.MONDAY, DayOfWeek.THURSDAY), r.byDay)
        assertEquals("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH", r.toRule())
        assertNull(Recurrence.parse("FREQ=HOURLY"))
        assertNull(Recurrence.parse(null))
    }

    @Test fun dailyAndInterval() {
        val r = Recurrence.parse("FREQ=DAILY;INTERVAL=3")!!
        assertEquals(d("2026-01-04"), r.nextAfter(d("2026-01-01"), d("2026-01-01")))
        assertEquals(d("2026-01-07"), r.nextAfter(d("2026-01-01"), d("2026-01-05")))
    }

    @Test fun weeklyByDayAcrossWeeks() {
        val r = Recurrence.parse("FREQ=WEEKLY;BYDAY=TU,FR")!!
        val anchor = d("2026-12-01") // Tuesday
        assertEquals(d("2026-12-04"), r.nextAfter(anchor, anchor))
        assertEquals(d("2026-12-08"), r.nextAfter(anchor, d("2026-12-04")))
        assertEquals(listOf(d("2026-12-01"), d("2026-12-04"), d("2026-12-08"), d("2026-12-11")), r.between(anchor, d("2026-11-01"), d("2026-12-11")))
    }

    @Test fun biweeklySkipsOffWeeks() {
        val r = Recurrence.parse("FREQ=WEEKLY;INTERVAL=2")!!
        val anchor = d("2026-12-07") // Monday
        assertEquals(d("2026-12-21"), r.nextAfter(anchor, anchor))
        assertFalse(r.matches(anchor, d("2026-12-14")))
    }

    @Test fun monthlyPinnedDayDoesNotDrift() {
        val r = Recurrence.parse("FREQ=MONTHLY;BYMONTHDAY=31")!!
        val anchor = d("2026-01-31")
        val feb = r.nextAfter(anchor, anchor)
        assertEquals(d("2026-02-28"), feb)
        // Re-anchoring at the shortened date must come back to the 31st.
        assertEquals(d("2026-03-31"), r.nextAfter(feb, feb))
    }

    @Test fun monthlyEveryThreeMonthsAndYearlyLeapDay() {
        val q = Recurrence.parse("FREQ=MONTHLY;INTERVAL=3")!!
        assertEquals(d("2026-04-15"), q.nextAfter(d("2026-01-15"), d("2026-01-15")))
        val y = Recurrence.parse("FREQ=YEARLY")!!
        assertEquals(d("2025-02-28"), y.nextAfter(d("2024-02-29"), d("2024-02-29")))
    }

    @Test fun describesInEachLanguage() {
        try {
            I18n.set(Lang.EN)
            assertEquals("Monthly (day 5)", Recurrence.describe("FREQ=MONTHLY;BYMONTHDAY=5"))
            assertEquals("Every 2 weeks (Mon, Thu)", Recurrence.describe("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH"))
            assertEquals("Does not repeat", Recurrence.describe(null))
            I18n.set(Lang.ES)
            assertEquals("Cada mes (día 5)", Recurrence.describe("FREQ=MONTHLY;BYMONTHDAY=5"))
            assertEquals("Cada 2 semanas (lun, jue)", Recurrence.describe("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH"))
            assertEquals("No se repite", Recurrence.describe(null))
        } finally {
            I18n.set(Lang.EN)
        }
    }
}

class FormatsTest {
    @Test fun parsesColombianMoneyInputs() {
        assertEquals(1_250_000L, Money.parse("12.500"))      // thousands separator
        assertEquals(1_250_000L, Money.parse("12500"))
        assertEquals(1_250_050L, Money.parse("12500,50"))    // decimal comma
        assertEquals(1_250_050L, Money.parse("12,500.50"))
        assertEquals(125_000_000L, Money.parse("$ 1.250.000"))
        assertNull(Money.parse("abc"))
        assertNull(Money.parse(""))
    }

    @Test fun formatsCop() {
        val text = Money.format(1_250_000)
        assertTrue(text, text.contains("12.500") && !text.contains(",00"))
        assertEquals("12500", Money.editable(1_250_000))
        assertEquals("12500.5", Money.editable(1_250_050).trimEnd('0'))
    }

    @Test fun formatsEachCurrencyWithItsOwnSeparators() {
        assertEquals("$ 1.000.000", Money.format(100_000_000, "COP"))
        assertEquals("$ 1.250,50", Money.format(125_050, "COP"))
        assertEquals("$ 0", Money.format(0, "COP"))
        assertEquals("-$ 85.000", Money.format(-8_500_000, "COP"))
        assertEquals("US$ 1,000.00", Money.format(100_000, "USD"))
        assertEquals("US$ 1,234,567.89", Money.format(123_456_789, "USD"))
        assertEquals("US$ 0.05", Money.format(5, "USD"))
        assertEquals("-US$ 12.30", Money.format(-1_230, "USD"))
    }

    @Test fun householdCurrencyDrivesDefaultFormat() {
        try {
            Money.setCurrency("USD")
            assertEquals("US$ 1,000.00", Money.format(100_000))
            Money.setCurrency("EUR") // unsupported → back to COP
            assertEquals("COP", Money.currency)
            assertEquals("$ 1.000", Money.format(100_000))
        } finally {
            Money.setCurrency(null)
        }
        // Inputs typed in either style parse to the same minor units.
        assertEquals(100_000_000L, Money.parse("1.000.000"))
        assertEquals(100_000_000L, Money.parse("1,000,000"))
        assertEquals(100_000L, Money.parse("1,000.00"))
        assertEquals(100_050L, Money.parse("1.000,50"))
    }

    @Test fun quantitiesInThousandths() {
        assertEquals(1500L, Qty.parse("1,5"))
        assertEquals(250L, Qty.parse("0.25"))
        assertEquals("1.5", Qty.format(1500))
        assertEquals("2", Qty.format(2000))
        assertNull(Qty.parse("-1"))
    }

    @Test fun datesFollowTheLanguage() {
        val d = LocalDate.of(2026, 12, 6)
        try {
            I18n.set(Lang.EN)
            assertEquals("Dec 6, 2026", Dates.show(d))
            assertEquals("Sun, Dec 6", Dates.showShort(d))
            assertEquals("December 2026", Dates.showMonth(java.time.YearMonth.of(2026, 12)))
            assertEquals("pc", Qty.unitLabel(Qty.DEFAULT_UNIT)); assertEquals("un", Qty.unitCode("pc")); assertEquals("paquete", Qty.unitCode("Pack")); assertEquals("taza", Qty.unitCode("taza"))
            I18n.set(Lang.ES)
            assertEquals("6 dic 2026", Dates.show(d).replace(".", ""))
            assertEquals("Dom 6 dic", Dates.showShort(d))
            assertEquals("Diciembre 2026", Dates.showMonth(java.time.YearMonth.of(2026, 12)))
            assertEquals("un", Qty.unitLabel("un")); assertEquals("g", Qty.unitLabel("g"))
        } finally {
            I18n.set(Lang.EN)
        }
    }

    @Test fun translatesInline() {
        try {
            I18n.set(Lang.ES); assertEquals("3 tareas", tr("${1 + 2} tareas", "${1 + 2} tasks"))
            I18n.set(Lang.EN); assertEquals("3 tasks", tr("${1 + 2} tareas", "${1 + 2} tasks"))
        } finally {
            I18n.set(Lang.EN)
        }
        assertEquals(Lang.EN, Lang.of(null)); assertEquals(Lang.ES, Lang.of("es")); assertEquals(Lang.EN, Lang.of("fr"))
    }

    @Test fun parsesUserDates() {
        assertEquals(LocalDate.of(2026, 11, 20), Dates.parseInput("20/11/2026"))
        assertEquals(LocalDate.of(2026, 11, 20), Dates.parseInput("2026-11-20"))
        assertNull(Dates.parseInput("mañana"))
    }
}
