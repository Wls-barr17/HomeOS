import SwiftUI
import HomeOSKit

/// Dashboard cards the user can hide (Android's `DashCard`). Raw values are the keys stored by `DashboardPrefs`.
enum DashboardCard: String, CaseIterable, Identifiable {
    case FINANCE, ALERTS, ACTIONS, UPCOMING, BUDGETS, ACCOUNTS
    var id: String { rawValue }
    var title: String {
        switch self {
        case .FINANCE: tr("Resumen del mes", "Monthly summary")
        case .ALERTS: tr("Alertas", "Alerts")
        case .ACTIONS: tr("Acciones rápidas", "Quick actions")
        case .UPCOMING: tr("Próximos 7 días", "Next 7 days")
        case .BUDGETS: tr("Presupuestos", "Budgets")
        case .ACCOUNTS: tr("Cuentas", "Accounts")
        }
    }
}

/// Color of an agenda item kind (Android's `agendaColor`).
fileprivate func dashboardAgendaColor(_ kind: AgendaKind) -> Color {
    switch kind {
    case .BILL: StatusColors.warning
    case .TASK: StatusColors.info
    case .MEAL: StatusColors.success
    case .WASTE: StatusColors.of("teal")
    case .MAINTENANCE, .REPAIR: StatusColors.of("brown")
    case .EVENT: StatusColors.of("purple")
    case .LAUNDRY: StatusColors.of("cyan")
    case .REMINDER: StatusColors.of("pink")
    }
}

/// Dialogs opened from the quick actions.
fileprivate enum DashboardSheet: String, Identifiable {
    case expense, income, shopping, task
    var id: String { rawValue }
}

struct DashboardScreen: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        DashboardContent(prefs: app.container.dashboardPrefs)
    }
}

