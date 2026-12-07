package com.homeos.homeos.data

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.homeos.homeos.AppContainer
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.I18n
import com.homeos.homeos.core.Lang
import com.homeos.homeos.core.PasswordHasher
import com.homeos.homeos.data.db.T
import com.homeos.homeos.data.service.Defaults
import com.homeos.homeos.data.service.Session
import com.homeos.homeos.domain.*
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.time.YearMonth

/** Schema v2, migration from v1 and the cross-module automations, on a real SQLite database. */
@RunWith(AndroidJUnit4::class)
class HomeIntegrationTest {
    private lateinit var context: Context
    private lateinit var dbName: String
    private lateinit var prefsName: String
    private lateinit var langPrefsName: String
    private lateinit var c: AppContainer

    @Before fun setUp() {
        context = InstrumentationRegistry.getInstrumentation().targetContext
        val n = System.nanoTime()
        dbName = "homeos_it_$n.db"; prefsName = "homeos_it_session_$n"; langPrefsName = "homeos_it_lang_$n"
        // The automation assertions below read Spanish titles; the English path has its own test.
        I18n.set(Lang.ES)
    }

    @After fun tearDown() {
        if (::c.isInitialized) c.database.close()
        context.deleteDatabase(dbName)
        context.deleteSharedPreferences(prefsName)
        context.deleteSharedPreferences(langPrefsName)
        I18n.set(Lang.EN)
    }

    private fun open() = AppContainer(context, dbName, prefsName, langPrefsName).also { c = it }
    private fun registerFresh(): Session = runBlocking { open().auth.register("Ana Prueba", "ana-${System.nanoTime()}@homeos.local", "ClaveSegura2026") }

    // ───── Migration v1 → v2 ─────

    @Test fun migratesV1RecordsIntoTypedTablesWithoutLosingAnything() {
        val email = "legacy-${System.nanoTime()}@homeos.local"
        val password = "ClaveSegura2026"
        // Build a real v1 database with the original schema.
        object : SQLiteOpenHelper(context, dbName, null, 1) {
            override fun onCreate(db: SQLiteDatabase) {
                db.execSQL("CREATE TABLE users (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, email TEXT NOT NULL UNIQUE COLLATE NOCASE, salt BLOB NOT NULL, password_hash BLOB NOT NULL, created_at INTEGER NOT NULL)")
                db.execSQL("CREATE TABLE records (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE, module TEXT NOT NULL, title TEXT NOT NULL, details TEXT NOT NULL DEFAULT '', amount_minor INTEGER NOT NULL DEFAULT 0, kind TEXT NOT NULL DEFAULT 'expense', status TEXT NOT NULL DEFAULT 'Pendiente', due_date TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)")
                db.execSQL("CREATE INDEX records_by_user_module ON records(user_id, module, updated_at DESC)")
            }
            override fun onUpgrade(db: SQLiteDatabase, o: Int, n: Int) {}
        }.writableDatabase.use { db ->
            val cred = PasswordHasher.create(password.toCharArray())
            val uid = db.insertOrThrow("users", null, ContentValues().apply {
                put("name", "Luis Legacy"); put("email", email); put("salt", cred.salt); put("password_hash", cred.hash); put("created_at", 1L)
            })
            fun rec(module: String, title: String, amount: Long = 0, kind: String = "expense", status: String = "Pendiente", due: String = "") =
                db.insertOrThrow("records", null, ContentValues().apply {
                    put("user_id", uid); put("module", module); put("title", title); put("amount_minor", amount); put("kind", kind)
                    put("status", status); put("due_date", due); put("created_at", Dates.nowMs()); put("updated_at", Dates.nowMs())
                })
            rec("finance", "Sueldo", 500_000_00, "income", due = "01/11/2026")
            rec("finance", "Arriendo", 120_000_00, "expense")
            rec("finance", "Ahorro", 80_000_00, "saving")
            rec("finance", "Gasto evitado", 30_000_00, "avoided")
            rec("tasks", "Limpiar nevera", status = "En progreso", due = "20/11/2026")
            rec("tasks", "Pintar puerta", status = "Completado")
            rec("groceries", "Leche", 4_500_00, status = "Comprado")
            rec("pantry", "Arroz", due = "2027-01-15")
            rec("subscriptions", "Netflix", 38_900_00, due = "05/12/2026")
            rec("reminders", "Pagar impuesto", due = "2030-04-10")
            rec("habits", "Caminar")
        }

        val container = open()
        val session = runBlocking { container.auth.signIn(email, password) }
        assertFalse(session.cloud)
        val s = container.store

        val txns = s.list(T.txn)
        assertEquals(3, txns.size)  // avoided stays in records
        assertEquals(500_000_00L, txns.single { it.type == TxnType.INCOME }.amountMinor)
        assertEquals("2026-11-01", txns.single { it.type == TxnType.INCOME }.occurredOn)
        assertNotNull(txns.single { it.type == TxnType.TRANSFER }.toAccountId)

        val tasks = s.list(T.task)
        assertEquals(TaskStatus.IN_PROGRESS, tasks.single { it.title == "Limpiar nevera" }.status)
        assertEquals("2026-11-20", tasks.single { it.title == "Limpiar nevera" }.dueOn)
        assertEquals(TaskStatus.DONE, tasks.single { it.title == "Pintar puerta" }.status)

        assertEquals(ItemStatus.PURCHASED, s.list(T.item).single { it.name == "Leche" }.status)
        assertEquals("2027-01-15", s.list(T.inventory).single().expiresOn)
        val bill = s.list(T.bill).single()
        assertEquals("Netflix", bill.name); assertEquals("2026-12-05", bill.nextDueOn); assertEquals("FREQ=MONTHLY;BYMONTHDAY=5", bill.recurrenceRule)
        assertTrue(s.list(T.reminder).single { it.sourceType == null }.active)

        // Originals are kept and marked; non-migratable modules stay untouched.
        val legacy = s.query("SELECT module, migrated_entity FROM records", emptyList()) { it.getString(0) to it.getString(1) }
        assertEquals(11, legacy.size)
        assertNull(legacy.single { it.first == "habits" }.second)
        // The avoided expense moved to the generic "Gastos evitados" module so it stays visible.
        assertTrue(legacy.any { it.first == "avoided" && it.second == null })
        assertEquals(9, legacy.count { it.second != null })
        val user = container.auth.legacyUser()!!
        assertEquals(listOf("Gasto evitado"), container.database.records(user.id, HomeModule.AVOIDED).map { it.title })
        assertTrue(container.database.records(user.id, HomeModule.TASKS).isEmpty()) // migrated rows are hidden from the generic form

        // Signing in again does not duplicate anything.
        runBlocking { container.auth.signIn(email, password) }
        assertEquals(3, s.list(T.txn).size)
    }

