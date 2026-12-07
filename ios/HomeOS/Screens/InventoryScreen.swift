import SwiftUI
import HomeOSKit

/// Stock by location, alerts (low / expiring), locations and the product catalog (Android's InventoryScreen).
struct InventoryScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette

    @StateObject private var stock = ShoppingLiveQuery<[StockRow]>([])
    @StateObject private var locations = ShoppingLiveQuery<[StorageLocation]>([])
    @StateObject private var products = ShoppingLiveQuery<[Product]>([])

    @State private var tab = 0
    @State private var filter = ""
    @State private var editing: StockRow?
    @State private var adding = false
    @State private var editLocation: StorageLocation?
    @State private var newLocation = false
    @State private var editProduct: Product?

    private var fab: Fab? {
        switch tab {
        case 0, 1: Fab(tr("Existencia", "Stock")) { adding = true }
        case 2: Fab(tr("Ubicación", "Location")) { newLocation = true }
        default: nil
        }
    }

    var body: some View {
        ScreenScaffold(tr("Inventario", "Inventory"), fab: fab) {
            VStack(spacing: 0) {
                SegmentedTabs(titles: [tr("Existencias", "Stock"), tr("Alertas", "Alerts"),
                                       tr("Ubicaciones", "Locations"), tr("Productos", "Products")],
                              selection: $tab)
                ZStack {
                    switch tab {
                    case 0: stockTab.transition(.opacity)
                    case 1: alertsTab.transition(.opacity)
                    case 2: locationsTab.transition(.opacity)
                    default: productsTab.transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .motion(Motion.quick, value: tab)
            }
        }
        .onAppear {
            let c = app.container
            stock.bind(c.store, c.inventory.tables) { try c.inventory.stock() }
            locations.bind(c.store, ["storage_location"]) { try c.inventory.locations() }
            products.bind(c.store, ["product"]) { try c.inventory.products() }
        }
        .sheet(isPresented: $adding) {
            InventoryStockForm(existing: nil, locations: locations.value).environmentObject(app)
        }
        .sheet(item: $editing) { row in
            InventoryStockForm(existing: row, locations: locations.value).environmentObject(app)
        }
        .sheet(isPresented: $newLocation) {
            InventoryLocationForm(existing: nil).environmentObject(app)
        }
        .sheet(item: $editLocation) { location in
            InventoryLocationForm(existing: location).environmentObject(app)
        }
        .sheet(item: $editProduct) { product in
            InventoryProductForm(existing: product).environmentObject(app)
        }
    }

    // MARK: Tabs

    private var stockTab: some View {
        let query = pantryTrim(filter)
        let rows = stock.value.filter { query.isEmpty || $0.product.name.localizedCaseInsensitiveContains(query) }
        let groups = InventoryGroup.make(rows)
        return HomeList {
            InventorySearchField(text: $filter)
                .homeRow(top: 10, bottom: 4)
            if stock.loaded && rows.isEmpty {
                EmptyState("shippingbox.fill", title: tr("Sin existencias", "No stock"),
                           message: tr("Registra productos con cantidad, mínimo deseado y vencimiento. Las compras cerradas también se suman aquí.",
                                       "Track items with quantity, minimum and expiry date. Finished shopping trips are added here too."))
                    .homeRow()
            }
            ForEach(groups) { group in
                Section {
                    ForEach(group.rows) { row in
                        InventoryStockRow(row: row) { editing = row }
                            .transition(.listItem)
                            .homeRow(top: 3, bottom: 3)
                            .rowSwipeActions(edit: { editing = row })
                    }
                } header: {
                    SectionTitle(group.name)
                        .padding(.horizontal, 16)
                        .listRowInsets(EdgeInsets())
                        .background(palette.background)
                }
            }
            Color.clear.frame(height: 88).homeRow()
        }
        .refreshable { await pantrySync(app) }
    }

    private var alertsTab: some View {
        let low = stock.value.filter { $0.low }
        let expiring = stock.value.filter { $0.expiresSoon && $0.item.quantityMilli > 0 }
            .sorted { ($0.item.expiresOn ?? "") < ($1.item.expiresOn ?? "") }
        return HomeList {
            SectionTitle(tr("Bajo inventario (\(low.count))", "Running low (\(low.count))")) {
                if !low.isEmpty {
                    Button(tr("Agregar a compras", "Add to shopping")) { addLowToShopping(low) }
                        .buttonStyle(.borderless)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.accent)
                }
            }
            .homeRow(top: 8, bottom: 0)
            if low.isEmpty {
                Text(tr("Nada por debajo del mínimo.", "Nothing below minimum."))
                    .font(.subheadline)
                    .foregroundStyle(palette.textMuted)
                    .homeRow()
            }
            ForEach(low.map { InventoryKeyed(id: "l" + $0.id, row: $0) }) { keyed in
                InventoryStockRow(row: keyed.row) { editing = keyed.row }
                    .transition(.listItem)
                    .homeRow(top: 3, bottom: 3)
            }
            SectionTitle(tr("Vencen en 7 días o menos (\(expiring.count))", "Expiring within 7 days (\(expiring.count))"))
                .homeRow(top: 12, bottom: 0)
            if expiring.isEmpty {
                Text(tr("Nada próximo a vencer.", "Nothing expiring soon."))
                    .font(.subheadline)
                    .foregroundStyle(palette.textMuted)
                    .homeRow()
            }
            ForEach(expiring.map { InventoryKeyed(id: "e" + $0.id, row: $0) }) { keyed in
                InventoryStockRow(row: keyed.row) { editing = keyed.row }
                    .transition(.listItem)
                    .homeRow(top: 3, bottom: 3)
            }
            Color.clear.frame(height: 88).homeRow()
        }
        .refreshable { await pantrySync(app) }
    }

    private var locationsTab: some View {
        let rows = stock.value
        return HomeList {
            Color.clear.frame(height: 4).homeRow(top: 0, bottom: 0)
            ForEach(Array(locations.value.enumerated()), id: \.element.id) { index, location in
                let n = rows.filter { $0.location?.id == location.id }.count
                ListRow(location.name, subtitle: tr("\(n) existencias", "\(n) items"), onTap: { editLocation = location },
                        leading: {
                            Image(systemName: "archivebox.fill")
                                .foregroundStyle(palette.accent)
                                .frame(width: 24)
                        })
                    .staggeredAppear(index)
                    .transition(.listItem)
                    .homeRow()
                    .rowSwipeActions(edit: { editLocation = location })
            }
            Color.clear.frame(height: 88).homeRow()
        }
    }

    private var productsTab: some View {
        HomeList {
            if products.loaded && products.value.isEmpty {
                Text(tr("El catálogo se llena al agregar existencias, compras o recetas.",
                        "The catalog fills up as you add stock, shopping items or recipes."))
                    .font(.subheadline)
                    .foregroundStyle(palette.textMuted)
                    .homeRow(top: 12)
            }
            ForEach(products.value) { p in
                ListRow(p.name,
                        subtitle: pantryJoin([p.category,
                                              tr("Unidad: \(Qty.unitLabel(p.defaultUnit))", "Unit: \(Qty.unitLabel(p.defaultUnit))"),
                                              p.barcode]),
                        onTap: { editProduct = p })
                    .transition(.listItem)
                    .homeRow()
                    .rowSwipeActions(edit: { editProduct = p })
            }
            Color.clear.frame(height: 88).homeRow()
        }
    }

    private func addLowToShopping(_ low: [StockRow]) {
        let c = app.container
        let model = app
        model.run {
            let list = try c.shopping.defaultList()
            let n = try c.shopping.addLowStock(list.id, low)
            let name = list.name
            await model.say(n == 0 ? tr("Ya estaban en la lista.", "Already on the list.")
                            : plural(n, tr("producto agregado", "item added"), tr("productos agregados", "items added"))
                                + tr(" a “\(name)”.", " to “\(name)”."),
                            kind: n == 0 ? .info : .success)
        }
    }
}