fileprivate struct DashboardContent: View {
    @ObservedObject var prefs: DashboardPrefs
    @EnvironmentObject private var app: AppModel
    @Environment(\.palette) private var palette
    @State private var data = DashboardData()
    @State private var loaded = false
    @State private var sheet: DashboardSheet?

    private func shows(_ card: DashboardCard) -> Bool { !prefs.hidden.contains(card.rawValue) }

    private var greeting: String {
        let first = app.session?.name.split(separator: " ").first.map { String($0) } ?? ""
        return tr("Hola, \(first)", "Hi, \(first)")
    }

    var body: some View {
        ScreenScaffold(greeting, subtitle: Dates.showShort(Dates.today())) {
            customizeMenu
            IconAction("gearshape.fill", label: tr("Ajustes", "Settings")) { app.go(.settings) }
        } content: {
            ScrollView {
                if loaded {
                    cards
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 32)
                        .transition(.opacity)
                } else {
                    LoadingView().padding(.top, 40)
                }
            }
            .refreshable {
                _ = try? await app.container.sync?.sync()
            }
        }
        .task {
            for await value in app.container.store.observe(app.container.dashboard.tables, { [dashboard = app.container.dashboard] in
                try dashboard.load()
            }).values {
                Motion.animate {
                    data = value
                    loaded = true
                }
            }
        }
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .expense: FinanceTxnSheet(existing: nil, initialType: .EXPENSE)
                case .income: FinanceTxnSheet(existing: nil, initialType: .INCOME)
                case .shopping: DashboardQuickShoppingSheet()
                case .task: DashboardTaskSheet()
                }
            }
            .environmentObject(app)
        }
    }

    // MARK: Header menu (hide / show cards, same switches as Settings › Home cards)

    private var customizeMenu: some View {
        Menu {
            Section(tr("Tarjetas del inicio", "Home cards")) {
                ForEach(DashboardCard.allCases) { card in
                    Toggle(card.title, isOn: Binding(
                        get: { shows(card) },
                        set: { _ in Motion.animate { prefs.toggle(card.rawValue) } }))
                }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Tarjetas del inicio", "Home cards"))
    }

    // MARK: Cards

    private var cards: some View {
        // Each block enters a little after the previous one.
        let iFinance = 0, iActions = 1, iAlerts = 2, iUpcoming = 3, iBudgets = 4, iAccounts = 5, iChips = 6

        return LazyVStack(alignment: .leading, spacing: 10) {
            if shows(.FINANCE) {
                financeCard.staggeredAppear(iFinance).transition(.rise)
            }
            if shows(.ACTIONS) {
                quickActions.staggeredAppear(iActions).transition(.rise)
            }
            if shows(.ALERTS) && !data.alerts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(tr("Alertas", "Alerts"))
                    ForEach(data.alerts) { a in
                        ListRow(a.title, subtitle: a.detail, dot: severityColor(a.severity), onTap: { app.open(target: a.target) }) {
                            EmptyView()
                        } accessory: {
                            if TopRoute.fromTarget(a.target) != nil {
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(palette.textMuted)
                                    .padding(.trailing, 6)
                            }
                        }
                        .transition(.listItem)
                    }
                }
                .staggeredAppear(iAlerts)
                .transition(.rise)
            }
            if shows(.UPCOMING) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(tr("Próximos 7 días", "Next 7 days")) {
                        Button(tr("Calendario", "Calendar")) { app.go(.calendar) }
                            .font(.subheadline.weight(.semibold))
                    }
                    if data.upcoming.isEmpty {
                        Text(tr("Nada programado. ¡Buen momento para planear la semana!", "Nothing scheduled. A great time to plan your week!"))
                            .foregroundStyle(palette.textMuted)
                            .transition(.opacity)
                    }
                    ForEach(data.upcoming) { a in
                        ListRow(a.title, subtitle: [Dates.showShort(a.date), a.kind.label, a.detail].compactMap { $0 }.joined(separator: " · "),
                                dot: dashboardAgendaColor(a.kind))
                            .transition(.listItem)
                    }
                }
                .staggeredAppear(iUpcoming)
                .transition(.rise)
            }
            if shows(.BUDGETS) && !data.budgets.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(tr("Presupuestos", "Budgets"))
                    ForEach(data.budgets) { b in
                        HomeCard(onTap: { app.go(.finance) }) {
                            HStack {
                                Text(b.category?.name ?? tr("Categoría", "Category"))
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(money(b.spentMinor)) / \(money(b.budget.limitMinor))")
                                    .font(.footnote)
                                    .foregroundStyle(palette.textMuted)
                                    .contentTransition(.numericText())
                            }
                            ProgressBar(b.ratio).padding(.top, 8)
                        }
                        .transition(.listItem)
                    }
                }
                .staggeredAppear(iBudgets)
                .transition(.rise)
            }
            if shows(.ACCOUNTS) && !data.balances.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(tr("Cuentas", "Accounts"))
                    ForEach(data.balances) { b in
                        ListRow(b.account.name, subtitle: b.account.type.label, trailing: money(b.balanceMinor),
                                trailingColor: b.balanceMinor < 0 ? StatusColors.danger : nil)
                            .transition(.listItem)
                    }
                }
                .staggeredAppear(iAccounts)
                .transition(.rise)
            }
            HStack(spacing: 8) {
                DashboardChip(systemImage: "checkmark.circle",
                              text: plural(data.openTasks, tr("tarea abierta", "open task"), tr("tareas abiertas", "open tasks"))) {
                    app.go(.tasks)
                }
                DashboardChip(systemImage: "cart.fill", text: tr("\(data.pendingShopping) por comprar", "\(data.pendingShopping) to buy")) {
                    app.go(.shopping)
                }
            }
            .padding(.top, 6)
            .staggeredAppear(iChips)
        }
        .motion(value: prefs.hidden)
    }

    private func severityColor(_ severity: Int) -> Color {
        switch severity {
        case 3: StatusColors.danger
        case 2: StatusColors.warning
        default: StatusColors.info
        }
    }

    private var financeCard: some View {
        let month = Dates.showMonth(Dates.today().yearMonth)
        return HomeCard(highlight: true, onTap: { app.go(.finance) }) {
            Text(tr("Balance de \(month)", "\(month) balance"))
                .font(.subheadline.weight(.medium))
            DashboardAmount(minor: data.month.balanceMinor,
                            color: data.month.balanceMinor < 0 ? StatusColors.danger : palette.text)
                .padding(.top, 2)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Ingresos", "Income")).font(.subheadline.weight(.medium)).foregroundStyle(palette.textMuted)
                    DashboardAmount(minor: data.month.incomeMinor, color: StatusColors.success, large: false)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Gastos", "Expenses")).font(.subheadline.weight(.medium)).foregroundStyle(palette.textMuted)
                    DashboardAmount(minor: data.month.expenseMinor, color: StatusColors.danger, large: false)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 10)
            if let used = data.budgetUsed {
                let p = used.isFinite ? Int(used * 100) : 0
                Text(tr("Presupuesto usado: \(p) %", "Budget used: \(p)%"))
                    .font(.footnote.weight(.medium))
                    .contentTransition(.numericText(value: Double(p)))
                    .padding(.top, 12)
                ProgressBar(used).padding(.top, 6)
            }
        }
        .accessibilityIdentifier("dashboard.finance")
    }

    private var quickActions: some View {
        HStack(spacing: 8) {
            DashboardQuickAction(text: tr("Gasto", "Expense"), systemImage: "minus.circle") { sheet = .expense }
            DashboardQuickAction(text: tr("Ingreso", "Income"), systemImage: "plus.circle") { sheet = .income }
            DashboardQuickAction(text: tr("Compra", "Shopping"), systemImage: "cart.badge.plus") { sheet = .shopping }
            DashboardQuickAction(text: tr("Tarea", "Task"), systemImage: "checklist") { sheet = .task }
        }
    }
}

// MARK: - Pieces

