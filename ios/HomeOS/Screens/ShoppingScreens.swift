import SwiftUI
import HomeOSKit

// MARK: - Lists

/// Active shopping lists with estimates and progress, plus completed trips (Android's ShoppingScreen).
struct ShoppingScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @StateObject private var lists = ShoppingLiveQuery<[ListSummary]>([])
    @State private var newList = false

    var body: some View {
        let active = lists.value.filter { $0.list.status == .ACTIVE }
        let done = Array(lists.value.filter { $0.list.status == .COMPLETED }.prefix(20))
        ScreenScaffold(tr("Compras", "Shopping"), fab: Fab(tr("Lista", "List")) { newList = true }) {
            HomeList {
                if lists.loaded && active.isEmpty {
                    EmptyState("cart.fill", title: tr("Sin listas activas", "No active lists"),
                               message: tr("Crea una lista de mercado. Al cerrarla se registra el gasto y se actualiza el inventario.",
                                           "Create a grocery list. Closing it records the expense and updates your inventory."))
                        .homeRow(top: 8)
                }
                ForEach(Array(active.enumerated()), id: \.element.id) { index, summary in
                    ShoppingListCard(summary: summary) { app.go(.shoppingList(id: summary.list.id)) }
                        .staggeredAppear(index)
                        .transition(.listItem)
                        .homeRow()
                        .accessibilityIdentifier("shopping.list.\(index)")
                }
                if !done.isEmpty {
                    SectionTitle(tr("Compras cerradas", "Completed trips"))
                        .homeRow(top: 8, bottom: 0)
                    ForEach(done) { summary in
                        ListRow(summary.list.name,
                                subtitle: pantryJoin([summary.list.completedAt.map { Dates.showDateTime($0) }, summary.list.storeName]),
                                trailing: money(summary.actualMinor), muted: true,
                                onTap: { app.go(.shoppingList(id: summary.list.id)) })
                            .transition(.listItem)
                            .homeRow()
                    }
                }
                Color.clear.frame(height: 88).homeRow()
            }
            .refreshable { await pantrySync(app) }
        }
        .onAppear {
            let c = app.container
            lists.bind(c.store, c.shopping.tables) { try c.shopping.lists() }
        }
        .sheet(isPresented: $newList) {
            ShoppingListForm(existing: nil).environmentObject(app)
        }
    }
}

private struct ShoppingListCard: View {
    let summary: ListSummary
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let total = summary.pending + summary.purchased
        HomeCard(onTap: onTap) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.list.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(pantryJoin([summary.list.storeName,
                                     plural(summary.pending, tr("pendiente", "pending"), tr("pendientes", "pending")),
                                     plural(summary.purchased, tr("comprado", "bought"), tr("comprados", "bought"))]))
                        .font(.footnote)
                        .foregroundStyle(palette.textMuted)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(money(summary.estimatedMinor))
                        .font(.headline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    Text(tr("estimado", "estimated"))
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                }
            }
            .motion(value: summary)
            if total > 0 {
                ProgressBar(Double(summary.purchased) / Double(total), color: palette.accent, height: 6)
                    .padding(.top, 12)
            }
        }
    }
}

private struct ShoppingListForm: View {
    @EnvironmentObject var app: AppModel
    let existing: ShoppingList?
    var onDeleted: (() -> Void)?
    @State private var name: String
    @State private var storeName: String