// MARK: - Pieces

private struct InventoryGroup: Identifiable {
    let name: String
    var rows: [StockRow]
    var id: String { name }

    /// Groups rows by location name, keeping the service's order (location sort order, then product name).
    static func make(_ rows: [StockRow]) -> [InventoryGroup] {
        var groups: [InventoryGroup] = []
        for r in rows {
            let key = r.location?.name ?? tr("Sin ubicación", "No location")
            if let i = groups.firstIndex(where: { $0.name == key }) {
                groups[i].rows.append(r)
            } else {
                groups.append(InventoryGroup(name: key, rows: [r]))
            }
        }
        return groups
    }
}

/// The same stock row can appear in two alert sections; this keeps list identities unique.
private struct InventoryKeyed: Identifiable {
    let id: String
    let row: StockRow
}

private struct InventorySearchField: View {
    @Binding var text: String
    @Environment(\.palette) private var palette
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(focused ? palette.accent : palette.textMuted)
            TextField(tr("Buscar", "Search"), text: $text)
                .focused($focused)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("inventory.search")
            if !text.isEmpty {
                Button {
                    Motion.animate { text = "" }
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(palette.textMuted)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(tr("Borrar", "Clear"))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(focused ? palette.accent : palette.outline, lineWidth: focused ? 1.5 : 1))
        .motion(Motion.quick, value: focused)
        .motion(value: text.isEmpty)
    }
}