/// Money amount that counts up from zero on first appearance and rolls its digits when it changes.
fileprivate struct DashboardAmount: View {
    let minor: Int64
    var color: Color
    var large: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int64 = 0
    @State private var started = false

    var body: some View {
        Text(money(shown))
            .font(large ? .system(size: 34, weight: .bold) : .title3.weight(.bold))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            .contentTransition(.numericText(value: Double(shown)))
            .onAppear {
                guard !started else { return }
                started = true
                if reduceMotion { shown = minor; return }
                // Two steps: a quick jump to most of the value, then a spring to the exact amount.
                withAnimation(.easeOut(duration: 0.25).delay(0.1)) { shown = minor * 7 / 10 }
                withAnimation(Motion.spring.delay(0.35)) { shown = minor }
            }
            .onChange(of: minor) { _, new in
                if reduceMotion { shown = new } else { withAnimation(Motion.spring) { shown = new } }
            }
            .accessibilityLabel(money(minor))
    }
}

/// Tonal square button of the quick-actions row.
fileprivate struct DashboardQuickAction: View {
    let text: String
    let systemImage: String
    let action: () -> Void
    @Environment(\.palette) private var palette
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .semibold))
                    .symbolEffect(.bounce, value: taps)
                Text(text)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 68)
            .foregroundStyle(palette.text)
            .background(palette.accentContainer, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

/// Assist chip linking to a module (open tasks, items to buy).
fileprivate struct DashboardChip: View {
    let systemImage: String
    let text: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Label(text, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .contentTransition(.numericText())
                .padding(.horizontal, 12)
                .frame(height: 34)
                .foregroundStyle(palette.text)
                .overlay(Capsule().strokeBorder(palette.outline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.94))
    }
}

// MARK: - Quick add sheets (Android's QuickShoppingDialog and TaskDialog for a new task)

fileprivate struct DashboardQuickShoppingSheet: View {
    @EnvironmentObject private var app: AppModel
    @State private var name = ""
    @State private var qty = "1"
    @State private var unit = Qty.defaultUnit

    var body: some View {
        FormSheet(tr("Agregar a compras", "Add to shopping"), saveLabel: tr("Agregar", "Add"), onSave: save) {
            TextInput(tr("Producto", "Item"), text: $name)
            QtyField(qty: $qty, unit: $unit)
        }
    }

    private func save() -> String? {
        let item = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if item.isEmpty { return tr("Escribe el producto.", "Enter an item.") }
        guard let q = Qty.parse(qty), q > 0 else { return tr("La cantidad no es válida.", "Invalid quantity.") }
        if let error = app.attempt({
            let list = try app.container.shopping.defaultList()
            try app.container.shopping.addItem(list.id, name, q, unit)
        }) { return error }
        app.say(tr("Agregado a la lista.", "Added to the list."), kind: .success)
        return nil
    }
}

fileprivate struct DashboardTaskSheet: View {
    @EnvironmentObject private var app: AppModel
    @State private var title = ""
    @State private var details = ""
    @State private var area = ""
    @State private var priority: Priority = .NORMAL
    @State private var due: LocalDate? = Dates.today()
    @State private var time: LocalTime?
    @State private var rule: String?
    @State private var remind = false

    var body: some View {
        FormSheet(tr("Nueva tarea", "New task"), onSave: save) {
            TextInput(tr("Título", "Title"), text: $title)
            TextInput(tr("Descripción (opcional)", "Description (optional)"), text: $details, multiline: true)
            TextInput(tr("Área o ambiente (Cocina, Baño…)", "Area or room (Kitchen, Bathroom…)"), text: $area)
            Dropdown(tr("Prioridad", "Priority"), options: Priority.allCases.map { ($0, $0.label) }, selection: $priority)
            DateField(tr("Fecha límite", "Due date"), date: $due)
            TimeField(time: $time)
            RecurrencePicker(rule: $rule, anchor: due)
            SwitchRow(tr("Recordarme", "Remind me"),
                      detail: tr("Notificación el día de la tarea (a la hora indicada o a las 9:00)", "Notification on the due date (at the set time or 9:00)"),
                      isOn: $remind)
        }
    }

    private func save() -> String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return tr("Escribe el título.", "Enter a title.") }
        if rule != nil && due == nil { return tr("Una tarea recurrente necesita fecha.", "A repeating task needs a due date.") }
        func blank(_ s: String) -> String? { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s }
        if let error = app.attempt({
            let hid = try app.container.store.hid
            let task = HomeTask(householdId: hid, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                description: blank(details), area: blank(area), priority: priority, status: .TODO,
                                dueOn: due?.iso, dueTime: time?.description, recurrenceRule: RecurrencePicker.pin(rule, due))
            try app.container.tasks.save(task, remind: remind)
        }) { return error }
        app.say(tr("Tarea guardada.", "Task saved."), kind: .success)
        return nil
    }
}
