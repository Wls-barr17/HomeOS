import SwiftUI
import HomeOSKit

// Finance forms (Android's TxnDialog, BudgetDialog, BillDialog, PayBillDialog, AccountDialog, GoalDialog, CategoryDialog).
// The transaction sheet is also used by the dashboard quick actions.

// MARK: - Shared helpers (file-private)

fileprivate extension View {
    /// Re-runs `query` after every write to `tables` (and when `id` changes) and hands the result to `apply`.
    func financeLive<T, ID: Equatable>(_ app: AppModel, _ tables: Set<String>, id: ID, _ query: @escaping () throws -> T,
                                       _ apply: @escaping (T) -> Void) -> some View {
        task(id: id) {
            for await value in app.container.store.observe(tables, query).values { apply(value) }
        }
    }
}

/// Runs a write for a form: returns the error message (shown in the sheet) or shows the success toast.
@MainActor
fileprivate func saveForm(_ app: AppModel, _ success: String, _ block: () throws -> Void) -> String? {
    if let error = app.attempt(block) { return error }
    app.say(success, kind: .success)
    return nil
}

fileprivate func blankToNil(_ s: String) -> String? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    return t.isEmpty ? nil : s
}

fileprivate func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

/// Muted explanatory text inside a form.
fileprivate struct FormNote: View {
    let text: String
    @Environment(\.palette) private var palette
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline).foregroundStyle(palette.textMuted) }
}

// MARK: - Which sheet is open

/// Every finance form, for `.sheet(item:)`.
enum FinanceDialog: Identifiable {
    case txn(Txn?, TxnType)
    case budget(month: YearMonth, BudgetUsage?)
    case bill(Bill?)
    case payBill(Bill)
    case account(Account?)
    case goal(SavingsGoal?)
    case category(FinanceCategory?)

    var id: String {
        switch self {
        case .txn(let t, let type): "txn-\(t?.id ?? type.rawValue)"
        case .budget(let m, let u): "budget-\(m)-\(u?.id ?? "new")"
        case .bill(let b): "bill-\(b?.id ?? "new")"
        case .payBill(let b): "pay-\(b.id)"
        case .account(let a): "account-\(a?.id ?? "new")"
        case .goal(let g): "goal-\(g?.id ?? "new")"
        case .category(let c): "category-\(c?.id ?? "new")"
        }
    }

    @MainActor @ViewBuilder
    var sheet: some View {
        switch self {
        case .txn(let t, let type): FinanceTxnSheet(existing: t, initialType: type)
        case .budget(let m, let u): FinanceBudgetSheet(month: m, existing: u)
        case .bill(let b): FinanceBillSheet(existing: b)
        case .payBill(let b): FinancePayBillSheet(bill: b)
        case .account(let a): FinanceAccountSheet(existing: a)
        case .goal(let g): FinanceGoalSheet(existing: g)
        case .category(let c): FinanceCategorySheet(existing: c)
        }
    }
}

// MARK: - Transaction (incl. transfer)

struct FinanceTxnSheet: View {
    let existing: Txn?
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var type: TxnType
    @State private var amount: String
    @State private var note: String
    @State private var merchant: String
    @State private var date: LocalDate?
    @State private var accountId: String?
    @State private var toAccountId: String?
    @State private var categoryId: String?
    @State private var tax: Bool
    @State private var confirmDelete = false
    @State private var accounts: [Account] = []
    @State private var cats: [FinanceCategory] = []

    init(existing: Txn?, initialType: TxnType) {
        self.existing = existing
        _type = State(initialValue: existing?.type ?? initialType)
        _amount = State(initialValue: Money.editable(existing?.amountMinor))
        _note = State(initialValue: existing?.description ?? "")
        _merchant = State(initialValue: existing?.merchant ?? "")
        _date = State(initialValue: LocalDate.parse(existing?.occurredOn) ?? Dates.today())
        _accountId = State(initialValue: existing?.accountId)
        _toAccountId = State(initialValue: existing?.toAccountId)
        _categoryId = State(initialValue: existing?.categoryId)
        _tax = State(initialValue: existing?.taxDeductible ?? false)
    }

    private var kindCats: [FinanceCategory] {
        let kind: CategoryKind = type == .INCOME ? .INCOME : .EXPENSE
        return cats.filter { $0.kind == kind }
    }

    private var accountOptions: [(String?, String)] { accounts.map { (Optional($0.id), $0.name) } }

