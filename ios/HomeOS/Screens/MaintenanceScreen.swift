import SwiftUI
import Combine
import HomeOSKit

/// Assets, repairs (a resolved repair with a cost becomes an expense) and preventive maintenance plans.
struct MaintenanceScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @StateObject private var data = MaintenanceData()
    @State private var tab = 0
    @State private var sheet: MaintenanceSheet?
    @State private var deleting: MaintenanceDeletion?

    var body: some View {
        ScreenScaffold(tr("Mantenimiento", "Maintenance"), fab: fab) {
            VStack(spacing: 0) {
                SegmentedTabs(titles: [tr("Reparaciones", "Repairs"), tr("Preventivo", "Preventive"), tr("Activos", "Assets")], selection: $tab)
                HomeList {
                    switch tab {
                    case 0: repairRows
                    case 1: planRows
                    default: assetRows
                    }
                    Color.clear.frame(height: 80).homeRow()
                }
                .motion(value: tab)
            }
        }
        .task { data.bind(app.container) }
        .sheet(item: $sheet) { s in
            switch s {
            case .repair(let r): MaintenanceRepairForm(existing: r, assets: data.assets)
            case .plan(let p): MaintenancePlanForm(existing: p, assets: data.assets)
            case .asset(let a): MaintenanceAssetForm(existing: a)
            case .done(let id): MaintenancePlanDoneForm(planId: id)
            }
        }
        .confirmDialog(item: $deleting, title: tr("Eliminar", "Delete"), message: { $0.title }) { d in
            app.run {
                switch d {
                case .repair(let r): try app.container.maintenance.deleteRepair(r.id)
                case .plan(let p): try app.container.maintenance.deletePlan(p.id)
                case .asset(let a): try app.container.maintenance.deleteAsset(a.id)
                }
            }
        }
    }

    private var fab: Fab {
        switch tab {
        case 0: Fab(tr("Reparación", "Repair")) { sheet = .repair(nil) }
        case 1: Fab(tr("Preventivo", "Preventive")) { sheet = .plan(nil) }
        default: Fab(tr("Activo", "Asset")) { sheet = .asset(nil) }
        }
    }

    // MARK: Repairs

    @ViewBuilder private var repairRows: some View {
        if data.repairs.isEmpty {
            EmptyState("wrench.and.screwdriver.fill", title: tr("Sin reparaciones", "No repairs"),
                       message: tr("Registra daños, el proveedor y el costo. Al resolverla, el costo se registra como gasto.",
                                   "Log damage, the provider and the cost. When it's resolved, the cost is recorded as an expense."))
                .homeRow()
        }
        ForEach(data.repairs) { r in
            let parts: [String?] = [r.status.label, r.assetId.flatMap { data.assetName[$0] }, r.provider, Dates.showIso(r.scheduledOn ?? r.reportedOn)]
            ListRow(r.title, subtitle: parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                    trailing: r.costMinor.map(money),
                    dot: severityColor(r.severity),
                    muted: r.status == .RESOLVED || r.status == .CANCELLED,
                    onTap: { sheet = .repair(r) })
                .homeRow()
                .transition(.listItem)
                .rowSwipeActions(edit: { sheet = .repair(r) }, delete: { deleting = .repair(r) })
        }
    }

    private func severityColor(_ s: Severity) -> Color {
        switch s {
        case .CRITICAL: StatusColors.danger
        case .HIGH: StatusColors.warning
        case .MEDIUM: StatusColors.info
        case .LOW: StatusColors.muted
        }
    }

    // MARK: Plans

    @ViewBuilder private var planRows: some View {
        if data.plans.isEmpty {
            EmptyState("calendar.badge.clock", title: tr("Sin mantenimiento preventivo", "No preventive maintenance"),
                       message: tr("Ej.: limpiar filtros del aire cada 3 meses, revisar el calentador cada año.",
                                   "E.g. clean the AC filters every 3 months, check the water heater every year."))
                .homeRow()
        }
        ForEach(data.plans) { p in
            let due = LocalDate.parse(p.nextDueOn)
            let parts: [String?] = [tr("Próximo: \(Dates.show(due))", "Next: \(Dates.show(due))"), Recurrence.describe(p.recurrenceRule),
                                    p.assetId.flatMap { data.assetName[$0] }]
            ListRow(p.title, subtitle: parts.compactMap { $0 }.joined(separator: " · "),
                    trailing: p.estimatedCostMinor.map(money),
                    dot: (due.map { $0 <= Dates.today() } ?? false) ? StatusColors.warning : StatusColors.success,
                    muted: !p.active,
                    onTap: { sheet = .plan(p) }) {
                EmptyView()
            } accessory: {
                if p.active {
                    Button(tr("Hecho", "Done")) { sheet = .done(p.id) }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 6)
                }
            }
            .homeRow()
            .transition(.listItem)
            .rowSwipeActions(edit: { sheet = .plan(p) }, delete: { deleting = .plan(p) })
            .rowLeadingActionIf(p.active, tr("Hecho", "Done")) { sheet = .done(p.id) }
        }
    }

    // MARK: Assets

    @ViewBuilder private var assetRows: some View {
        if data.assets.isEmpty {
            EmptyState("refrigerator.fill", title: tr("Sin activos", "No assets yet"),
                       message: tr("Registra electrodomésticos e instalaciones con su garantía para recibir alertas.",
                                   "Add appliances and fixtures with their warranty to get alerts."))
                .homeRow()
        }
        ForEach(data.assets) { a in
            let w = LocalDate.parse(a.warrantyUntil)
            let today = Dates.today()
            let brandModel = [a.brand, a.model].compactMap { $0 }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            let warranty: String? = w.map { ($0 < today ? tr("Garantía vencida ", "Warranty expired ") : tr("Garantía hasta ", "Warranty until ")) + Dates.show($0) }
            let parts: [String?] = [a.area, brandModel.isEmpty ? nil : brandModel, warranty]
            let dot: Color = {
                guard let w else { return StatusColors.muted }
                if w < today { return StatusColors.danger }
                if w < today.plusDays(30) { return StatusColors.warning }
                return StatusColors.success
            }()
            ListRow(a.name, subtitle: parts.compactMap { $0 }.joined(separator: " · "), dot: dot, onTap: { sheet = .asset(a) })
                .homeRow()
                .transition(.listItem)
                .rowSwipeActions(edit: { sheet = .asset(a) }, delete: { deleting = .asset(a) })
        }
    }
}