/// Stock row with a status dot (expired red, low/expiring yellow, ok green) and quick −/+ buttons.
private struct InventoryStockRow: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    let row: StockRow
    let onTap: () -> Void
    @State private var bumps = 0
    @State private var drops = 0

    private var step: Int64 { ["g", "ml"].contains(row.item.unit) ? 100_000 : 1000 }

    private var dot: Color {
        if row.expired { return StatusColors.danger }
        if row.low || row.expiresSoon { return StatusColors.warning }
        return StatusColors.success
    }

    private var subtitle: String {
        pantryJoin([
            row.item.minQuantityMilli.map { tr("Mín. \(Qty.format($0))", "Min. \(Qty.format($0))") },
            row.item.expiresOn.map { (row.expired ? tr("Venció ", "Expired ") : tr("Vence ", "Expires ")) + Dates.showIso($0) },
        ])
    }

    var body: some View {
        ListRow(row.product.name, subtitle: subtitle, trailing: pantryQty(row.item.quantityMilli, row.item.unit),
                trailingColor: row.low ? StatusColors.warning : nil, dot: dot, onTap: onTap, accessory: {
            HStack(spacing: 0) {
                Button {
                    drops += 1
                    adjust(-step, .CONSUME)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.85))
                .disabled(row.item.quantityMilli <= 0)
                .opacity(row.item.quantityMilli <= 0 ? 0.35 : 1)
                .accessibilityLabel(tr("Consumir", "Use"))
                Button {
                    bumps += 1
                    adjust(step, .ADJUST)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.85))
                .accessibilityLabel(tr("Sumar", "Add"))
            }
            .foregroundStyle(palette.text)
        })
        .sensoryFeedback(.decrease, trigger: drops)
        .sensoryFeedback(.increase, trigger: bumps)
    }

    private func adjust(_ delta: Int64, _ reason: MovementReason) {
        let c = app.container
        let id = row.item.id
        app.run { _ = try c.inventory.adjust(id, delta, reason) }
    }
}

// MARK: - Sheets

