import Foundation

public struct MonthSummary: Equatable, Sendable {
    public var incomeMinor: Int64 = 0, expenseMinor: Int64 = 0
    public init(incomeMinor: Int64 = 0, expenseMinor: Int64 = 0) { self.incomeMinor = incomeMinor; self.expenseMinor = expenseMinor }
    public var balanceMinor: Int64 { incomeMinor - expenseMinor }
}

public struct BudgetUsage: Equatable, Identifiable, Sendable {
    public let budget: Budget, category: FinanceCategory?, spentMinor: Int64
    public var id: String { budget.id }
    public var ratio: Double { budget.limitMinor == 0 ? 0 : Double(spentMinor) / Double(budget.limitMinor) }
}

public struct AccountBalance: Equatable, Identifiable, Sendable {
    public let account: Account, balanceMinor: Int64
    public var id: String { account.id }
}

public struct GoalProgress: Equatable, Identifiable, Sendable {
    public let goal: SavingsGoal, savedMinor: Int64
    public var id: String { goal.id }
    public var ratio: Double { min(max(Double(savedMinor) / Double(goal.targetMinor), 0), 1) }
}

public struct CategorySpend: Equatable, Sendable {
    public let category: FinanceCategory?, spentMinor: Int64
}

/// Percent shown in budget texts: `(ratio * 100).toInt()` on Android.
func percent(_ ratio: Double) -> Int { Int(ratio * 100) }

func noExpenseCategories() -> HomeError { .user(tr("No hay categorías de gasto.", "There are no expense categories.")) }

public final class FinanceService {
    let store: Store
    let reminders: ReminderService
    /// Budget alerts (title, body). The container routes them to the notifier with target "finance".
    public var alerts: ((String, String) -> Void)?
    public let tables: Set<String> = ["fin_transaction", "account", "category", "budget", "bill", "savings_goal"]

    public init(store: Store, reminders: ReminderService, alerts: ((String, String) -> Void)? = nil) {
        self.store = store; self.reminders = reminders; self.alerts = alerts
    }

    public func accounts(includeArchived: Bool = false) throws -> [Account] {
        try store.list(Account.self, includeArchived ? nil : "archived = 0", order: "name")
    }
    public func categories(_ kind: CategoryKind? = nil) throws -> [FinanceCategory] {
        try store.list(FinanceCategory.self, kind == nil ? "archived = 0" : "archived = 0 AND kind = '\(kind!.rawValue)'", order: "name")
    }
    /// Including archived ones, so old movements keep their label.
    public func allCategories() throws -> [FinanceCategory] { try store.list(FinanceCategory.self, order: "name") }
    public func transactions(_ month: String) throws -> [Txn] {
        try store.list(Txn.self, "substr(occurred_on, 1, 7) = ?", [month], order: "occurred_on DESC, created_at DESC")
    }
    public func bills(activeOnly: Bool = true) throws -> [Bill] { try store.list(Bill.self, activeOnly ? "active = 1" : nil, order: "next_due_on") }
    public func goals() throws -> [SavingsGoal] { try store.list(SavingsGoal.self, order: "name") }

    public func monthSummary(_ month: String) throws -> MonthSummary {
        var s = MonthSummary()
        let rows = try store.query(
            "SELECT type, SUM(amount_minor) AS total FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND substr(occurred_on,1,7) = ? GROUP BY type",
            [try store.hid, month])
        for r in rows {
            if r.s("type") == "INCOME" { s.incomeMinor = r.l("total") } else if r.s("type") == "EXPENSE" { s.expenseMinor = r.l("total") }
        }
        return s
    }