    // ───── Household setup ─────

    @Test fun newHouseholdIsSeededAndScoped() {
        registerFresh()
        val s = c.store
        assertEquals(2, s.list(T.account).size)
        assertTrue(s.list(T.category).any { it.name == "Mercado" && it.kind == CategoryKind.EXPENSE })
        assertEquals(5, s.list(T.location).size)
        assertEquals(1, s.list(T.list).size)
        // Local sessions never write to the outbox.
        assertEquals(0L, s.longQuery("SELECT COUNT(*) FROM sync_outbox"))
        assertTrue(s.longQuery("SELECT COUNT(*) FROM activity_log") > 0)
    }

    @Test fun englishHouseholdAndLanguageSwitchRenamesOnlyDefaults() {
        I18n.set(Lang.EN)
        val session = registerFresh()
        val s = c.store
        assertTrue(s.list(T.category).any { it.name == "Groceries" && it.kind == CategoryKind.EXPENSE })
        assertEquals(setOf("Cash", "Savings"), s.list(T.account).map { it.name }.toSet())
        assertEquals("Ana's home", c.households.household()!!.name)
        val custom = c.finance.categories(CategoryKind.EXPENSE).first { it.name == "Groceries" }.copy(id = com.homeos.homeos.core.newId(), name = "Mascotas", isDefault = false)
        s.save(T.category, custom)

        c.setLanguage(Lang.ES)
        assertEquals(Lang.ES, c.language.lang)
        assertEquals(Lang.ES, c.language.dataLangFor(session.householdId))
        assertTrue(s.list(T.category).any { it.name == "Mercado" })
        assertFalse(s.list(T.category).any { it.name == "Groceries" })
        assertTrue(s.list(T.category).any { it.name == "Mascotas" }) // the user's own name is kept
        assertEquals(setOf("Efectivo", "Ahorros"), s.list(T.account).map { it.name }.toSet())
        assertTrue(s.list(T.location).any { it.name == "Despensa" })
        assertEquals("Mercado", c.shopping.defaultList().name)
        assertEquals("Hogar de Ana", c.households.household()!!.name)
        // Automations still find the default category after the rename.
        val list = c.shopping.defaultList()
        c.shopping.addItem(list.id, "Pan", 1000, "un", estimatedMinor = 3_000_00)
        c.shopping.togglePurchased(c.store.list(T.item).first { it.listId == list.id }, 3_000_00)
        val cash = c.finance.accounts().first { it.type == AccountType.CASH }
        val expense = c.shopping.closeList(list.id, createExpense = true, accountId = cash.id, categoryId = null, addToInventory = false).expense!!
        assertTrue(Defaults.GROCERIES.matches(c.finance.categories().first { it.id == expense.categoryId }.name))
    }