    init(existing: ShoppingList?, onDeleted: (() -> Void)? = nil) {
        self.existing = existing
        self.onDeleted = onDeleted
        _name = State(initialValue: existing?.name ?? Defaults.GROCERY_LIST.label)
        _storeName = State(initialValue: existing?.storeName ?? "")
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva lista", "New list") : tr("Editar lista", "Edit list"),
                  onSave: save, onDelete: deleteAction) {
            TextInput(tr("Nombre", "Name"), text: $name)
            TextInput(tr("Tienda (D1, Ara, Éxito…; opcional)", "Store (optional)"), text: $storeName)
        }
    }

    private var deleteAction: (() -> Void)? {
        guard let list = existing else { return nil }
        let c = app.container
        let model = app
        let after = onDeleted
        return {
            model.run(tr("Lista eliminada.", "List deleted.")) { try c.shopping.deleteList(list.id) }
            after?()
        }
    }

    private func save() -> String? {
        let clean = pantryTrim(name)
        if clean.isEmpty { return tr("Escribe un nombre.", "Enter a name.") }
        let store = pantryTrim(storeName)
        let c = app.container
        return app.attempt {
            var list: ShoppingList
            if let existing { list = existing } else { list = ShoppingList(householdId: try c.store.hid, name: clean) }
            list.name = clean
            list.storeName = store.isEmpty ? nil : store
            _ = try c.shopping.saveList(list)
        }
    }
}

// MARK: - One list

/// Items of a list with check-off, pricing, skip, close-trip and low-stock suggestions (Android's ShoppingListScreen).
struct ShoppingListScreen: View {
    @EnvironmentObject var app: AppModel
    let listId: String
    @Environment(\.palette) private var palette

    @StateObject private var list = ShoppingLiveQuery<ShoppingList?>(nil)
    @StateObject private var items = ShoppingLiveQuery<[ShoppingItem]>([])
    @StateObject private var low = ShoppingLiveQuery<[StockRow]>([])

    @State private var editing: ShoppingItem?
    @State private var adding = false
    @State private var editList = false
    @State private var closing = false
    @State private var pricing: ShoppingItem?
    /// Items shown as checked while their price sheet is open, so the check-off animates right away.
    @State private var optimistic: Set<String> = []

    var body: some View {
        ZStack {
            if let l = list.value {
                content(l)
            } else {
                ScreenScaffold(tr("Lista de compras", "Shopping list")) {
                    if !list.loaded { LoadingView() }
                }
            }
        }
        .onAppear {
            let c = app.container
            let id = listId
            list.bind(c.store, c.shopping.tables) { try c.shopping.list(id) }
            items.bind(c.store, c.shopping.tables) { try c.shopping.items(id) }
            low.bind(c.store, c.inventory.tables) { try c.inventory.lowStock() }
        }
        .sheet(isPresented: $adding) {
            ShoppingItemForm(listId: listId, existing: nil).environmentObject(app)
        }
        .sheet(item: $editing) { item in
            ShoppingItemForm(listId: listId, existing: item).environmentObject(app)
        }
        .sheet(item: $pricing, onDismiss: {
            Motion.animate { optimistic.removeAll() }
        }) { item in
            ShoppingPriceForm(item: item).environmentObject(app)
        }
        .sheet(isPresented: $editList) {
            if let l = list.value {
                ShoppingListForm(existing: l, onDeleted: { app.back() }).environmentObject(app)
            }
        }
        .sheet(isPresented: $closing) {
            if let l = list.value {
                ShoppingCloseForm(list: l, items: items.value, onClosed: { app.back() }).environmentObject(app)
            }
        }
    }

    @ViewBuilder
    private func content(_ l: ShoppingList) -> some View {
        let readOnly = l.status != .ACTIVE
        ScreenScaffold(l.name, subtitle: l.storeName,
                       fab: readOnly ? nil : Fab(tr("Producto", "Item")) { adding = true },
                       actions: {
                           if !readOnly {
                               IconAction("pencil", label: tr("Editar lista", "Edit list")) { editList = true }
                           }
                       }) {
            HomeList {
                summaryCard(readOnly: readOnly)
                    .homeRow(top: 8)
                if !readOnly && !low.value.isEmpty {
                    lowStockCard
                        .transition(.rise)
                        .homeRow()
                }
                if items.loaded && items.value.isEmpty {
                    EmptyState("cart.badge.plus", title: tr("Lista vacía", "Empty list"),
                               message: tr("Agrega productos con cantidad y precio estimado.", "Add items with quantity and estimated price."))
                        .homeRow()
                }
                ForEach(items.value) { item in
                    itemRow(item, readOnly: readOnly)
                        .transition(.listItem)
                        .homeRow(top: 3, bottom: 3)
                }
                Color.clear.frame(height: 88).homeRow()
            }
            .refreshable { await pantrySync(app) }
        }
    }