private struct InventoryStockForm: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let existing: StockRow?
    let locations: [StorageLocation]

    @State private var name: String
    @State private var qty: String
    @State private var unit: String
    @State private var min: String
    @State private var expires: LocalDate?
    @State private var locationId: String?
    @State private var discard = false
    @State private var movements: [InventoryMovement] = []

    init(existing: StockRow?, locations: [StorageLocation]) {
        self.existing = existing
        self.locations = locations
        _name = State(initialValue: existing?.product.name ?? "")
        _qty = State(initialValue: Qty.format(existing?.item.quantityMilli ?? 1000))
        _unit = State(initialValue: existing?.item.unit ?? Qty.defaultUnit)
        _min = State(initialValue: existing?.item.minQuantityMilli.map { Qty.format($0) } ?? "")
        _expires = State(initialValue: LocalDate.parse(existing?.item.expiresOn))
        _locationId = State(initialValue: existing?.item.locationId ?? Defaults.PANTRY.firstIn(locations, { $0.name })?.id)
    }

    private var locationOptions: [(String?, String)] {
        var options: [(String?, String)] = [(nil, tr("Sin ubicación", "No location"))]
        options += locations.map { (Optional($0.id), $0.name) }
        return options
    }

    var body: some View {
        FormSheet(existing?.product.name ?? tr("Nueva existencia", "New stock item"), onSave: save, onDelete: deleteAction) {
            TextInput(tr("Producto", "Item"), text: $name)
            QtyField(qty: $qty, unit: $unit)
            TextInput(tr("Mínimo deseado (alerta de bajo inventario)", "Minimum (low-stock alert)"),
                      text: Binding(get: { min }, set: { min = $0.filter { c in c.isNumber || c == "," || c == "." } }),
                      keyboard: .decimalPad)
            DateField(tr("Vence el (opcional)", "Expires on (optional)"), date: $expires)
            Dropdown(tr("Ubicación", "Location"), options: locationOptions, selection: $locationId)
            if let existing, existing.item.quantityMilli > 0 {
                Button {
                    discard = true
                } label: {
                    Label(tr("Desechar todo (vencido o dañado)", "Discard all (expired or damaged)"), systemImage: "trash.slash")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(StatusColors.warning)
            }
            if !movements.isEmpty {
                SectionTitle(tr("Movimientos", "Movements"))
                ForEach(movements) { m in
                    InventoryMovementRow(movement: m, unit: existing?.item.unit ?? unit)
                }
            }
        }
        .confirmDialog(isPresented: $discard, title: tr("Desechar", "Discard"), message: discardMessage,
                       confirm: tr("Desechar", "Discard"), onConfirm: discardAll)
        .onAppear {
            if let existing { movements = (try? app.container.inventory.movements(existing.item.id)) ?? [] }
        }
    }

    private var discardMessage: String {
        guard let e = existing else { return "" }
        let q = pantryQty(e.item.quantityMilli, e.item.unit)
        return tr("Se registrará la salida de \(q).", "\(q) will be logged as discarded.")
    }

    private func discardAll() {
        guard let e = existing else { return }
        let c = app.container
        let reason: MovementReason = e.expired ? .EXPIRED : .DISCARD
        app.run(tr("Registrado como desechado.", "Logged as discarded.")) {
            _ = try c.inventory.adjust(e.item.id, -e.item.quantityMilli, reason)
        }
        dismiss()
    }

    private var deleteAction: (() -> Void)? {
        guard let e = existing else { return nil }
        let c = app.container
        let model = app
        return { model.run(tr("Existencia eliminada.", "Stock item deleted.")) { try c.inventory.deleteItem(e.item.id) } }
    }

    private func save() -> String? {
        let clean = pantryTrim(name)
        if clean.isEmpty { return tr("Escribe el producto.", "Enter an item.") }
        guard let q = Qty.parse(qty) else { return tr("La cantidad no es válida.", "Invalid quantity.") }
        var minimum: Int64?
        if !pantryTrim(min).isEmpty {
            guard let m = Qty.parse(min) else { return tr("El mínimo no es válido.", "Invalid minimum.") }
            minimum = m
        }
        let c = app.container
        let u = unit, exp = expires, loc = locationId
        let base = existing?.item
        let error = app.attempt {
            let product = try c.inventory.productNamed(clean, unit: u)
            var item: InventoryItem
            if let base { item = base } else { item = InventoryItem(householdId: try c.store.hid, productId: product.id) }
            item.productId = product.id
            item.quantityMilli = q
            item.unit = u
            item.minQuantityMilli = minimum
            item.expiresOn = exp?.iso
            item.locationId = loc
            _ = try c.inventory.saveItem(item)
        }
        if error == nil { app.say(tr("Inventario actualizado.", "Inventory updated."), kind: .success) }
        return error
    }
}