private extension View {
    @ViewBuilder
    func rowLeadingActionIf(_ condition: Bool, _ title: String, action: @escaping () -> Void) -> some View {
        if condition { rowLeadingAction(title, systemImage: "checkmark", action: action) } else { self }
    }
}

// MARK: - Data

@MainActor
private final class MaintenanceData: ObservableObject {
    struct Snapshot: Equatable { var repairs: [Repair] = []; var plans: [MaintenancePlan] = []; var assets: [Asset] = [] }
    @Published private(set) var snapshot = Snapshot()
    private var bag: AnyCancellable?

    var repairs: [Repair] { snapshot.repairs }
    var plans: [MaintenancePlan] { snapshot.plans }
    var assets: [Asset] { snapshot.assets }
    var assetName: [String: String] { Dictionary(snapshot.assets.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) }

    func bind(_ c: HomeContainer) {
        guard bag == nil else { return }
        let mt = c.maintenance
        bag = c.store.observe(mt.tables) { Snapshot(repairs: try mt.repairs(), plans: try mt.plans(), assets: try mt.assets()) }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] s in
                guard let self, s != self.snapshot else { return }
                Motion.animate { self.snapshot = s }
            }
    }
}

private enum MaintenanceSheet: Identifiable {
    case repair(Repair?), plan(MaintenancePlan?), asset(Asset?), done(String)
    var id: String {
        switch self {
        case .repair(let r): "repair-\(r?.id ?? "new")"
        case .plan(let p): "plan-\(p?.id ?? "new")"
        case .asset(let a): "asset-\(a?.id ?? "new")"
        case .done(let id): "done-\(id)"
        }
    }
}

private enum MaintenanceDeletion {
    case repair(Repair), plan(MaintenancePlan), asset(Asset)
    var title: String {
        switch self {
        case .repair(let r): r.title
        case .plan(let p): p.title
        case .asset(let a): a.name
        }
    }
}

/// Saves inside a form: errors stay in the form, success shows a toast.
@MainActor
private func maintenanceSave(_ app: AppModel, _ success: String?, _ block: () throws -> Void) -> String? {
    let error = app.attempt(block)
    if error == nil, let success { app.say(success, kind: .success) }
    return error
}

private func mtBlank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
private func mtOrNil(_ s: String) -> String? { mtBlank(s) ? nil : s.trimmingCharacters(in: .whitespacesAndNewlines) }

// MARK: - Account picker

/// Account the generated expense is charged to (defaults to the first account).
private struct MaintenanceAccountPicker: View {
    @EnvironmentObject var app: AppModel
    @Binding var accountId: String?
    @State private var accounts: [Account] = []

    var body: some View {
        Dropdown(tr("Cuenta para el gasto", "Account for the expense"),
                 options: accounts.map { (Optional($0.id), $0.name) }, selection: $accountId)
            .task {
                accounts = (try? app.container.finance.accounts()) ?? []
                if accountId == nil { accountId = accounts.first?.id }
            }
    }
}

// MARK: - Repair form

