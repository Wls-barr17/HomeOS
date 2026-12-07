import SwiftUI
import HomeOSKit

// Finance module (Android's FinanceScreen): transactions, budgets, bills, accounts, goals and categories.
// Forms live in FinanceSheets.swift.

fileprivate extension View {
    /// Re-runs `query` after every write to `tables` (and when `id` changes) and hands the result to `apply`, animated.
    func financeData<T, ID: Equatable>(_ app: AppModel, _ tables: Set<String>, id: ID, _ query: @escaping () throws -> T,
                                       _ apply: @escaping (T) -> Void) -> some View {
        task(id: id) {
            for await value in app.container.store.observe(tables, query).values {
                Motion.animate { apply(value) }
            }
        }
    }

    /// Row of a finance `HomeList`, with the springy insert/remove transition.
    func financeRow(top: CGFloat = 4, bottom: CGFloat = 4) -> some View {
        homeRow(top: top, bottom: bottom).transition(.listItem)
    }
}

/// `(ratio * 100).toInt()` as on Android.
fileprivate func financePercent(_ ratio: Double) -> Int { ratio.isFinite ? Int(ratio * 100) : 0 }

/// Space so the last row clears the FAB.
fileprivate struct FabClearance: View {
    var body: some View { Color.clear.frame(height: 84).homeRow() }
}

struct FinanceScreen: View {
    @EnvironmentObject var app: AppModel
    @State private var tab = 0
    @State private var month = Dates.today().yearMonth
    @State private var dialog: FinanceDialog?
    @State private var deleting: Txn?

    private var tabs: [String] {
        [tr("Movimientos", "Transactions"), tr("Presupuestos", "Budgets"), tr("Facturas", "Bills"),
         tr("Cuentas", "Accounts"), tr("Metas", "Goals"), tr("Categorías", "Categories")]
    }

    private var fab: Fab {
        switch tab {
        case 0: Fab(tr("Movimiento", "Transaction")) { dialog = .txn(nil, .EXPENSE) }
        case 1: Fab(tr("Presupuesto", "Budget")) { dialog = .budget(month: month, nil) }
        case 2: Fab(tr("Factura", "Bill")) { dialog = .bill(nil) }
        case 3: Fab(tr("Cuenta", "Account")) { dialog = .account(nil) }
        case 4: Fab(tr("Meta", "Goal")) { dialog = .goal(nil) }
        default: Fab(tr("Categoría", "Category")) { dialog = .category(nil) }
        }
    }