    // ───── A1 + A2: shopping ↔ inventory ↔ finance ─────

    @Test fun closingShoppingListCreatesExpenseAndStockAndLowStockRefills() {
        registerFresh()
        val cash = c.finance.accounts().first { it.type == AccountType.CASH }
        val list = c.shopping.defaultList()
        val milk = c.shopping.addItem(list.id, "Leche", 2000, "un", estimatedMinor = 4_500_00)
        c.shopping.addItem(list.id, "Pan", 1000, "un")
        assertEquals(9_000_00L, c.shopping.lineEstimate(milk))
        // Adding the same product again accumulates quantity.
        c.shopping.addItem(list.id, "leche", 1000, "un")
        assertEquals(3000L, c.store.get(T.item, milk.id)!!.quantityMilli)

        c.shopping.togglePurchased(c.store.get(T.item, milk.id)!!, 13_200_00)
        val result = c.shopping.closeList(list.id, createExpense = true, accountId = cash.id, categoryId = null, addToInventory = true)

        val expense = result.expense!!
        assertEquals(13_200_00L, expense.amountMinor)
        assertEquals(list.id, expense.shoppingListId)
        assertEquals("Mercado", c.finance.categories().first { it.id == expense.categoryId }.name)
        val milkProduct = c.inventory.products().single { it.name == "Leche" }
        assertEquals(3000L, c.inventory.available(milkProduct.id, "un"))
        assertEquals(ListStatus.COMPLETED, c.shopping.list(list.id)!!.status)
        // The pending "Pan" moved to a new active list.
        val active = c.shopping.lists(includeDone = false)
        assertEquals(1, active.size); assertEquals(1, active.single().pending)

        // A2: minimum above stock → suggested with the missing quantity.
        val row = c.inventory.stock().single { it.product.id == milkProduct.id }
        c.inventory.saveItem(row.item.copy(minQuantityMilli = 5000))
        val low = c.inventory.lowStock()
        assertEquals(1, low.size)
        assertEquals(1, c.shopping.addLowStock(active.single().list.id, low))
        assertEquals(0, c.shopping.addLowStock(active.single().list.id, low)) // not twice
        val refill = c.shopping.items(active.single().list.id).single { it.productId == milkProduct.id }
        assertEquals(2000L, refill.quantityMilli); assertEquals(ItemOrigin.LOW_STOCK, refill.origin)

        // Consuming more than available clamps at zero and records movements.
        assertEquals(-3000L, c.inventory.adjust(row.item.id, -10_000, MovementReason.CONSUME))
        assertEquals(0L, c.inventory.available(milkProduct.id, "un"))
        assertTrue(c.inventory.movements(row.item.id).size >= 2)
    }

    // ───── A3 + A5: bills and budgets ─────