private struct MaintenanceRepairForm: View {
    @EnvironmentObject var app: AppModel
    let existing: Repair?
    let assets: [Asset]
    @State private var title: String
    @State private var description: String
    @State private var assetId: String?
    @State private var severity: Severity
    @State private var status: RepairStatus
    @State private var scheduled: LocalDate?
    @State private var provider: String
    @State private var cost: String
    @State private var accountId: String?

    init(existing: Repair?, assets: [Asset]) {
        self.existing = existing; self.assets = assets
        _title = State(initialValue: existing?.title ?? "")
        _description = State(initialValue: existing?.description ?? "")
        _assetId = State(initialValue: existing?.assetId)
        _severity = State(initialValue: existing?.severity ?? .MEDIUM)
        _status = State(initialValue: existing?.status ?? .REPORTED)
        _scheduled = State(initialValue: LocalDate.parse(existing?.scheduledOn))
        _provider = State(initialValue: existing?.provider ?? "")
        _cost = State(initialValue: Money.editable(existing?.costMinor))
        _accountId = State(initialValue: nil)
    }

    private var assetOptions: [(String?, String)] { [(nil, tr("Ninguno", "None"))] + assets.map { (Optional($0.id), $0.name) } }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva reparación", "New repair") : tr("Editar reparación", "Edit repair"),
                  onSave: save,
                  onDelete: deleteAction) {
            TextInput(tr("¿Qué se dañó?", "What broke?"), text: $title)
            TextInput(tr("Detalle (opcional)", "Details (optional)"), text: $description, multiline: true)
            Dropdown(tr("Activo", "Asset"), options: assetOptions, selection: $assetId)
            Dropdown(tr("Gravedad", "Severity"), options: Severity.allCases.map { ($0, $0.label) }, selection: $severity)
            Dropdown(tr("Estado", "Status"), options: RepairStatus.allCases.map { ($0, $0.label) }, selection: $status)
            DateField(tr("Fecha programada (opcional)", "Scheduled date (optional)"), date: $scheduled)
            TextInput(tr("Técnico o proveedor", "Technician or provider"), text: $provider)
            MoneyField(tr("Costo (\(Money.currency))", "Cost (\(Money.currency))"), text: $cost)
            if status == .RESOLVED {
                MaintenanceAccountPicker(accountId: $accountId)
                    .transition(.rise)
            }
        }
        .motion(value: status)
    }

    private var deleteAction: (() -> Void)? {
        guard let item = existing else { return nil }
        let app = app
        return { app.run { try app.container.maintenance.deleteRepair(item.id) } }
    }

    private func save() -> String? {
        if mtBlank(title) { return tr("Describe el daño.", "Describe the damage.") }
        let c = moneyOrNil(cost)
        if !mtBlank(cost) && c == nil { return tr("El costo no es válido.", "The cost isn't valid.") }
        let success = status == .RESOLVED && c != nil
            ? tr("Reparación resuelta; costo registrado como gasto.", "Repair resolved; cost recorded as an expense.")
            : tr("Reparación guardada.", "Repair saved.")
        return maintenanceSave(app, success) {
            var r = try existing ?? Repair(householdId: app.container.store.hid, title: title, reportedOn: Dates.today().iso)
            r.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            r.description = mtOrNil(description)
            r.assetId = assetId
            r.severity = severity
            r.status = status
            r.scheduledOn = scheduled?.iso
            r.provider = mtOrNil(provider)
            r.costMinor = c
            try app.container.maintenance.saveRepair(r, accountId: accountId)
        }
    }
}

// MARK: - Plan form

private struct MaintenancePlanForm: View {
    @EnvironmentObject var app: AppModel
    let existing: MaintenancePlan?
    let assets: [Asset]
    @State private var title: String
    @State private var assetId: String?
    @State private var next: LocalDate
    @State private var rule: String?
    @State private var cost: String
    @State private var active: Bool

    init(existing: MaintenancePlan?, assets: [Asset]) {
        self.existing = existing; self.assets = assets
        _title = State(initialValue: existing?.title ?? "")
        _assetId = State(initialValue: existing?.assetId)
        _next = State(initialValue: LocalDate.parse(existing?.nextDueOn) ?? Dates.today().plusMonths(1))
        _rule = State(initialValue: existing?.recurrenceRule ?? "FREQ=MONTHLY;INTERVAL=3")
        _cost = State(initialValue: Money.editable(existing?.estimatedCostMinor))
        _active = State(initialValue: existing?.active ?? true)
    }

    private var assetOptions: [(String?, String)] { [(nil, tr("Ninguno", "None"))] + assets.map { (Optional($0.id), $0.name) } }