private struct InventoryMovementRow: View {
    let movement: InventoryMovement
    let unit: String
    @Environment(\.palette) private var palette

    var body: some View {
        let positive = movement.deltaMilli > 0
        HStack(spacing: 10) {
            Image(systemName: positive ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .foregroundStyle(positive ? StatusColors.success : StatusColors.warning)
            VStack(alignment: .leading, spacing: 1) {
                Text(movement.reason.label).font(.subheadline.weight(.medium))
                Text(Dates.showDateTime(movement.occurredAt)).font(.caption).foregroundStyle(palette.textMuted)
            }
            Spacer()
            Text((positive ? "+" : "−") + pantryQty(abs(movement.deltaMilli), unit))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(positive ? StatusColors.success : palette.text)
        }
        .padding(.vertical, 4)
    }
}

private struct InventoryLocationForm: View {
    @EnvironmentObject var app: AppModel
    let existing: StorageLocation?
    @State private var name: String

    init(existing: StorageLocation?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva ubicación", "New location") : tr("Editar ubicación", "Edit location"),
                  onSave: save, onDelete: deleteAction) {
            TextInput(tr("Nombre (Nevera, Despensa, Baño…)", "Name (Fridge, Pantry, Bathroom…)"), text: $name)
        }
    }

    private var deleteAction: (() -> Void)? {
        guard let l = existing else { return nil }
        let c = app.container
        let model = app
        return { model.run(tr("Ubicación eliminada.", "Location deleted.")) { try c.inventory.deleteLocation(l.id) } }
    }

    private func save() -> String? {
        let clean = pantryTrim(name)
        if clean.isEmpty { return tr("Escribe un nombre.", "Enter a name.") }
        let c = app.container
        return app.attempt {
            var l: StorageLocation
            if let existing { l = existing } else { l = StorageLocation(householdId: try c.store.hid, name: clean, sortOrder: 50) }
            l.name = clean
            _ = try c.inventory.saveLocation(l)
        }
    }
}

private struct InventoryProductForm: View {
    @EnvironmentObject var app: AppModel
    let existing: Product
    @State private var name: String
    @State private var unit: String
    @State private var category: String
    @State private var barcode: String

    init(existing: Product) {
        self.existing = existing
        _name = State(initialValue: existing.name)
        _unit = State(initialValue: existing.defaultUnit)
        _category = State(initialValue: existing.category ?? "")
        _barcode = State(initialValue: existing.barcode ?? "")
    }

    private var unitOptions: [(String, String)] {
        var codes = Qty.units
        if !codes.contains(unit) { codes.append(unit) }
        return codes.map { ($0, Qty.unitLabel($0)) }
    }

    var body: some View {
        FormSheet(tr("Producto", "Product"), onSave: save) {
            TextInput(tr("Nombre", "Name"), text: $name)
            Dropdown(tr("Unidad por defecto", "Default unit"), options: unitOptions, selection: $unit)
            TextInput(tr("Categoría (Lácteos, Aseo…)", "Category (Dairy, Cleaning…)"), text: $category)
            TextInput(tr("Código de barras (opcional)", "Barcode (optional)"), text: $barcode)
        }
    }

    private func save() -> String? {
        if pantryTrim(name).isEmpty { return tr("Escribe un nombre.", "Enter a name.") }
        let c = app.container
        var p = existing
        p.name = name
        p.defaultUnit = unit
        p.category = pantryTrim(category).isEmpty ? nil : pantryTrim(category)
        p.barcode = pantryTrim(barcode).isEmpty ? nil : pantryTrim(barcode)
        let product = p
        let error = app.attempt { _ = try c.inventory.saveProduct(product) }
        if error == nil { app.say(tr("Producto guardado.", "Product saved."), kind: .success) }
        return error
    }
}
