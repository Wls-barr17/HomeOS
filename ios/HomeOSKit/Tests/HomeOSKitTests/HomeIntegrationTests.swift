import XCTest
@testable import HomeOSKit

final class RecordingNotifier: Notifier {
    var alerts: [(title: String, body: String, target: String?)] = []
    func alert(title: String, body: String, target: String?) { alerts.append((title, body, target)) }
}

/// Port of Android's HomeIntegrationTest: household setup and the cross-module automations on a real SQLite database.
/// (The v1 → v2 migration test is Android-only: iOS has no v1 data.)
final class HomeIntegrationTests: XCTestCase {
    private var c: HomeContainer!
    private var suite = ""
    private var files: URL!

    override func setUp() {
        suite = "homeos-it-\(UUID().uuidString)"
        files = FileManager.default.temporaryDirectory.appendingPathComponent("homeos-it-\(UUID().uuidString)", isDirectory: true)
        // The automation assertions below read Spanish titles; the English path has its own test.
        I18n.shared.set(.es)
    }

    override func tearDown() {
        c = nil
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: files)
        I18n.shared.set(.en)
        Money.setCurrency(nil)
    }

    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private func d(_ s: String) -> LocalDate { LocalDate.parse(s)! }

    @discardableResult
    private func open(notifier: Notifier? = nil) throws -> HomeContainer {
        c = try HomeContainer(databasePath: ":memory:", defaults: defaults, filesDirectory: files, notifier: notifier)
        return c
    }

    @discardableResult
    private func registerFresh(notifier: Notifier? = nil) async throws -> Session {
        try await open(notifier: notifier).auth.register(name: "Ana Prueba", email: "ana-\(UUID().uuidString.prefix(8))@homeos.local", password: "ClaveSegura2026")
    }

    // MARK: Household setup

    @MainActor func testNewHouseholdIsSeededAndScoped() async throws {
        let session = try await registerFresh()
        XCTAssertFalse(session.cloud)
        let s = c.store
        XCTAssertEqual(try s.list(Account.self).count, 2)
        XCTAssertTrue(try s.list(HomeOSKit.Category.self).contains { $0.name == "Mercado" && $0.kind == .EXPENSE })
        XCTAssertEqual(try s.list(StorageLocation.self).count, 5)
        XCTAssertEqual(try s.list(ShoppingList.self).count, 1)
        // Local sessions never write to the outbox.
        XCTAssertEqual(try s.scalar("SELECT COUNT(*) FROM sync_outbox"), 0)
        XCTAssertGreaterThan(try s.scalar("SELECT COUNT(*) FROM activity_log"), 0)
        XCTAssertEqual(try c.households.members().map(\.userKey), [session.userKey])
    }

    @MainActor func testEnglishHouseholdAndLanguageSwitchRenamesOnlyDefaults() async throws {
        I18n.shared.set(.en)
        let session = try await registerFresh()
        let s = c.store
        XCTAssertTrue(try s.list(HomeOSKit.Category.self).contains { $0.name == "Groceries" && $0.kind == .EXPENSE })
        XCTAssertEqual(Set(try s.list(Account.self).map(\.name)), ["Cash", "Savings"])
        XCTAssertEqual(try c.households.household()?.name, "Ana's home")
        var custom = try c.finance.categories(.EXPENSE).first { $0.name == "Groceries" }!
        custom.id = newId(); custom.name = "Mascotas"; custom.isDefault = false
        try s.save(custom)

        try c.setLanguage(.es)
        XCTAssertEqual(c.language.lang, .es)
        XCTAssertEqual(I18n.lang, .es)
        XCTAssertEqual(c.language.dataLangFor(session.householdId), .es)
        let cats = try s.list(HomeOSKit.Category.self)
        XCTAssertTrue(cats.contains { $0.name == "Mercado" })
        XCTAssertFalse(cats.contains { $0.name == "Groceries" })
        XCTAssertTrue(cats.contains { $0.name == "Mascotas" }) // the user's own name is kept
        XCTAssertEqual(Set(try s.list(Account.self).map(\.name)), ["Efectivo", "Ahorros"])
        XCTAssertTrue(try s.list(StorageLocation.self).contains { $0.name == "Despensa" })
        XCTAssertEqual(try c.shopping.defaultList().name, "Mercado")
        XCTAssertEqual(try c.households.household()?.name, "Hogar de Ana")
        // Automations still find the default category after the rename.
        let list = try c.shopping.defaultList()
        try c.shopping.addItem(list.id, "Pan", 1000, "un", estimatedMinor: 3_000_00)
        try c.shopping.togglePurchased(try c.store.list(ShoppingItem.self).first { $0.listId == list.id }!, actualMinor: 3_000_00)
        let cash = try c.finance.accounts().first { $0.type == .CASH }!
        let expense = try c.shopping.closeList(list.id, createExpense: true, accountId: cash.id, categoryId: nil, addToInventory: false).expense!
        XCTAssertTrue(Defaults.GROCERIES.matches(try c.finance.categories().first { $0.id == expense.categoryId }?.name))
    }

    // MARK: A1 + A2: shopping ↔ inventory ↔ finance

    @MainActor func testClosingShoppingListCreatesExpenseAndStockAndLowStockRefills() async throws {
        try await registerFresh()
        let cash = try c.finance.accounts().first { $0.type == .CASH }!
        let list = try c.shopping.defaultList()
        let milk = try c.shopping.addItem(list.id, "Leche", 2000, "un", estimatedMinor: 4_500_00)
        try c.shopping.addItem(list.id, "Pan", 1000, "un")
        XCTAssertEqual(c.shopping.lineEstimate(milk), 9_000_00)
        // Adding the same product again accumulates quantity.
        try c.shopping.addItem(list.id, "leche", 1000, "un")
        XCTAssertEqual(try c.store.get(ShoppingItem.self, milk.id)?.quantityMilli, 3000)

        try c.shopping.togglePurchased(try c.store.get(ShoppingItem.self, milk.id)!, actualMinor: 13_200_00)
        let result = try c.shopping.closeList(list.id, createExpense: true, accountId: cash.id, categoryId: nil, addToInventory: true)

        let expense = try XCTUnwrap(result.expense)
        XCTAssertEqual(expense.amountMinor, 13_200_00)
        XCTAssertEqual(expense.shoppingListId, list.id)
        XCTAssertEqual(try c.finance.categories().first { $0.id == expense.categoryId }?.name, "Mercado")
        let milkProduct = try c.inventory.products().first { $0.name == "Leche" }!
        XCTAssertEqual(try c.inventory.products().filter { $0.name.lowercased() == "leche" }.count, 1)
        XCTAssertEqual(try c.inventory.available(milkProduct.id, "un"), 3000)
        XCTAssertEqual(try c.shopping.list(list.id)?.status, .COMPLETED)
        // The pending "Pan" moved to a new active list.
        let active = try c.shopping.lists(includeDone: false)
        XCTAssertEqual(active.count, 1)
        XCTAssertEqual(active.first?.pending, 1)

        // A2: minimum above stock → suggested with the missing quantity.
        var row = try c.inventory.stock().first { $0.product.id == milkProduct.id }!.item
        row.minQuantityMilli = 5000
        try c.inventory.saveItem(row)
        let low = try c.inventory.lowStock()
        XCTAssertEqual(low.count, 1)
        XCTAssertEqual(try c.shopping.addLowStock(active[0].list.id, low), 1)
        XCTAssertEqual(try c.shopping.addLowStock(active[0].list.id, low), 0) // not twice
        let refill = try c.shopping.items(active[0].list.id).first { $0.productId == milkProduct.id }!
        XCTAssertEqual(refill.quantityMilli, 2000)
        XCTAssertEqual(refill.origin, .LOW_STOCK)

        // Consuming more than available clamps at zero and records movements.
        XCTAssertEqual(try c.inventory.adjust(row.id, -10_000, .CONSUME), -3000)
        XCTAssertEqual(try c.inventory.available(milkProduct.id, "un"), 0)
        XCTAssertGreaterThanOrEqual(try c.inventory.movements(row.id).count, 2)
    }

    // MARK: A3 + A5: bills and budgets

    @MainActor func testPayingBillCreatesExpenseAdvancesWithoutDriftAndUpdatesReminder() async throws {
        try await registerFresh()
        let hid = try c.store.hid
        let cash = try c.finance.accounts().first { $0.type == .CASH }!
        let bill = try c.finance.saveBill(Bill(householdId: hid, name: "Arriendo", expectedAmountMinor: 1_200_000_00,
                                               recurrenceRule: "FREQ=MONTHLY;BYMONTHDAY=31", nextDueOn: "2027-01-31"))
        XCTAssertNotNil(try c.reminders.forSource(.BILL, bill.id))

        let t1 = try c.finance.payBill(bill.id, amountMinor: 1_200_000_00, paidOn: d("2027-01-30"), accountId: cash.id)
        XCTAssertEqual(t1.billId, bill.id)
        XCTAssertEqual(t1.billDueOn, "2027-01-31")
        XCTAssertEqual(try c.store.get(Bill.self, bill.id)?.nextDueOn, "2027-02-28")
        try c.finance.payBill(bill.id, amountMinor: 1_200_000_00, paidOn: d("2027-02-27"), accountId: cash.id)
        XCTAssertEqual(try c.store.get(Bill.self, bill.id)?.nextDueOn, "2027-03-31")

        // The reminder follows the bill: 2 days before the new due date at 09:00.
        let reminder = try XCTUnwrap(try c.reminders.forSource(.BILL, bill.id))
        XCTAssertEqual(Dates.dateOf(reminder.remindAt), d("2027-03-29"))
        XCTAssertEqual(Dates.timeOf(reminder.remindAt), LocalTime(9, 0))

        // One-off bill becomes inactive after payment.
        let once = try c.finance.saveBill(Bill(householdId: hid, name: "SOAT", nextDueOn: "2027-05-01"))
        try c.finance.payBill(once.id, amountMinor: 500_000_00, paidOn: d("2027-04-20"), accountId: cash.id)
        XCTAssertEqual(try c.store.get(Bill.self, once.id)?.active, false)
        XCTAssertThrowsError(try c.finance.payBill(once.id, amountMinor: 1, paidOn: d("2027-04-21"), accountId: cash.id))

        // A5: budget usage.
        let month = Dates.month()
        let market = try c.finance.categories(.EXPENSE).first { $0.name == "Mercado" }!
        try c.finance.saveBudget(market.id, month, 100_000_00)
        try c.finance.saveBudget(market.id, month, 200_000_00) // updates, does not duplicate
        try c.finance.saveTransaction(Txn(householdId: hid, type: .EXPENSE, amountMinor: 170_000_00, accountId: cash.id, categoryId: market.id, occurredOn: Dates.today().iso))
        let usage = try c.finance.budgetUsage(month)
        XCTAssertEqual(usage.count, 1)
        XCTAssertEqual(usage[0].ratio, 0.85, accuracy: 0.001)
        XCTAssertEqual(try c.finance.copyBudgetsFromPrevious(YearMonth.parse(month)!.plus(1).description), 1)

        // Transfers move money between accounts without counting as income/expense.
        let savings = try c.finance.accounts().first { $0.type == .SAVINGS }!
        try c.finance.saveTransaction(Txn(householdId: hid, type: .TRANSFER, amountMinor: 50_000_00, accountId: cash.id, toAccountId: savings.id, occurredOn: Dates.today().iso))
        XCTAssertEqual(try c.finance.balances().first { $0.account.id == savings.id }?.balanceMinor, 50_000_00)
        XCTAssertEqual(try c.finance.monthSummary(month).incomeMinor, 0)
    }

    // MARK: A4: recurring tasks

    @MainActor func testCompletingRecurringTaskSchedulesNextOccurrence() async throws {
        try await registerFresh()
        let hid = try c.store.hid
        let today = Dates.today()
        let task = try c.tasks.save(HomeTask(householdId: hid, title: "Sacar la basura", dueOn: today.iso, recurrenceRule: "FREQ=WEEKLY"), remind: true)
        XCTAssertTrue(try c.tasks.hasReminder(task.id))
        let next = try XCTUnwrap(try c.tasks.complete(task.id))
        XCTAssertEqual(next.dueOn, today.plusDays(7).iso)
        XCTAssertEqual(next.seriesId, task.id)
        XCTAssertEqual(try c.store.get(HomeTask.self, task.id)?.status, .DONE)
        XCTAssertFalse(try c.tasks.hasReminder(task.id))
        XCTAssertTrue(try c.tasks.hasReminder(next.id))
        XCTAssertNil(try c.tasks.complete(try c.tasks.save(HomeTask(householdId: hid, title: "Una vez"), remind: false).id))
    }

    // MARK: A6 + A7: meals

    @MainActor func testMealPlanFeedsShoppingAndCookingConsumesInventory() async throws {
        try await registerFresh()
        let hid = try c.store.hid
        let recipe = try c.meals.saveRecipe(Recipe(householdId: hid, name: "Arepas", servings: 2))
        try c.meals.addIngredient(recipe.id, "Harina de maíz", 500_000, "g")
        try c.meals.addIngredient(recipe.id, "Queso", 200_000, "g", optional: true)
        let today = Dates.today()
        let meal = try c.meals.saveMeal(MealPlanEntry(householdId: hid, plannedOn: today.iso, slot: .BREAKFAST, recipeId: recipe.id, servings: 4))

        let needs = try c.meals.needs(today, today)
        XCTAssertEqual(needs.count, 1) // optional ingredient excluded
        XCTAssertEqual(needs.first?.neededMilli, 1_000_000)
        let list = try c.shopping.defaultList()
        XCTAssertEqual(try c.meals.addMissingToList(list.id, today, today), 1)
        XCTAssertEqual(try c.shopping.items(list.id).map(\.origin), [.MEAL_PLAN])

        let flour = try c.inventory.products().first { $0.name == "Harina de maíz" }!
        try c.inventory.addStock(flour.id, 1_500_000, "g", .PURCHASE)
        XCTAssertTrue(try c.meals.cookableNow().contains { $0.id == recipe.id })
        XCTAssertEqual(try c.meals.cook(meal.id), 1)
        XCTAssertEqual(try c.inventory.available(flour.id, "g"), 500_000)
        XCTAssertEqual(try c.store.get(MealPlanEntry.self, meal.id)?.status, .COOKED)
    }

    // MARK: A8 + calendar + reports

    @MainActor func testResolvedRepairCreatesSingleExpenseAndAgendaAggregatesModules() async throws {
        try await registerFresh()
        let hid = try c.store.hid
        let cash = try c.finance.accounts().first { $0.type == .CASH }!
        var repair = try c.maintenance.saveRepair(Repair(householdId: hid, title: "Fuga lavaplatos", status: .RESOLVED, reportedOn: Dates.today().iso,
                                                         provider: "Plomero", costMinor: 80_000_00), accountId: cash.id)
        repair.costMinor = 90_000_00
        try c.maintenance.saveRepair(repair, accountId: cash.id)
        let txns = try c.store.list(Txn.self, "source_type = 'REPAIR'")
        XCTAssertEqual(txns.count, 1)
        XCTAssertEqual(txns.first?.amountMinor, 90_000_00)

        let today = Dates.today()
        try c.tasks.save(HomeTask(householdId: hid, title: "Barrer", dueOn: today.plusDays(1).iso), remind: false)
        try c.finance.saveBill(Bill(householdId: hid, name: "Gas", recurrenceRule: "FREQ=MONTHLY", nextDueOn: today.plusDays(2).iso))
        try c.home.saveWaste(WasteSchedule(householdId: hid, wasteType: .RECYCLABLE, recurrenceRule: "FREQ=DAILY", anchorOn: today.iso, collectionTime: "23:59"))
        let agenda = try c.calendar.agenda(today, today.plusDays(6))
        XCTAssertTrue(agenda.contains { $0.title == "Barrer" })
        XCTAssertTrue(agenda.contains { $0.title == "Pagar Gas" })
        XCTAssertEqual(agenda.filter { $0.title.hasPrefix("Recolección") }.count, 7)
        XCTAssertEqual(agenda.map(\.date), agenda.map(\.date).sorted())

        let report = try c.reports.build(today.yearMonth)
        XCTAssertEqual(report.repairsSpentMinor, 90_000_00)
        XCTAssertTrue(c.reports.toText(report, householdName: "Casa").contains("Mantenimiento y reparaciones"))
        XCTAssertFalse(try c.dashboard.load().upcoming.isEmpty)
    }

    // MARK: Outbox (cloud sessions) and soft delete

    @MainActor func testCloudSessionWritesLatestStateToOutboxAndSoftDeletes() async throws {
        let local = try await registerFresh()
        // Simulate a cloud session on the same household.
        c.sessions.set(Session(userKey: local.userKey, name: local.name, email: local.email, householdId: local.householdId, cloud: true, localUserId: local.localUserId))
        let hid = try c.store.hid
        var task = try c.tasks.save(HomeTask(householdId: hid, title: "Regar plantas"), remind: false)
        task.title = "Regar las plantas"
        try c.tasks.save(task, remind: false)
        func payloads() throws -> [[String: Any]] {
            try c.store.query("SELECT payload FROM sync_outbox WHERE collection = 'tasks' AND entity_id = ?", [task.id]).map {
                try JSONSerialization.jsonObject(with: Data($0.s("payload").utf8)) as! [String: Any]
            }
        }
        let rows = try payloads()
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0]["title"] as? String, "Regar las plantas")
        XCTAssertEqual(rows[0]["household_id"] as? String, hid)
        XCTAssertEqual((rows[0]["version"] as? NSNumber)?.intValue, 2)

        try c.tasks.delete(task.id)
        XCTAssertNil(try c.store.get(HomeTask.self, task.id))
        let deleted = try payloads()
        XCTAssertEqual(deleted.count, 1)
        XCTAssertFalse(deleted[0]["deleted_at"] is NSNull)
        XCTAssertNotNil(deleted[0]["deleted_at"])
        XCTAssertGreaterThan(try c.store.scalar("SELECT COUNT(*) FROM sync_outbox WHERE collection = 'activity'"), 0)
    }

    // MARK: iOS-specific: accounts, sessions, prefs, records, reminders, documents, daily checks

    @MainActor func testLocalAccountsSessionsAndPrefs() async throws {
        let email = "luis-\(UUID().uuidString.prefix(8))@homeos.local"
        let session = try await open().auth.register(name: "Luis Prueba", email: email, password: "ClaveSegura2026")
        XCTAssertTrue(session.userKey.hasPrefix("local:"))
        XCTAssertFalse(c.auth.usesCloud)
        // The session survives a restart (same defaults).
        XCTAssertEqual(SessionManager(defaults: defaults).current, session)
        do { _ = try await c.auth.register(name: "Luis Otro", email: email.uppercased(), password: "ClaveSegura2026"); XCTFail("duplicate email") }
        catch { XCTAssertEqual(error.localizedDescription, "Ya existe una cuenta con ese correo en este dispositivo.") }
        do { _ = try await c.auth.signIn(email: email, password: "otra-clave-123"); XCTFail("wrong password") }
        catch { XCTAssertEqual(error.localizedDescription, "Correo o contraseña incorrectos.") }
        do { _ = try await c.auth.register(name: "L", email: "x@y.co", password: "ClaveSegura2026"); XCTFail("short name") } catch {}
        do { try await c.auth.sendPasswordReset(email: email); XCTFail("no cloud") } catch {}

        c.signOut()
        XCTAssertNil(c.sessions.current)
        let again = try await c.auth.signIn(email: " \(email.uppercased()) ", password: "ClaveSegura2026")
        XCTAssertEqual(again.householdId, session.householdId)
        XCTAssertEqual(again.userKey, session.userKey)

        // Currency.
        try c.households.setCurrency("USD")
        XCTAssertEqual(Money.currency, "USD")
        XCTAssertThrowsError(try c.households.setCurrency("EUR"))
        c.onSessionStarted()
        XCTAssertEqual(c.language.dataLangFor(session.householdId), .en)

        // Dashboard prefs persist.
        c.dashboardPrefs.toggle("budgets")
        XCTAssertEqual(c.dashboardPrefs.hidden, ["budgets"])
        XCTAssertEqual(DashboardPrefs(defaults: defaults).hidden, ["budgets"])
        c.dashboardPrefs.toggle("budgets")
        XCTAssertTrue(c.dashboardPrefs.hidden.isEmpty)
    }

    @MainActor func testRecordsRemindersDocumentsAndDailyChecks() async throws {
        let notifier = RecordingNotifier()
        try await registerFresh(notifier: notifier)
        let hid = try c.store.hid

        // Generic records (habits, goals, avoided expenses).
        try c.records.saveRecord(HomeRecord(module: .habits, title: "  Caminar  "))
        var habit = try XCTUnwrap(try c.records.records(.habits).first)
        XCTAssertEqual(habit.title, "Caminar")
        habit.status = "Completado"
        try c.records.saveRecord(habit)
        XCTAssertEqual(try c.records.records(.habits).map(\.status), ["Completado"])
        XCTAssertTrue(try c.records.records(.goals).isEmpty)
        XCTAssertThrowsError(try c.records.saveRecord(HomeRecord(module: .goals, title: " ")))
        try c.records.deleteRecord(habit.id)
        XCTAssertTrue(try c.records.records(.habits).isEmpty)

        // Reminders to schedule: recurring ones in the past are projected forward.
        let now = Dates.nowMs()
        try c.reminders.save(Reminder(householdId: hid, title: "Agua", remindAt: now - 3 * 86_400_000, recurrenceRule: "FREQ=DAILY"))
        try c.reminders.save(Reminder(householdId: hid, title: "Viejo", remindAt: now - 3 * 86_400_000))
        try c.reminders.save(Reminder(householdId: hid, title: "Cita", remindAt: now + 3_600_000))
        let scheduled = try c.reminders.scheduled(from: now, limit: 10)
        XCTAssertEqual(Set(scheduled.map(\.title)), ["Agua", "Cita"])
        let water = scheduled.first { $0.title == "Agua" }!
        XCTAssertGreaterThan(water.remindAt, now)
        XCTAssertLessThanOrEqual(water.remindAt, now + 86_400_000)
        let cita = scheduled.first { $0.title == "Cita" }!
        try c.reminders.snooze(cita.id, minutes: 60)
        XCTAssertGreaterThan(try c.store.get(Reminder.self, cita.id)!.remindAt, now + 3_000_000)
        try c.reminders.complete(cita.id)
        XCTAssertEqual(try c.store.get(Reminder.self, cita.id)?.active, false)

        // Task reminder "done" completes the task.
        let task = try c.tasks.save(HomeTask(householdId: hid, title: "Pagar luz", dueOn: Dates.today().plusDays(1).iso), remind: true)
        let taskReminder = try XCTUnwrap(try c.reminders.forSource(.TASK, task.id))
        try c.tasks.completeFromReminder(taskReminder.id)
        XCTAssertEqual(try c.store.get(HomeTask.self, task.id)?.status, .DONE)

        // Documents are copied into the files directory.
        let src = FileManager.default.temporaryDirectory.appendingPathComponent("factura-\(UUID().uuidString).pdf")
        try Data("%PDF-1.4 test".utf8).write(to: src)
        defer { try? FileManager.default.removeItem(at: src) }
        let doc = try c.documents.importFile(src, title: "", type: .INVOICE, issuedOn: nil, expiresOn: Dates.today().plusDays(10).iso, linkedType: nil, linkedId: nil)
        XCTAssertEqual(doc.title, src.lastPathComponent)
        XCTAssertEqual(doc.mimeType, "application/pdf")
        XCTAssertEqual(doc.sizeBytes, 13)
        let stored = try XCTUnwrap(c.documents.file(doc))
        XCTAssertTrue(stored.path.hasPrefix(files.path))
        XCTAssertEqual(try c.documents.expiring().map(\.id), [doc.id])
        XCTAssertTrue(try c.dashboard.load().alerts.contains { $0.target == "documents" })
        try c.documents.delete(doc)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stored.path))
        XCTAssertTrue(try c.documents.documents().isEmpty)

        // Budget alerts go to the notifier.
        let cash = try c.finance.accounts().first { $0.type == .CASH }!
        let market = try c.finance.categories(.EXPENSE).first { $0.name == "Mercado" }!
        try c.finance.saveBudget(market.id, Dates.month(), 100_000_00)
        try c.finance.saveTransaction(Txn(householdId: hid, type: .EXPENSE, amountMinor: 100_000_00, accountId: cash.id, categoryId: market.id, occurredOn: Dates.today().iso))
        XCTAssertEqual(notifier.alerts.last?.title, "Presupuesto excedido")
        XCTAssertEqual(notifier.alerts.last?.target, "finance")

        // Daily checks: low stock.
        let rice = try c.inventory.productNamed("Arroz")
        try c.inventory.addStock(rice.id, 1000, "un", .PURCHASE)
        var item = try c.inventory.stock().first { $0.product.id == rice.id }!.item
        item.minQuantityMilli = 2000
        try c.inventory.saveItem(item)
        notifier.alerts.removeAll()
        try c.runDailyChecks()
        XCTAssertEqual(notifier.alerts.first?.title, "Revisa tu inventario")
        XCTAssertEqual(notifier.alerts.first?.body, "1 con bajo inventario")
        XCTAssertEqual(notifier.alerts.first?.target, "inventory")
    }
}