    var body: some View {
        FormSheet(existing == nil ? tr("Mantenimiento preventivo", "Preventive maintenance") : tr("Editar preventivo", "Edit preventive task"),
                  onSave: save,
                  onDelete: deleteAction) {
            TextInput(tr("Actividad", "Task"), text: $title)
            Dropdown(tr("Activo", "Asset"), options: assetOptions, selection: $assetId)
            DateField(tr("Próxima fecha", "Next date"), date: Binding(get: { next }, set: { next = $0 ?? next }), clearable: false)
            RecurrencePicker(rule: $rule, anchor: next, allowNone: false)
            MoneyField(tr("Costo estimado (opcional)", "Estimated cost (optional)"), text: $cost)
            SwitchRow(tr("Activo", "Active"), isOn: $active)
        }
    }

    private var deleteAction: (() -> Void)? {
        guard let item = existing else { return nil }
        let app = app
        return { app.run { try app.container.maintenance.deletePlan(item.id) } }
    }

    private func save() -> String? {
        if mtBlank(title) { return tr("Escribe la actividad.", "Enter the task.") }
        guard let r = rule else { return tr("Elige cada cuánto se repite.", "Choose how often it repeats.") }
        let pinned = RecurrencePicker.pin(r, next) ?? r
        return maintenanceSave(app, tr("Mantenimiento guardado.", "Maintenance saved.")) {
            var p = try existing ?? MaintenancePlan(householdId: app.container.store.hid, title: title, recurrenceRule: pinned, nextDueOn: next.iso)
            p.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            p.assetId = assetId
            p.recurrenceRule = pinned
            p.nextDueOn = next.iso
            p.estimatedCostMinor = moneyOrNil(cost)
            p.active = active
            try app.container.maintenance.savePlan(p)
        }
    }
}

// MARK: - Plan done

private struct MaintenancePlanDoneForm: View {
    @EnvironmentObject var app: AppModel
    let planId: String
    @State private var cost = ""
    @State private var accountId: String?

    var body: some View {
        FormSheet(tr("Mantenimiento realizado", "Maintenance done"), saveLabel: tr("Registrar", "Log"), onSave: save) {
            MoneyField(tr("Costo (opcional; se registra como gasto)", "Cost (optional; recorded as an expense)"), text: $cost)
            MaintenanceAccountPicker(accountId: $accountId)
        }
    }

    private func save() -> String? {
        let c = moneyOrNil(cost)
        if !mtBlank(cost) && c == nil { return tr("El costo no es válido.", "The cost isn't valid.") }
        return maintenanceSave(app, tr("Registrado. Se programó la próxima fecha.", "Logged. The next date has been scheduled.")) {
            try app.container.maintenance.completePlan(planId, costMinor: c, accountId: accountId)
        }
    }
}

// MARK: - Asset form

private struct MaintenanceAssetForm: View {
    @EnvironmentObject var app: AppModel
    let existing: Asset?
    @State private var name: String
    @State private var area: String
    @State private var brand: String
    @State private var model: String
    @State private var serial: String
    @State private var purchased: LocalDate?
    @State private var warranty: LocalDate?

    init(existing: Asset?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _area = State(initialValue: existing?.area ?? "")
        _brand = State(initialValue: existing?.brand ?? "")
        _model = State(initialValue: existing?.model ?? "")
        _serial = State(initialValue: existing?.serialNumber ?? "")
        _purchased = State(initialValue: LocalDate.parse(existing?.purchasedOn))
        _warranty = State(initialValue: LocalDate.parse(existing?.warrantyUntil))
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nuevo activo", "New asset") : tr("Editar activo", "Edit asset"),
                  onSave: save,
                  onDelete: deleteAction) {
            TextInput(tr("Nombre (Nevera, Lavadora, Calentador…)", "Name (Fridge, Washer, Water heater…)"), text: $name)
            TextInput(tr("Ubicación en la casa", "Location in the home"), text: $area)
            TextInput(tr("Marca", "Brand"), text: $brand)
            TextInput(tr("Modelo", "Model"), text: $model)
            TextInput(tr("Número de serie", "Serial number"), text: $serial)
            DateField(tr("Fecha de compra", "Purchase date"), date: $purchased)
            DateField(tr("Garantía hasta", "Warranty until"), date: $warranty)
        }
    }

    private var deleteAction: (() -> Void)? {
        guard let item = existing else { return nil }
        let app = app
        return { app.run { try app.container.maintenance.deleteAsset(item.id) } }
    }

    private func save() -> String? {
        if mtBlank(name) { return tr("Escribe el nombre.", "Enter a name.") }
        return maintenanceSave(app, tr("Activo guardado.", "Asset saved.")) {
            var a = try existing ?? Asset(householdId: app.container.store.hid, name: name)
            a.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            a.area = mtOrNil(area)
            a.brand = mtOrNil(brand)
            a.model = mtOrNil(model)
            a.serialNumber = mtOrNil(serial)
            a.purchasedOn = purchased?.iso
            a.warrantyUntil = warranty?.iso
            try app.container.maintenance.saveAsset(a)
        }
    }
}