    var body: some View {
        FormSheet(existing == nil ? tr("Nuevo movimiento", "New transaction") : tr("Editar movimiento", "Edit transaction"),
                  onSave: save) {
            Dropdown(tr("Tipo", "Type"), options: TxnType.allCases.map { ($0, $0.label) }, selection: $type.animation(Motion.spring))
            MoneyField(text: $amount)
            if type == .TRANSFER {
                Group {
                    Dropdown(tr("Desde", "From"), options: accountOptions, selection: $accountId)
                    Dropdown(tr("Hacia", "To"), options: accountOptions, selection: $toAccountId)
                }
                .transition(.rise)
            } else {
                Group {
                    Dropdown(tr("Categoría", "Category"), options: kindCats.map { (Optional($0.id), $0.name) }, selection: $categoryId)
                    Dropdown(tr("Cuenta", "Account"), options: accountOptions, selection: $accountId)
                }
                .transition(.rise)
            }
            TextInput(tr("Descripción", "Description"), text: $note)
            if type == .EXPENSE {
                TextInput(tr("Comercio o proveedor (opcional)", "Merchant or vendor (optional)"), text: $merchant)
                    .transition(.rise)
            }
            DateField(tr("Fecha", "Date"), date: $date, clearable: false)
            if type == .EXPENSE {
                SwitchRow(tr("Deducible de impuestos", "Tax deductible"), detail: tr("Para tu declaración de renta", "For your tax return"), isOn: $tax)
                    .transition(.rise)
            }
            if existing != nil {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Text(tr("Eliminar", "Delete")).frame(maxWidth: .infinity).frame(height: 44)
                }
                .buttonStyle(.bordered)
                .tint(palette.error)
                .padding(.top, 8)
            }
        }
        .financeLive(app, ["account", "category"], id: 0, { () -> ([Account], [FinanceCategory]) in
            (try app.container.finance.accounts(), try app.container.finance.categories())
        }) { value in
            accounts = value.0
            cats = value.1
            if accountId == nil { accountId = accounts.first?.id }
            fixCategory()
        }
        .onChange(of: type) { _, _ in fixCategory() }
        .confirmDialog(isPresented: $confirmDelete, title: tr("Eliminar movimiento", "Delete transaction"),
                       message: deleteMessage) {
            guard let existing else { return }
            app.run(tr("Movimiento eliminado.", "Transaction deleted."), done: { dismiss() }) {
                try app.container.finance.deleteTransaction(existing.id)
            }
        }
    }

    private var deleteMessage: String {
        let name = existing?.description ?? existing?.type.label ?? ""
        return tr("Se eliminará “\(name)”.", "“\(name)” will be deleted.")
    }

    /// Picks "Other" (or the first category of the type) when the current one doesn't match the type.
    private func fixCategory() {
        let list = kindCats
        if categoryId == nil || !list.contains(where: { $0.id == categoryId }) {
            categoryId = (Defaults.OTHER_EXPENSE.firstIn(list) { $0.name } ?? Defaults.OTHER_INCOME.firstIn(list) { $0.name })?.id ?? list.first?.id
        }
    }

    private func save() -> String? {
        guard let minor = parseRequiredMoney(amount) else {
            return tr("Escribe un valor válido mayor que cero.", "Enter a valid amount greater than zero.")
        }
        guard let acc = accountId else { return tr("Elige una cuenta.", "Choose an account.") }
        let day = (date ?? Dates.today()).iso
        return saveForm(app, tr("Movimiento guardado.", "Transaction saved.")) {
            var t = try existing ?? Txn(householdId: app.container.store.hid, type: type, amountMinor: minor, accountId: acc, occurredOn: day)
            t.type = type
            t.amountMinor = minor
            t.accountId = acc
            t.toAccountId = toAccountId
            t.categoryId = categoryId
            t.occurredOn = day
            t.description = blankToNil(note)
            t.merchant = blankToNil(merchant)
            t.taxDeductible = tax
            try app.container.finance.saveTransaction(t)
        }
    }
}

// MARK: - Budget

struct FinanceBudgetSheet: View {
    let month: YearMonth
    let existing: BudgetUsage?
    @EnvironmentObject private var app: AppModel
    @State private var categoryId: String?
    @State private var limit: String
    @State private var cats: [FinanceCategory] = []