    var body: some View {
        ScreenScaffold(tr("Finanzas", "Finance"), fab: fab) {
            VStack(spacing: 0) {
                SegmentedTabs(titles: tabs, selection: $tab)
                if tab <= 1 {
                    FinanceMonthSelector(month: $month)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                content
                    .id(tab)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .motion(value: tab)
        }
        .sheet(item: $dialog) { d in d.sheet.environmentObject(app) }
        .confirmDialog(item: $deleting, title: tr("Eliminar movimiento", "Delete transaction"), message: { t in
            let name = t.description ?? t.type.label
            return tr("Se eliminará “\(name)”.", "“\(name)” will be deleted.")
        }) { t in
            app.run(tr("Movimiento eliminado.", "Transaction deleted.")) { try app.container.finance.deleteTransaction(t.id) }
        }
    }

    @ViewBuilder
    private var content: some View {
        let open: (FinanceDialog) -> Void = { dialog = $0 }
        switch tab {
        case 0: FinanceTransactionsTab(month: month, open: open, delete: { deleting = $0 })
        case 1: FinanceBudgetsTab(month: month, open: open)
        case 2: FinanceBillsTab(open: open)
        case 3: FinanceAccountsTab(open: open)
        case 4: FinanceGoalsTab(open: open)
        default: FinanceCategoriesTab(open: open)
        }
    }
}

// MARK: - Month selector

/// Previous / next month header (Android's MonthSelector).
struct FinanceMonthSelector: View {
    @Binding var month: YearMonth
    @Environment(\.palette) private var palette
    @State private var forward = true

    var body: some View {
        HStack {
            button("chevron.left", tr("Mes anterior", "Previous month"), -1)
            Text(Dates.showMonth(month))
                .font(.headline)
                .frame(maxWidth: .infinity)
                .contentTransition(.numericText(countsDown: !forward))
                .id(month)
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .opacity))
            button("chevron.right", tr("Mes siguiente", "Next month"), 1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .clipped()
        .sensoryFeedback(.selection, trigger: month)
    }

    private func button(_ icon: String, _ label: String, _ delta: Int) -> some View {
        IconAction(icon, label: label) {
            forward = delta > 0
            Motion.animate { month = month.plus(delta) }
        }
        .foregroundStyle(palette.text)
    }
}

// MARK: - Transactions

fileprivate struct TxnTabData: Equatable {
    var txns: [Txn] = []
    var summary = MonthSummary()
    var cats: [String: FinanceCategory] = [:]
    var accounts: [String: Account] = [:]
}

struct FinanceTransactionsTab: View {
    let month: YearMonth
    let open: (FinanceDialog) -> Void
    let delete: (Txn) -> Void
    @EnvironmentObject private var app: AppModel
    @State private var data = TxnTabData()

    var body: some View {
        HomeList {
            HomeCard {
                HStack(alignment: .top) {
                    StatValue(tr("Ingresos", "Income"), money(data.summary.incomeMinor), color: StatusColors.success)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StatValue(tr("Gastos", "Expenses"), money(data.summary.expenseMinor), color: StatusColors.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StatValue("Balance", money(data.summary.balanceMinor))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .homeRow()
            if data.txns.isEmpty {
                EmptyState("list.bullet.rectangle.portrait", title: tr("Sin movimientos este mes", "No transactions this month"),
                           message: tr("Registra gastos e ingresos con el botón “Movimiento”.", "Log expenses and income with the “Transaction” button."))
                    .financeRow()
            }
            ForEach(data.txns) { t in
                row(t)
                    .financeRow()
                    .rowSwipeActions(edit: { open(.txn(t, t.type)) }, delete: { delete(t) })
            }
            FabClearance()
        }
        .financeData(app, app.container.finance.tables, id: month, { [finance = app.container.finance] () -> TxnTabData in
            let m = month.description
            return TxnTabData(txns: try finance.transactions(m), summary: try finance.monthSummary(m),
                              cats: Dictionary(try finance.allCategories().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
                              accounts: Dictionary(try finance.accounts(includeArchived: true).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
        }) { data = $0 }
    }

    private func row(_ t: Txn) -> some View {
        let cat = t.categoryId.flatMap { data.cats[$0] }
        let accountName = data.accounts[t.accountId]?.name
        let middle: String? = t.type == .TRANSFER
            ? "\(accountName ?? "") → \(t.toAccountId.flatMap { data.accounts[$0]?.name } ?? "")"
            : cat?.name
        let parts: [String?] = [
            Dates.showIso(t.occurredOn), middle,
            t.type == .TRANSFER ? nil : accountName,
            t.billId == nil ? nil : tr("Factura", "Bill"),
            t.shoppingListId == nil ? nil : tr("Compra", "Purchase"),
            t.sourceType == nil ? nil : tr("Automático", "Automatic"),
        ]
        let sign = t.type == .EXPENSE ? "−" : (t.type == .INCOME ? "+" : "")
        let color: Color? = t.type == .EXPENSE ? StatusColors.danger : (t.type == .INCOME ? StatusColors.success : nil)
        return ListRow(t.description ?? cat?.name ?? t.type.label, subtitle: parts.compactMap { $0 }.joined(separator: " · "),
                       trailing: sign + money(t.amountMinor), trailingColor: color, dot: StatusColors.of(cat?.color),
                       onTap: { open(.txn(t, t.type)) })
    }
}

// MARK: - Budgets

fileprivate struct BudgetTabData: Equatable {
    var usage: [BudgetUsage] = []
    var spend: [CategorySpend] = []
}

struct FinanceBudgetsTab: View {
    let month: YearMonth
    let open: (FinanceDialog) -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.palette) private var palette
    @State private var data = BudgetTabData()
    @State private var loaded = false

    var body: some View {
        HomeList {
            if data.usage.isEmpty {
                if loaded {
                    VStack(alignment: .leading, spacing: 8) {
                        EmptyState("banknote", title: tr("Sin presupuestos para este mes", "No budgets for this month"),
                                   message: tr("Define un límite por categoría. Te avisaremos al llegar al 80 % y al 100 %.",
                                               "Set a limit per category. We'll let you know at 80% and 100%."))
                        Button {
                            let m = month.description
                            app.run(tr("Presupuestos copiados del mes anterior.", "Budgets copied from last month.")) {
                                if try app.container.finance.copyBudgetsFromPrevious(m) == 0 {
                                    throw HomeError.user(tr("El mes anterior no tiene presupuestos.", "Last month has no budgets."))
                                }
                            }
                        } label: {
                            Label(tr("Copiar presupuestos del mes anterior", "Copy budgets from last month"), systemImage: "doc.on.doc")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                        .padding(.horizontal, 8)
                    }
                    .financeRow()
                }
            } else {
                let limit = data.usage.reduce(Int64(0)) { $0 + $1.budget.limitMinor }
                let spent = data.usage.reduce(Int64(0)) { $0 + $1.spentMinor }
                HomeCard(highlight: true) {
                    Text(tr("Total presupuestado", "Total budgeted")).font(.subheadline.weight(.medium))
                    Text(tr("\(money(spent)) de \(money(limit))", "\(money(spent)) of \(money(limit))"))
                        .font(.title3.weight(.bold))
                        .contentTransition(.numericText())
                        .padding(.top, 2)
                    ProgressBar(limit == 0 ? 0 : Double(spent) / Double(limit))
                        .padding(.top, 8)
                }
                .financeRow()
            }
            ForEach(data.usage) { u in
                HomeCard(onTap: { open(.budget(month: month, u)) }) {
                    HStack {
                        Text(u.category?.name ?? tr("Categoría", "Category")).font(.subheadline.weight(.semibold))
                        Spacer()
                        Pill("\(financePercent(u.ratio)) %", color: StatusColors.ratio(u.ratio))
                    }
                    let left = money(max(u.budget.limitMinor - u.spentMinor, 0))
                    Text(tr("\(money(u.spentMinor)) de \(money(u.budget.limitMinor)) · quedan \(left)",
                            "\(money(u.spentMinor)) of \(money(u.budget.limitMinor)) · \(left) left"))
                        .font(.footnote)
                        .foregroundStyle(palette.textMuted)
                        .contentTransition(.numericText())
                        .padding(.top, 2)
                    ProgressBar(u.ratio).padding(.top, 8)
                }
                .financeRow()
            }
            let unbudgeted = data.spend.filter { s in !data.usage.contains { $0.budget.categoryId == s.category?.id } }
            if !unbudgeted.isEmpty {
                SectionTitle(tr("Gastos sin presupuesto", "Unbudgeted expenses")).financeRow()
                ForEach(Array(unbudgeted.enumerated()), id: \.offset) { _, s in
                    ListRow(s.category?.name ?? tr("Sin categoría", "Uncategorized"), trailing: money(s.spentMinor),
                            dot: StatusColors.of(s.category?.color))
                        .financeRow()
                }
            }
            FabClearance()
        }
        .financeData(app, app.container.finance.tables, id: month, { [finance = app.container.finance] () -> BudgetTabData in
            BudgetTabData(usage: try finance.budgetUsage(month.description), spend: try finance.spentByCategory(month.description))
        }) { data = $0; loaded = true }
    }
}

// MARK: - Bills

struct FinanceBillsTab: View {
    let open: (FinanceDialog) -> Void
    @EnvironmentObject private var app: AppModel
    @State private var bills: [Bill] = []
    @State private var loaded = false
    @State private var paid = 0

    var body: some View {
        let today = Dates.today()
        HomeList {
            if loaded && bills.isEmpty {
                EmptyState("doc.plaintext", title: tr("Sin facturas", "No bills yet"),
                           message: tr("Agrega servicios, arriendo o suscripciones. Recibirás un recordatorio antes del vencimiento.",
                                       "Add utilities, rent or subscriptions. You'll get a reminder before each due date."))
                    .financeRow()
            }
            ForEach(bills) { b in
                let due = LocalDate.parse(b.nextDueOn)
                let overdue = b.active && due != nil && due! < today
                let dot: Color = !b.active ? StatusColors.muted
                    : overdue ? StatusColors.danger
                    : (due != nil && due! <= today.plusDays(5)) ? StatusColors.warning
                    : StatusColors.success
                let subtitle = [
                    b.active ? tr("Vence \(Dates.show(due))", "Due \(Dates.show(due))") : tr("Inactiva", "Inactive"),
                    b.recurrenceRule == nil ? nil : Recurrence.describe(b.recurrenceRule),
                    b.payee,
                ].compactMap { $0 }.joined(separator: " · ")
                ListRow(b.name, subtitle: subtitle, trailing: b.expectedAmountMinor.map(money), dot: dot, muted: !b.active,
                        onTap: { open(.bill(b)) }) {
                    EmptyView()
                } accessory: {
                    if b.active {
                        Button(tr("Pagar", "Pay")) { paid += 1; open(.payBill(b)) }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                            .padding(.leading, 4)
                    }
                }
                .financeRow()
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    if b.active {
                        Button { open(.payBill(b)) } label: { Label(tr("Pagar", "Pay"), systemImage: "checkmark.circle") }
                            .tint(StatusColors.success)
                    }
                }
            }
            FabClearance()
        }
        .sensoryFeedback(.impact(weight: .light), trigger: paid)
        .financeData(app, app.container.finance.tables, id: 0, { [finance = app.container.finance] in
            try finance.bills(activeOnly: false)
        }) { bills = $0; loaded = true }
    }
}

// MARK: - Accounts

struct FinanceAccountsTab: View {
    let open: (FinanceDialog) -> Void
    @EnvironmentObject private var app: AppModel
    @State private var balances: [AccountBalance] = []

    var body: some View {
        HomeList {
            HomeCard(highlight: true) {
                StatValue(tr("Saldo total", "Total balance"), money(balances.reduce(Int64(0)) { $0 + $1.balanceMinor }))
            }
            .homeRow(top: 8)
            ForEach(balances) { b in
                ListRow(b.account.name, subtitle: b.account.type.label, trailing: money(b.balanceMinor),
                        trailingColor: b.balanceMinor < 0 ? StatusColors.danger : nil, onTap: { open(.account(b.account)) })
                    .financeRow()
            }
            FabClearance()
        }
        .financeData(app, app.container.finance.tables, id: 0, { [finance = app.container.finance] in
            try finance.balances()
        }) { balances = $0 }
    }
}

// MARK: - Goals

struct FinanceGoalsTab: View {
    let open: (FinanceDialog) -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.palette) private var palette
    @State private var goals: [GoalProgress] = []
    @State private var loaded = false

    var body: some View {
        HomeList {
            if loaded && goals.isEmpty {
                EmptyState("flag.fill", title: tr("Sin metas de ahorro", "No savings goals yet"),
                           message: tr("Crea una meta y vincúlala a una cuenta de ahorro: el avance es el saldo de esa cuenta.",
                                       "Create a goal and link it to a savings account: progress is that account's balance."))
                    .financeRow(top: 8)
            }
            ForEach(goals) { g in
                HomeCard(onTap: { open(.goal(g.goal)) }) {
                    HStack {
                        Text(g.goal.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(financePercent(g.ratio)) %")
                            .font(.subheadline.weight(.bold))
                            .contentTransition(.numericText())
                    }
                    let date = g.goal.targetDate.map { tr(" · para el \(Dates.showIso($0))", " · by \(Dates.showIso($0))") } ?? ""
                    Text(tr("\(money(g.savedMinor)) de \(money(g.goal.targetMinor))", "\(money(g.savedMinor)) of \(money(g.goal.targetMinor))") + date)
                        .font(.footnote)
                        .foregroundStyle(palette.textMuted)
                        .padding(.top, 2)
                    ProgressBar(g.ratio, color: palette.accent).padding(.top, 8)
                }
                .financeRow()
            }
            FabClearance()
        }
        .financeData(app, app.container.finance.tables, id: 0, { [finance = app.container.finance] in
            try finance.goalProgress()
        }) { goals = $0; loaded = true }
    }
}

// MARK: - Categories

struct FinanceCategoriesTab: View {
    let open: (FinanceDialog) -> Void
    @EnvironmentObject private var app: AppModel
    @State private var cats: [FinanceCategory] = []

    var body: some View {
        HomeList {
            ForEach(CategoryKind.allCases, id: \.self) { kind in
                SectionTitle(kind == .EXPENSE ? tr("Gastos", "Expenses") : tr("Ingresos", "Income")).homeRow()
                ForEach(cats.filter { $0.kind == kind }) { c in
                    ListRow(c.name, dot: StatusColors.of(c.color), onTap: { open(.category(c)) })
                        .financeRow()
                }
            }
            FabClearance()
        }
        .financeData(app, ["category"], id: 0, { [finance = app.container.finance] in
            try finance.categories()
        }) { cats = $0 }
    }
}