    public func spentByCategory(_ month: String) throws -> [CategorySpend] {
        let cats = Dictionary(try categories().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return try store.query(
            """
            SELECT category_id, SUM(amount_minor) s FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL
            AND type = 'EXPENSE' AND substr(occurred_on,1,7) = ? GROUP BY category_id ORDER BY s DESC
            """, [try store.hid, month]
        ).map { CategorySpend(category: $0.sn("category_id").flatMap { cats[$0] }, spentMinor: $0.l("s")) }
    }

    public func budgetUsage(_ month: String) throws -> [BudgetUsage] {
        let cats = Dictionary(try categories().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var spent: [String: Int64] = [:]
        for s in try spentByCategory(month) { if let id = s.category?.id { spent[id] = s.spentMinor } }
        return try store.list(Budget.self, "month = ?", [month])
            .map { BudgetUsage(budget: $0, category: cats[$0.categoryId], spentMinor: spent[$0.categoryId] ?? 0) }
            .sorted { $0.ratio > $1.ratio }
    }

    public func balances() throws -> [AccountBalance] {
        let hid = try store.hid
        return try accounts().map { a in
            let inflow = try store.scalar(
                "SELECT SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND ((type = 'INCOME' AND account_id = ?) OR (type = 'TRANSFER' AND to_account_id = ?))",
                [hid, a.id, a.id])
            let outflow = try store.scalar(
                "SELECT SUM(amount_minor) FROM fin_transaction WHERE household_id = ? AND deleted_at IS NULL AND type IN ('EXPENSE','TRANSFER') AND account_id = ?",
                [hid, a.id])
            return AccountBalance(account: a, balanceMinor: a.openingBalanceMinor + inflow - outflow)
        }
    }

    public func goalProgress() throws -> [GoalProgress] {
        var bal: [String: Int64] = [:]
        for b in try balances() { bal[b.account.id] = b.balanceMinor }
        return try goals().map { g in GoalProgress(goal: g, savedMinor: g.accountId.flatMap { bal[$0] } ?? 0) }
    }

    // MARK: Writes

    @discardableResult public func saveAccount(_ a: Account) throws -> Account { try store.save(a) }
    @discardableResult public func saveCategory(_ c: FinanceCategory) throws -> FinanceCategory { try store.save(c) }
    @discardableResult public func saveGoal(_ g: SavingsGoal) throws -> SavingsGoal { try store.save(g) }
    public func deleteGoal(_ id: String) throws { try store.softDelete("savings_goal", id) }

    public func deleteCategory(_ id: String) throws {
        try store.tx {
            // Categories stay referenced by history: archive instead of deleting when used.
            let used = try store.scalar("SELECT COUNT(*) FROM fin_transaction WHERE category_id = ? AND deleted_at IS NULL", [id]) > 0
            guard var c = try store.get(FinanceCategory.self, id) else { return }
            if used {
                c.archived = true
                try store.save(c, activity: tr("Categoría archivada: \(c.name)", "Category archived: \(c.name)"))
            } else {
                try store.softDelete("category", id)
            }
        }
    }

    public func archiveAccount(_ id: String) throws {
        try store.tx {
            guard var a = try store.get(Account.self, id) else { return }
            a.archived = true
            try store.save(a, activity: tr("Cuenta archivada: \(a.name)", "Account archived: \(a.name)"))
        }
    }

    /// Saves a movement and checks the category budget (A5).
    @discardableResult
    public func saveTransaction(_ t: Txn) throws -> Txn {
        try store.tx {
            try require(t.amountMinor > 0, tr("El valor debe ser mayor que cero.", "The amount must be greater than zero."))
            if t.type == .TRANSFER {
                try require(t.toAccountId != nil && t.toAccountId != t.accountId, tr("Elige una cuenta de destino diferente.", "Choose a different destination account."))
            } else {
                try require(t.categoryId != nil, tr("Elige una categoría.", "Choose a category."))
            }
            var x = t
            if t.type == .TRANSFER { x.categoryId = nil } else { x.toAccountId = nil }
            let saved = try store.save(x)
            if t.type == .EXPENSE { try checkBudget(t.categoryId!, String(t.occurredOn.prefix(7))) }
            return saved
        }
    }

    public func deleteTransaction(_ id: String) throws { try store.softDelete("fin_transaction", id) }

    private func checkBudget(_ categoryId: String, _ month: String) throws {
        guard let usage = try budgetUsage(month).first(where: { $0.budget.categoryId == categoryId }) else { return }
        let name = usage.category?.name ?? tr("la categoría", "this category")
        let p = percent(usage.ratio)
        if usage.ratio >= 1 {
            alerts?(tr("Presupuesto excedido", "Budget exceeded"), tr("Superaste el presupuesto de \(name) (\(p) %).", "You went over the \(name) budget (\(p)%)."))
        } else if usage.ratio >= 0.8 {
            alerts?(tr("Presupuesto al \(p) %", "Budget at \(p)%"), tr("Vas en el \(p) % del presupuesto de \(name).", "You've used \(p)% of the \(name) budget."))
        }
    }

    @discardableResult
    public func saveBudget(_ categoryId: String, _ month: String, _ limitMinor: Int64) throws -> Budget {
        try store.tx {
            if var existing = try store.list(Budget.self, "month = ? AND category_id = ?", [month, categoryId]).first {
                existing.limitMinor = limitMinor
                return try store.save(existing)
            }
            return try store.save(Budget(householdId: try store.hid, month: month, categoryId: categoryId, limitMinor: limitMinor))
        }
    }

    public func deleteBudget(_ id: String) throws { try store.softDelete("budget", id) }

    /// Copies last month's budgets into `month` when it has none.
    @discardableResult
    public func copyBudgetsFromPrevious(_ month: String) throws -> Int {
        try store.tx {
            if !(try store.list(Budget.self, "month = ?", [month]).isEmpty) { return 0 }
            guard let ym = YearMonth.parse(month) else { return 0 }
            let list = try store.list(Budget.self, "month = ?", [ym.plus(-1).description])
            for b in list { try store.save(Budget(householdId: try store.hid, month: month, categoryId: b.categoryId, limitMinor: b.limitMinor)) }
            return list.count
        }
    }

    // MARK: Bills (A3)

    @discardableResult
    public func saveBill(_ b: Bill) throws -> Bill {
        try store.tx {
            let saved = try store.save(b)
            try syncBillReminder(saved)
            return saved
        }
    }

    public func deleteBill(_ id: String) throws {
        try store.tx {
            try store.softDelete("bill", id)
            try reminders.removeFor(.BILL, id)
        }
    }

    private func syncBillReminder(_ b: Bill) throws {
        guard let due = LocalDate.parse(b.nextDueOn) else { return }
        if !b.active { try reminders.removeFor(.BILL, b.id); return }
        let at = Dates.toMs(due.minusDays(b.remindDaysBefore), LocalTime(9, 0))
        let amount = b.expectedAmountMinor.map { tr(" por ", " for ") + Money.format($0) } ?? ""
        try reminders.upsertFor(.BILL, b.id, tr("Pagar \(b.name)", "Pay \(b.name)"), tr("Vence el \(Dates.show(due))\(amount).", "Due \(Dates.show(due))\(amount)."), at)
    }

    /// Registers the payment of the current occurrence and advances the bill.
    @discardableResult
    public func payBill(_ billId: String, amountMinor: Int64, paidOn: LocalDate, accountId: String) throws -> Txn {
        try store.tx {
            guard let bill = try store.get(Bill.self, billId) else { throw HomeError.user(tr("La factura no existe.", "This bill no longer exists.")) }
            let already = !(try store.list(Txn.self, "bill_id = ? AND bill_due_on = ?", [bill.id, bill.nextDueOn]).isEmpty)
            try require(!already, tr("Esta ocurrencia de la factura ya fue pagada.", "This bill has already been paid for this period."))
            let expenseCats = try categories(.EXPENSE)
            guard let categoryId = bill.categoryId ?? Defaults.UTILITIES.firstIn(expenseCats, { $0.name })?.id ?? expenseCats.first?.id
            else { throw noExpenseCategories() }
            let txn = try saveTransaction(Txn(
                householdId: try store.hid, type: .EXPENSE, amountMinor: amountMinor, accountId: accountId, categoryId: categoryId,
                occurredOn: paidOn.iso, description: tr("Pago \(bill.name)", "\(bill.name) payment"), merchant: bill.payee,
                billId: bill.id, billDueOn: bill.nextDueOn))
            let rec = Recurrence.parse(bill.recurrenceRule)
            guard let due = LocalDate.parse(bill.nextDueOn) else { throw HomeError.user(tr("La factura no existe.", "This bill no longer exists.")) }
            var next = bill
            if let rec { next.nextDueOn = rec.nextAfter(due, due).iso } else { next.active = false }
            try store.save(next, activity: tr("Factura pagada: \(bill.name)", "Bill paid: \(bill.name)"))
            try syncBillReminder(next)
            try store.logAutomation("bill", bill.id, tr("Pago de \(bill.name) registrado como gasto", "\(bill.name) payment recorded as an expense")
                + (rec != nil ? tr("; próximo vencimiento \(next.nextDueOn)", "; next due \(next.nextDueOn)") : ""))
            return txn
        }
    }

    public func overdueBills() throws -> [Bill] {
        try store.list(Bill.self, "active = 1 AND next_due_on < ?", [Dates.today().iso], order: "next_due_on")
    }
}