    init(month: YearMonth, existing: BudgetUsage?) {
        self.month = month; self.existing = existing
        _categoryId = State(initialValue: existing?.budget.categoryId)
        _limit = State(initialValue: Money.editable(existing?.budget.limitMinor))
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nuevo presupuesto", "New budget") : tr("Editar presupuesto", "Edit budget"),
                  onSave: save, onDelete: existing.map { u -> () -> Void in {
                      app.run(tr("Presupuesto eliminado.", "Budget deleted.")) { try app.container.finance.deleteBudget(u.budget.id) }
                  } }) {
            FormNote(tr("Mes: \(Dates.showMonth(month))", "Month: \(Dates.showMonth(month))"))
            Dropdown(tr("Categoría", "Category"), options: cats.map { (Optional($0.id), $0.name) }, selection: $categoryId)
            MoneyField(tr("Límite mensual (\(Money.currency))", "Monthly limit (\(Money.currency))"), text: $limit)
        }
        .financeLive(app, ["category"], id: 0, { try app.container.finance.categories(.EXPENSE) }) { value in
            cats = value
            if categoryId == nil { categoryId = value.first?.id }
        }
    }

    private func save() -> String? {
        guard let minor = Money.parse(limit) else { return tr("Escribe un límite válido.", "Enter a valid limit.") }
        guard let cat = categoryId else { return tr("Elige una categoría.", "Choose a category.") }
        return saveForm(app, tr("Presupuesto guardado.", "Budget saved.")) {
            try app.container.finance.saveBudget(cat, month.description, minor)
        }
    }
}

// MARK: - Bill

struct FinanceBillSheet: View {
    let existing: Bill?
    @EnvironmentObject private var app: AppModel
    @State private var name: String
    @State private var payee: String
    @State private var amount: String
    @State private var due: LocalDate?
    @State private var rule: String?
    @State private var categoryId: String?
    @State private var accountId: String?
    @State private var days: String
    @State private var active: Bool
    @State private var autopay: Bool
    @State private var cats: [FinanceCategory] = []
    @State private var accounts: [Account] = []

    init(existing: Bill?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _payee = State(initialValue: existing?.payee ?? "")
        _amount = State(initialValue: Money.editable(existing?.expectedAmountMinor))
        _due = State(initialValue: LocalDate.parse(existing?.nextDueOn) ?? Dates.today().plusDays(7))
        _rule = State(initialValue: existing == nil ? "FREQ=MONTHLY" : existing?.recurrenceRule)
        _categoryId = State(initialValue: existing?.categoryId)
        _accountId = State(initialValue: existing?.accountId)
        _days = State(initialValue: String(existing?.remindDaysBefore ?? 2))
        _active = State(initialValue: existing?.active ?? true)
        _autopay = State(initialValue: existing?.autopay ?? false)
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva factura", "New bill") : tr("Editar factura", "Edit bill"),
                  onSave: save, onDelete: existing.map { b -> () -> Void in {
                      app.run(tr("Factura eliminada.", "Bill deleted.")) { try app.container.finance.deleteBill(b.id) }
                  } }) {
            TextInput(tr("Nombre (Energía, Arriendo, Netflix…)", "Name (Electricity, Rent, Netflix…)"), text: $name)
            TextInput(tr("Empresa o beneficiario (opcional)", "Company or payee (optional)"), text: $payee)
            MoneyField(tr("Valor estimado (\(Money.currency))", "Estimated amount (\(Money.currency))"), text: $amount)
            DateField(tr("Próximo vencimiento", "Next due date"), date: $due, clearable: false)
            RecurrencePicker(rule: $rule, anchor: due)
            Dropdown(tr("Categoría", "Category"), options: cats.map { (Optional($0.id), $0.name) }, selection: $categoryId)
            Dropdown(tr("Cuenta de pago", "Pay from account"),
                     options: [(nil, tr("Sin definir", "Not set"))] + accounts.map { (Optional($0.id), $0.name) },
                     selection: $accountId)
            NumberField(tr("Avisarme días antes", "Remind me days before"), text: $days)
            SwitchRow(tr("Débito automático", "Autopay"), isOn: $autopay)
            SwitchRow(tr("Activa", "Active"), isOn: $active)
        }
        .financeLive(app, ["category", "account"], id: 0, { () -> ([FinanceCategory], [Account]) in
            (try app.container.finance.categories(.EXPENSE), try app.container.finance.accounts())
        }) { value in
            cats = value.0
            accounts = value.1
            if categoryId == nil { categoryId = Defaults.UTILITIES.firstIn(cats) { $0.name }?.id ?? cats.first?.id }
        }
    }

    private func save() -> String? {
        if trimmed(name).isEmpty { return tr("Escribe el nombre de la factura.", "Enter the bill name.") }
        let minor = moneyOrNil(amount)
        if !trimmed(amount).isEmpty && minor == nil { return tr("El valor no es válido.", "The amount isn't valid.") }
        let dueDate = due ?? Dates.today()
        return saveForm(app, tr("Factura guardada.", "Bill saved.")) {
            var b = try existing ?? Bill(householdId: app.container.store.hid, name: name, nextDueOn: dueDate.iso)
            b.name = trimmed(name)
            b.payee = blankToNil(payee)
            b.expectedAmountMinor = minor
            b.nextDueOn = dueDate.iso
            b.recurrenceRule = RecurrencePicker.pin(rule, dueDate)
            b.categoryId = categoryId
            b.accountId = accountId
            b.remindDaysBefore = Int(days) ?? 2
            b.active = active
            b.autopay = autopay
            try app.container.finance.saveBill(b)
        }
    }
}