    // MARK: Cards

    private func summaryCard(readOnly: Bool) -> some View {
        let s = app.container.shopping
        let all = items.value
        let purchased = all.filter { $0.status == .PURCHASED }
        let counted = all.filter { $0.status != .SKIPPED }
        let estimated = counted.reduce(Int64(0)) { $0 + s.lineEstimate($1) }
        let inCart = purchased.reduce(Int64(0)) { $0 + ($1.actualPriceMinor ?? s.lineEstimate($1)) }
        let progress = counted.isEmpty ? 0 : Double(purchased.count) / Double(counted.count)
        return HomeCard(highlight: true) {
            HStack(alignment: .top) {
                StatValue(tr("Estimado", "Estimated"), money(estimated))
                    .frame(maxWidth: .infinity, alignment: .leading)
                StatValue(tr("En el carrito", "In cart"), money(inCart))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !counted.isEmpty {
                ProgressBar(progress, color: palette.accent, height: 6)
                    .padding(.top, 12)
            }
            if !readOnly && !purchased.isEmpty {
                Button {
                    closing = true
                } label: {
                    Label(tr("Cerrar compra", "Finish shopping"), systemImage: "checkmark.circle.fill")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .padding(.top, 12)
                .transition(.rise)
                .accessibilityIdentifier("shopping.close")
            }
        }
        .motion(value: purchased.count)
    }

    private var lowStockCard: some View {
        let rows = low.value
        let c = app.container
        let id = listId
        let model = app
        return HomeCard {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(StatusColors.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text(plural(rows.count, tr("producto", "item"), tr("productos", "items")) + tr(" con bajo inventario", " running low"))
                        .font(.subheadline.weight(.semibold))
                    Text(rows.prefix(5).map { $0.product.name }.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(2)
                }
            }
            Button(tr("Agregar a esta lista", "Add to this list")) {
                model.run {
                    let n = try c.shopping.addLowStock(id, rows)
                    await model.say(n == 0 ? tr("Ya estaban en la lista.", "Already on the list.")
                                    : plural(n, tr("producto agregado", "item added"), tr("productos agregados", "items added")) + ".",
                                    kind: n == 0 ? .info : .success)
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.accent)
            .padding(.top, 10)
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func itemRow(_ item: ShoppingItem, readOnly: Bool) -> some View {
        let s = app.container.shopping
        let estimate = s.lineEstimate(item)
        let price: Int64? = item.actualPriceMinor ?? (estimate > 0 ? estimate : nil)
        let subtitle = pantryJoin([pantryQty(item.quantityMilli, item.unit),
                                   item.priority != .NORMAL ? item.priority.label : nil,
                                   item.origin != .MANUAL ? item.origin.label : nil])
        if item.status == .SKIPPED {
            ListRow(item.name, subtitle: pantryJoin([subtitle, ItemStatus.SKIPPED.label]), trailing: price.map { money($0) },
                    trailingColor: palette.textMuted, muted: true,
                    onTap: readOnly ? nil : { editing = item },
                    leading: {
                        Image(systemName: "minus.circle")
                            .font(.system(size: 22))
                            .foregroundStyle(palette.textMuted)
                            .frame(width: 32, height: 32)
                    })
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if !readOnly {
                        Button(role: .destructive) { delete(item) } label: { Label(tr("Eliminar", "Delete"), systemImage: "trash") }
                            .tint(StatusColors.danger)
                    }
                }
        } else {
            let checked = item.status == .PURCHASED || optimistic.contains(item.id)
            CheckRow(item.name, subtitle: subtitle, trailing: price.map { money($0) }, checked: checked,
                     onToggle: { if !readOnly { toggle(item) } },
                     onTap: readOnly ? nil : { editing = item }) {
                if item.priority == .HIGH || item.priority == .URGENT {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(item.priority == .URGENT ? StatusColors.danger : StatusColors.warning)
                        .accessibilityLabel(tr("Prioridad alta", "High priority"))
                }
            }
            .allowsHitTesting(!readOnly)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if !readOnly {
                    Button { toggle(item) } label: {
                        Label(checked ? ItemStatus.PENDING.label : ItemStatus.PURCHASED.label,
                              systemImage: checked ? "arrow.uturn.backward.circle" : "checkmark.circle")
                    }
                    .tint(checked ? StatusColors.warning : StatusColors.success)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if !readOnly {
                    Button(role: .destructive) { delete(item) } label: { Label(tr("Eliminar", "Delete"), systemImage: "trash") }
                        .tint(StatusColors.danger)
                    Button { editing = item } label: { Label(tr("Editar", "Edit"), systemImage: "pencil") }
                        .tint(StatusColors.info)
                }
            }
        }
    }

    /// Checking a pending item without a price asks for what was paid (optional); everything else toggles directly.
    private func toggle(_ item: ShoppingItem) {
        guard item.status != .SKIPPED else { return }
        if item.status != .PURCHASED && item.actualPriceMinor == nil {
            Motion.animate { _ = optimistic.insert(item.id) }
            pricing = item
        } else {
            let c = app.container
            app.run { _ = try c.shopping.togglePurchased(item) }
        }
    }

    private func delete(_ item: ShoppingItem) {
        let c = app.container
        app.run { try c.shopping.deleteItem(item.id) }
    }
}

// MARK: - Sheets

/// "Bought: …" with the optional price paid for the line.
private struct ShoppingPriceForm: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    let item: ShoppingItem
    @State private var price: String

    init(item: ShoppingItem) {
        self.item = item
        let estimate = (item.estimatedPriceMinor ?? 0) * item.quantityMilli / 1000
        _price = State(initialValue: Money.editable(estimate > 0 ? estimate : nil))
    }

    var body: some View {
        FormSheet(tr("Comprado: \(item.name)", "Bought: \(item.name)"), saveLabel: tr("Marcar comprado", "Mark as bought"), onSave: save) {
            Text(pantryQty(item.quantityMilli, item.unit))
                .foregroundStyle(palette.textMuted)
            MoneyField(tr("Precio pagado por la línea (opcional)", "Price paid for this line (optional)"), text: $price)
        }
    }

    private func save() -> String? {
        let p = moneyOrNil(price)
        if !pantryTrim(price).isEmpty && p == nil { return tr("El precio no es válido.", "Invalid price.") }
        let c = app.container
        let current = item
        return app.attempt { _ = try c.shopping.togglePurchased(current, actualMinor: p) }
    }
}

/// Add or edit an item: catalog suggestions with the last price paid, quantity/unit, estimate and priority.
private struct ShoppingItemForm: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let listId: String
    let existing: ShoppingItem?

    @StateObject private var products = ShoppingLiveQuery<[Product]>([])
    @State private var name: String
    @State private var qty: String
    @State private var unit: String
    @State private var priority: Priority
    @State private var price: String
    @State private var lastPrice: Int64?

    init(listId: String, existing: ShoppingItem?) {
        self.listId = listId
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _qty = State(initialValue: Qty.format(existing?.quantityMilli ?? 1000))
        _unit = State(initialValue: existing?.unit ?? Qty.defaultUnit)
        _priority = State(initialValue: existing?.priority ?? .NORMAL)
        _price = State(initialValue: Money.editable(existing?.estimatedPriceMinor))
    }

    private var suggestions: [Product] {
        let typed = pantryTrim(name)
        guard existing == nil, typed.count >= 2 else { return [] }
        return Array(products.value.filter {
            $0.name.localizedCaseInsensitiveContains(typed) && $0.name.caseInsensitiveCompare(typed) != .orderedSame
        }.prefix(4))
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Agregar producto", "Add item") : tr("Editar producto", "Edit item"),
                  onSave: save, onDelete: deleteAction) {
            TextInput(tr("Producto", "Item"), text: $name)
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { p in
                            Chip(p.name, systemImage: "sparkle.magnifyingglass", selected: false) { pick(p) }
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .transition(.rise)
            }
            QtyField(qty: $qty, unit: $unit)
            MoneyField(tr("Precio estimado por unidad (opcional)", "Estimated price per unit (optional)"), text: $price)
            if let lastPrice {
                Text(tr("Último precio pagado: \(money(lastPrice)) por \(Qty.unitLabel(unit))",
                        "Last price paid: \(money(lastPrice)) per \(Qty.unitLabel(unit))"))
                    .font(.footnote)
                    .foregroundStyle(palette.textMuted)
                    .transition(.rise)
            }
            Dropdown(tr("Prioridad", "Priority"), options: Priority.allCases.map { ($0, $0.label) }, selection: $priority)
            if let existing, existing.status == .PENDING {
                Button {
                    let c = app.container
                    app.run { _ = try c.shopping.skip(existing) }
                    dismiss()
                } label: {
                    Label(tr("Descartar (no se comprará)", "Skip (won't be bought)"), systemImage: "minus.circle")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(palette.accent)
            }
        }
        .motion(value: suggestions.map(\.id))
        .motion(value: lastPrice)
        .onAppear {
            let c = app.container
            products.bind(c.store, ["product"]) { try c.inventory.products() }
        }
    }

    private func pick(_ p: Product) {
        name = p.name
        unit = p.defaultUnit
        let last = try? app.container.shopping.lastPrice(p.id)
        lastPrice = last
        if pantryTrim(price).isEmpty, let last { price = Money.editable(last) }
    }

    private var deleteAction: (() -> Void)? {
        guard let item = existing else { return nil }
        let c = app.container
        let model = app
        return { model.run { try c.shopping.deleteItem(item.id) } }
    }

    private func save() -> String? {
        let clean = pantryTrim(name)
        if clean.isEmpty { return tr("Escribe el producto.", "Enter an item.") }
        guard let q = Qty.parse(qty), q > 0 else { return tr("La cantidad no es válida.", "Invalid quantity.") }
        let p = moneyOrNil(price)
        if !pantryTrim(price).isEmpty && p == nil { return tr("El precio no es válido.", "Invalid price.") }
        let c = app.container
        let id = listId
        let u = unit, pr = priority
        return app.attempt {
            if var x = existing {
                x.name = clean; x.quantityMilli = q; x.unit = u; x.priority = pr; x.estimatedPriceMinor = p
                _ = try c.shopping.saveItem(x)
            } else {
                _ = try c.shopping.addItem(id, clean, q, u, priority: pr, estimatedMinor: p)
            }
        }
    }
}

/// Finish the trip: one expense (account/category/total) and/or purchased quantities added to inventory.
private struct ShoppingCloseForm: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    let list: ShoppingList
    let items: [ShoppingItem]
    let onClosed: () -> Void

    @State private var accounts: [Account] = []
    @State private var categories: [FinanceCategory] = []
    @State private var total: String
    @State private var expense = true
    @State private var stock = true
    @State private var accountId: String?
    @State private var categoryId: String?

    init(list: ShoppingList, items: [ShoppingItem], onClosed: @escaping () -> Void) {
        self.list = list
        self.items = items
        self.onClosed = onClosed
        let sum = items.filter { $0.status == .PURCHASED }
            .reduce(Int64(0)) { $0 + ($1.actualPriceMinor ?? ($1.estimatedPriceMinor ?? 0) * $1.quantityMilli / 1000) }
        _total = State(initialValue: Money.editable(sum > 0 ? sum : nil))
    }

    private var purchasedCount: Int { items.filter { $0.status == .PURCHASED }.count }

    var body: some View {
        FormSheet(tr("Cerrar compra", "Finish shopping"), saveLabel: tr("Cerrar", "Finish"), onSave: save) {
            Text(plural(purchasedCount, tr("producto comprado", "item bought"), tr("productos comprados", "items bought"))
                 + tr(". Los pendientes pasarán a una lista nueva.", ". Pending items will move to a new list."))
                .foregroundStyle(palette.textMuted)
            SwitchRow(tr("Registrar el gasto", "Record the expense"), isOn: $expense)
            if expense {
                VStack(alignment: .leading, spacing: 14) {
                    MoneyField(tr("Total pagado (\(Money.currency))", "Total paid (\(Money.currency))"), text: $total)
                    Dropdown(tr("Cuenta", "Account"), options: accounts.map { (Optional($0.id), $0.name) }, selection: $accountId)
                    Dropdown(tr("Categoría", "Category"), options: categories.map { (Optional($0.id), $0.name) }, selection: $categoryId)
                }
                .transition(.rise)
            }
            SwitchRow(tr("Sumar al inventario", "Add to inventory"),
                      detail: tr("Agrega las cantidades compradas a tus existencias", "Adds the purchased quantities to your stock"),
                      isOn: $stock)
        }
        .motion(value: expense)
        .onAppear(perform: load)
    }

    private func load() {
        let f = app.container.finance
        accounts = (try? f.accounts()) ?? []
        categories = (try? f.categories(.EXPENSE)) ?? []
        if accountId == nil { accountId = accounts.first?.id }
        if categoryId == nil { categoryId = Defaults.GROCERIES.firstIn(categories, { $0.name })?.id ?? categories.first?.id }
    }

    private func save() -> String? {
        var minor: Int64?
        if expense {
            guard let m = parseRequiredMoney(total) else { return tr("Escribe el total pagado.", "Enter the total paid.") }
            minor = m
        }
        let c = app.container
        let id = list.id
        let createExpense = expense, addStock = stock, account = accountId, category = categoryId
        var result: CloseResult?
        let error = app.attempt {
            result = try c.shopping.closeList(id, createExpense: createExpense, accountId: account, categoryId: category,
                                              addToInventory: addStock, totalOverrideMinor: minor)
        }
        if error == nil, let r = result {
            var text = tr("Compra cerrada", "Shopping finished")
            if let e = r.expense { text += tr(" · gasto de \(money(e.amountMinor))", " · \(money(e.amountMinor)) expense") }
            if r.stockedItems > 0 {
                text += " · " + plural(r.stockedItems, tr("producto", "item"), tr("productos", "items")) + tr(" al inventario", " added to inventory")
            }
            app.say(text, kind: .success)
            onClosed()
        }
        return error
    }
}

/// Dashboard quick add (Android's QuickShoppingDialog): puts an item on the default active list.
struct ShoppingQuickAddSheet: View {
    @EnvironmentObject var app: AppModel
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
        let clean = pantryTrim(name)
        if clean.isEmpty { return tr("Escribe el producto.", "Enter an item.") }
        guard let q = Qty.parse(qty), q > 0 else { return tr("La cantidad no es válida.", "Invalid quantity.") }
        let c = app.container
        let u = unit
        let error = app.attempt {
            let list = try c.shopping.defaultList()
            _ = try c.shopping.addItem(list.id, clean, q, u)
        }
        if error == nil { app.say(tr("Agregado a la lista.", "Added to the list."), kind: .success) }
        return error
    }
}