    @Test fun payingBillCreatesExpenseAdvancesWithoutDriftAndUpdatesReminder() {
        registerFresh()
        val cash = c.finance.accounts().first { it.type == AccountType.CASH }
        val bill = c.finance.saveBill(Bill(householdId = c.store.hid, name = "Arriendo", expectedAmountMinor = 1_200_000_00,
            recurrenceRule = "FREQ=MONTHLY;BYMONTHDAY=31", nextDueOn = "2027-01-31"))
        assertNotNull(c.reminders.forSource(SourceType.BILL, bill.id))

        val t1 = c.finance.payBill(bill.id, 1_200_000_00, java.time.LocalDate.parse("2027-01-30"), cash.id)
        assertEquals(bill.id, t1.billId); assertEquals("2027-01-31", t1.billDueOn)
        assertEquals("2027-02-28", c.store.get(T.bill, bill.id)!!.nextDueOn)
        c.finance.payBill(bill.id, 1_200_000_00, java.time.LocalDate.parse("2027-02-27"), cash.id)
        assertEquals("2027-03-31", c.store.get(T.bill, bill.id)!!.nextDueOn)

        // The reminder follows the bill: 2 days before the new due date at 09:00.
        val reminder = c.reminders.forSource(SourceType.BILL, bill.id)!!
        assertEquals(java.time.LocalDate.parse("2027-03-29"), Dates.dateOf(reminder.remindAt))

        // One-off bill becomes inactive after payment.
        val once = c.finance.saveBill(Bill(householdId = c.store.hid, name = "SOAT", nextDueOn = "2027-05-01"))
        c.finance.payBill(once.id, 500_000_00, java.time.LocalDate.parse("2027-04-20"), cash.id)
        assertFalse(c.store.get(T.bill, once.id)!!.active)
        assertThrows(IllegalArgumentException::class.java) { c.finance.payBill(once.id, 1, java.time.LocalDate.parse("2027-04-21"), cash.id) }

        // A5: budget usage.
        val month = Dates.month()
        val market = c.finance.categories(CategoryKind.EXPENSE).first { it.name == "Mercado" }
        c.finance.saveBudget(market.id, month, 100_000_00)
        c.finance.saveBudget(market.id, month, 200_000_00) // updates, does not duplicate
        c.finance.saveTransaction(Txn(householdId = c.store.hid, type = TxnType.EXPENSE, amountMinor = 170_000_00, accountId = cash.id, categoryId = market.id, occurredOn = Dates.today().toString()))
        val usage = c.finance.budgetUsage(month).single()
        assertEquals(0.85f, usage.ratio, 0.001f)
        assertEquals(1, c.finance.copyBudgetsFromPrevious(YearMonth.parse(month).plusMonths(1).toString()))

        // Transfers move money between accounts without counting as income/expense.
        val savings = c.finance.accounts().first { it.type == AccountType.SAVINGS }
        c.finance.saveTransaction(Txn(householdId = c.store.hid, type = TxnType.TRANSFER, amountMinor = 50_000_00, accountId = cash.id, toAccountId = savings.id, occurredOn = Dates.today().toString()))
        assertEquals(50_000_00L, c.finance.balances().single { it.account.id == savings.id }.balanceMinor)
        assertEquals(0L, c.finance.monthSummary(month).incomeMinor)
    }

    // ───── A4: recurring tasks ─────

    @Test fun completingRecurringTaskSchedulesNextOccurrence() {
        registerFresh()
        val today = Dates.today()
        val task = c.tasks.save(HomeTask(householdId = c.store.hid, title = "Sacar la basura", dueOn = today.toString(), recurrenceRule = "FREQ=WEEKLY"), remind = true)
        assertTrue(c.tasks.hasReminder(task.id))
        val next = c.tasks.complete(task.id)!!
        assertEquals(today.plusWeeks(1).toString(), next.dueOn)
        assertEquals(task.id, next.seriesId)
        assertEquals(TaskStatus.DONE, c.store.get(T.task, task.id)!!.status)
        assertFalse(c.tasks.hasReminder(task.id))
        assertTrue(c.tasks.hasReminder(next.id))
        assertNull(c.tasks.complete(c.tasks.save(HomeTask(householdId = c.store.hid, title = "Una vez"), remind = false).id))
    }

    // ───── A6 + A7: meals ─────