// MARK: - Pay bill

struct FinancePayBillSheet: View {
    let bill: Bill
    @EnvironmentObject private var app: AppModel
    @State private var amount: String
    @State private var date: LocalDate? = Dates.today()
    @State private var accountId: String?
    @State private var accounts: [Account] = []

    init(bill: Bill) {
        self.bill = bill
        _amount = State(initialValue: Money.editable(bill.expectedAmountMinor))
        _accountId = State(initialValue: bill.accountId)
    }

    var body: some View {
        FormSheet(tr("Pagar \(bill.name)", "Pay \(bill.name)"), saveLabel: tr("Registrar pago", "Record payment"), onSave: save) {
            FormNote(tr("Vencimiento: \(Dates.showIso(bill.nextDueOn)). Se creará un gasto y la factura pasará a su próxima fecha.",
                        "Due: \(Dates.showIso(bill.nextDueOn)). An expense will be created and the bill will move to its next due date."))
            MoneyField(tr("Valor pagado (\(Money.currency))", "Amount paid (\(Money.currency))"), text: $amount)
            DateField(tr("Fecha de pago", "Payment date"), date: $date, clearable: false)
            Dropdown(tr("Cuenta", "Account"), options: accounts.map { (Optional($0.id), $0.name) }, selection: $accountId)
        }
        .financeLive(app, ["account"], id: 0, { try app.container.finance.accounts() }) { value in
            accounts = value
            if accountId == nil { accountId = value.first?.id }
        }
    }

    private func save() -> String? {
        guard let minor = parseRequiredMoney(amount) else { return tr("Escribe el valor pagado.", "Enter the amount paid.") }
        guard let acc = accountId else { return tr("Elige la cuenta.", "Choose the account.") }
        return saveForm(app, tr("Pago registrado y próximo vencimiento actualizado.", "Payment recorded and next due date updated.")) {
            try app.container.finance.payBill(bill.id, amountMinor: minor, paidOn: date ?? Dates.today(), accountId: acc)
        }
    }
}

// MARK: - Account

struct FinanceAccountSheet: View {
    let existing: Account?
    @EnvironmentObject private var app: AppModel
    @State private var name: String
    @State private var type: AccountType
    @State private var opening: String

    init(existing: Account?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _type = State(initialValue: existing?.type ?? .BANK)
        _opening = State(initialValue: Money.editable(existing?.openingBalanceMinor))
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva cuenta", "New account") : tr("Editar cuenta", "Edit account"),
                  onSave: save, onDelete: existing.map { a -> () -> Void in {
                      app.run(tr("Cuenta archivada.", "Account archived.")) { try app.container.finance.archiveAccount(a.id) }
                  } }) {
            TextInput(tr("Nombre", "Name"), text: $name)
            Dropdown(tr("Tipo", "Type"), options: AccountType.allCases.map { ($0, $0.label) }, selection: $type)
            MoneyField(tr("Saldo inicial (\(Money.currency))", "Opening balance (\(Money.currency))"), text: $opening)
        }
    }

    private func save() -> String? {
        if trimmed(name).isEmpty { return tr("Escribe el nombre de la cuenta.", "Enter the account name.") }
        let minor: Int64
        if trimmed(opening).isEmpty {
            minor = 0
        } else if let parsed = Money.parse(opening) {
            minor = parsed
        } else {
            return tr("El saldo inicial no es válido.", "The opening balance isn't valid.")
        }
        return saveForm(app, tr("Cuenta guardada.", "Account saved.")) {
            var a = try existing ?? Account(householdId: app.container.store.hid, name: name)
            a.name = trimmed(name)
            a.type = type
            a.openingBalanceMinor = minor
            try app.container.finance.saveAccount(a)
        }
    }
}