    @Test fun mealPlanFeedsShoppingAndCookingConsumesInventory() {
        registerFresh()
        val recipe = c.meals.saveRecipe(Recipe(householdId = c.store.hid, name = "Arepas", servings = 2))
        c.meals.addIngredient(recipe.id, "Harina de maíz", 500_000, "g")
        c.meals.addIngredient(recipe.id, "Queso", 200_000, "g", optional = true)
        val today = Dates.today()
        val meal = c.meals.saveMeal(MealPlanEntry(householdId = c.store.hid, plannedOn = today.toString(), slot = MealSlot.BREAKFAST, recipeId = recipe.id, servings = 4))

        val needs = c.meals.needs(today, today)
        assertEquals(1, needs.size) // optional ingredient excluded
        assertEquals(1_000_000L, needs.single().neededMilli)
        val list = c.shopping.defaultList()
        assertEquals(1, c.meals.addMissingToList(list.id, today, today))
        assertEquals(ItemOrigin.MEAL_PLAN, c.shopping.items(list.id).single().origin)

        val flour = c.inventory.products().single { it.name == "Harina de maíz" }
        c.inventory.addStock(flour.id, 1_500_000, "g", MovementReason.PURCHASE)
        assertTrue(c.meals.cookableNow().any { it.id == recipe.id })
        assertEquals(1, c.meals.cook(meal.id))
        assertEquals(500_000L, c.inventory.available(flour.id, "g"))
        assertEquals(MealStatus.COOKED, c.store.get(T.meal, meal.id)!!.status)
    }

    // ───── A8 + calendar + reports ─────

    @Test fun resolvedRepairCreatesSingleExpenseAndAgendaAggregatesModules() {
        registerFresh()
        val cash = c.finance.accounts().first { it.type == AccountType.CASH }
        val repair = c.maintenance.saveRepair(Repair(householdId = c.store.hid, title = "Fuga lavaplatos", reportedOn = Dates.today().toString(),
            status = RepairStatus.RESOLVED, costMinor = 80_000_00, provider = "Plomero"), cash.id)
        c.maintenance.saveRepair(repair.copy(costMinor = 90_000_00), cash.id)
        val txns = c.store.list(T.txn, "source_type = 'REPAIR'")
        assertEquals(1, txns.size); assertEquals(90_000_00L, txns.single().amountMinor)

        val today = Dates.today()
        c.tasks.save(HomeTask(householdId = c.store.hid, title = "Barrer", dueOn = today.plusDays(1).toString()), remind = false)
        c.finance.saveBill(Bill(householdId = c.store.hid, name = "Gas", nextDueOn = today.plusDays(2).toString(), recurrenceRule = "FREQ=MONTHLY"))
        c.home.saveWaste(WasteSchedule(householdId = c.store.hid, wasteType = WasteType.RECYCLABLE, recurrenceRule = "FREQ=DAILY", anchorOn = today.toString(), collectionTime = "23:59"))
        val agenda = c.calendar.agenda(today, today.plusDays(6))
        assertTrue(agenda.any { it.title == "Barrer" })
        assertTrue(agenda.any { it.title == "Pagar Gas" })
        assertEquals(7, agenda.count { it.title.startsWith("Recolección") })

        val report = c.reports.build(YearMonth.now(Dates.zone))
        assertEquals(90_000_00L, report.repairsSpentMinor)
        assertTrue(c.reports.toText(report, "Casa").contains("Mantenimiento y reparaciones"))
        assertTrue(c.dashboard.load().upcoming.isNotEmpty())
    }

    // ───── Outbox (cloud sessions) and soft delete ─────

    @Test fun cloudSessionWritesLatestStateToOutboxAndSoftDeletes() {
        val local = registerFresh()
        c.sessions.set(local.copy(cloud = true)) // simulate a Firebase session on the same household
        val task = c.tasks.save(HomeTask(householdId = c.store.hid, title = "Regar plantas"), remind = false)
        c.tasks.save(task.copy(title = "Regar las plantas"), remind = false)
        val rows = c.store.query("SELECT payload FROM sync_outbox WHERE collection = 'tasks' AND entity_id = ?", listOf(task.id)) { it.getString(0) }
        assertEquals(1, rows.size)
        val payload = JSONObject(rows.single())
        assertEquals("Regar las plantas", payload.getString("title"))
        assertEquals(c.store.hid, payload.getString("household_id"))
        assertEquals(2, payload.getInt("version"))

        c.tasks.delete(task.id)
        assertNull(c.store.get(T.task, task.id))
        val deleted = JSONObject(c.store.query("SELECT payload FROM sync_outbox WHERE collection = 'tasks' AND entity_id = ?", listOf(task.id)) { it.getString(0) }.single())
        assertFalse(deleted.isNull("deleted_at"))
        assertTrue(c.store.longQuery("SELECT COUNT(*) FROM sync_outbox WHERE collection = 'activity'") > 0)
    }
}