// MARK: - Savings goal

struct FinanceGoalSheet: View {
    let existing: SavingsGoal?
    @EnvironmentObject private var app: AppModel
    @State private var name: String
    @State private var target: String
    @State private var date: LocalDate?
    @State private var accountId: String?
    @State private var accounts: [Account] = []

    init(existing: SavingsGoal?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _target = State(initialValue: Money.editable(existing?.targetMinor))
        _date = State(initialValue: LocalDate.parse(existing?.targetDate))
        _accountId = State(initialValue: existing?.accountId)
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva meta de ahorro", "New savings goal") : tr("Editar meta", "Edit goal"),
                  onSave: save, onDelete: existing.map { g -> () -> Void in {
                      app.run(tr("Meta eliminada.", "Goal deleted.")) { try app.container.finance.deleteGoal(g.id) }
                  } }) {
            TextInput(tr("Nombre (Vacaciones, Fondo de emergencia…)", "Name (Vacation, Emergency fund…)"), text: $name)
            MoneyField(tr("Valor objetivo (\(Money.currency))", "Target amount (\(Money.currency))"), text: $target)
            DateField(tr("Fecha objetivo (opcional)", "Target date (optional)"), date: $date)
            Dropdown(tr("Cuenta vinculada", "Linked account"),
                     options: [(nil, tr("Ninguna", "None"))] + accounts.map { (Optional($0.id), $0.name) },
                     selection: $accountId)
        }
        .financeLive(app, ["account"], id: 0, { try app.container.finance.accounts() }) { value in
            accounts = value
            if existing == nil, accountId == nil { accountId = value.first { $0.type == .SAVINGS }?.id }
        }
    }

    private func save() -> String? {
        if trimmed(name).isEmpty { return tr("Escribe el nombre de la meta.", "Enter the goal name.") }
        guard let minor = parseRequiredMoney(target) else { return tr("Escribe el valor objetivo.", "Enter the target amount.") }
        return saveForm(app, tr("Meta guardada.", "Goal saved.")) {
            var g = try existing ?? SavingsGoal(householdId: app.container.store.hid, name: name, targetMinor: minor)
            g.name = trimmed(name)
            g.targetMinor = minor
            g.targetDate = date?.iso
            g.accountId = accountId
            try app.container.finance.saveGoal(g)
        }
    }
}

// MARK: - Category

struct FinanceCategorySheet: View {
    let existing: FinanceCategory?
    @EnvironmentObject private var app: AppModel
    @State private var name: String
    @State private var kind: CategoryKind
    @State private var color: String

    init(existing: FinanceCategory?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _kind = State(initialValue: existing?.kind ?? .EXPENSE)
        _color = State(initialValue: existing?.color ?? "green")
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva categoría", "New category") : tr("Editar categoría", "Edit category"),
                  onSave: save, onDelete: existing.map { c -> () -> Void in {
                      app.run(tr("Categoría eliminada o archivada.", "Category deleted or archived.")) { try app.container.finance.deleteCategory(c.id) }
                  } }) {
            TextInput(tr("Nombre", "Name"), text: $name)
            if existing == nil {
                Dropdown(tr("Tipo", "Type"), options: CategoryKind.allCases.map { ($0, $0.label) }, selection: $kind)
            }
            HStack(alignment: .bottom, spacing: 12) {
                Dropdown("Color", options: StatusColors.names.map { ($0, $0.prefix(1).uppercased() + String($0.dropFirst())) }, selection: $color)
                Dot(color: StatusColors.of(color), size: 22)
                    .padding(.bottom, 14)
                    .motion(value: color)
            }
        }
    }

    private func save() -> String? {
        if trimmed(name).isEmpty { return tr("Escribe el nombre.", "Enter a name.") }
        return saveForm(app, tr("Categoría guardada.", "Category saved.")) {
            var c = try existing ?? FinanceCategory(householdId: app.container.store.hid, name: name, kind: kind)
            c.name = trimmed(name)
            c.kind = kind
            c.color = color
            try app.container.finance.saveCategory(c)
        }
    }
}
