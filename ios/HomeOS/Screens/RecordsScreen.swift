import SwiftUI
import Combine
import HomeOSKit

/// Generic records for the v1 modules without a dedicated screen (habits, goals, avoided expenses).
struct RecordsScreen: View {
    @EnvironmentObject var app: AppModel
    let module: String
    @StateObject private var data = RecordsData()
    @State private var sheet: RecordsSheet?
    @State private var deleting: HomeRecord?

    private var homeModule: HomeModule? { HomeModule.of(module) }

    var body: some View {
        let legacy = LegacyModule(rawValue: module)
        ScreenScaffold(homeModule?.title ?? legacy?.title ?? module, subtitle: homeModule?.description ?? legacy?.description,
                       fab: homeModule == nil ? nil : Fab { sheet = .new }) {
            HomeList {
                if data.records.isEmpty {
                    EmptyState(legacy?.icon ?? "note.text", title: tr("Aún no hay registros", "No records yet"),
                               message: tr("Pulsa “Añadir” para crear el primero.", "Tap “Add” to create the first one."))
                        .homeRow()
                }
                ForEach(data.records) { r in
                    let parts: [String?] = [recordsStatusLabel(r.status), r.dueDate.isEmpty ? nil : Dates.showIso(r.dueDate),
                                            r.details.isEmpty ? nil : r.details]
                    ListRow(r.title, subtitle: parts.compactMap { $0 }.joined(separator: " · "),
                            trailing: (homeModule?.acceptsAmount ?? false) && r.amountMinor > 0 ? Money.format(r.amountMinor) : nil,
                            onTap: { sheet = .edit(r) })
                        .homeRow()
                        .transition(.listItem)
                        .rowSwipeActions(edit: { sheet = .edit(r) }, delete: { deleting = r })
                }
                Color.clear.frame(height: 80).homeRow()
            }
        }
        .task { if let m = homeModule { data.bind(app.container, module: m) } }
        .sheet(item: $sheet) { s in
            if let m = homeModule {
                switch s {
                case .new: RecordsForm(module: m, existing: nil)
                case .edit(let r): RecordsForm(module: m, existing: r)
                }
            }
        }
        .confirmDialog(item: $deleting, title: tr("Eliminar", "Delete"), message: { $0.title }) { r in
            app.run(tr("Eliminado.", "Deleted.")) { try app.container.records.deleteRecord(r.id) }
        }
    }
}

/// Display label for a v1 record status; the stored value stays in Spanish.
private func recordsStatusLabel(_ s: String) -> String {
    switch s {
    case "Activo": tr("Activo", "Active")
    case "Pendiente": tr("Pendiente", "Pending")
    case "Pausado": tr("Pausado", "Paused")
    case "Completado": tr("Completado", "Completed")
    case "Archivado": tr("Archivado", "Archived")
    default: s
    }
}

private enum RecordsSheet: Identifiable {
    case new, edit(HomeRecord)
    var id: String {
        switch self {
        case .new: "new"
        case .edit(let r): "edit-\(r.id)"
        }
    }
}

@MainActor
private final class RecordsData: ObservableObject {
    @Published private(set) var records: [HomeRecord] = []
    private var bag: AnyCancellable?

    func bind(_ c: HomeContainer, module: HomeModule) {
        guard bag == nil else { return }
        let service = c.records
        bag = c.store.observe(service.tables) { try service.records(module) }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] list in
                guard let self, list != self.records else { return }
                Motion.animate { self.records = list }
            }
    }
}

private struct RecordsForm: View {
    @EnvironmentObject var app: AppModel
    let module: HomeModule
    let existing: HomeRecord?
    @State private var title: String
    @State private var details: String
    @State private var amount: String
    @State private var status: String
    @State private var due: LocalDate?

    init(module: HomeModule, existing: HomeRecord?) {
        self.module = module; self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _details = State(initialValue: existing?.details ?? "")
        _amount = State(initialValue: Money.editable(existing.flatMap { $0.amountMinor > 0 ? $0.amountMinor : nil }))
        _status = State(initialValue: existing?.status ?? "Activo")
        _due = State(initialValue: Dates.parseInput(existing?.dueDate ?? ""))
    }

    private var statusOptions: [(String, String)] {
        var codes = ["Activo", "Pendiente", "Pausado", "Completado", "Archivado"]
        if !codes.contains(status) { codes.append(status) }
        return codes.map { ($0, recordsStatusLabel($0)) }
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nuevo · \(module.title)", "New · \(module.title)") : tr("Editar", "Edit"),
                  onSave: save, onDelete: deleteAction) {
            TextInput(tr("Título", "Title"), text: $title)
            if module.acceptsAmount {
                MoneyField(tr("Valor (opcional)", "Amount (optional)"), text: $amount)
            }
            Dropdown(tr("Estado", "Status"), options: statusOptions, selection: $status)
            TextInput(tr("Notas", "Notes"), text: $details, multiline: true)
            DateField(tr("Fecha (opcional)", "Date (optional)"), date: $due)
        }
    }

    private var deleteAction: (() -> Void)? {
        guard let r = existing else { return nil }
        let app = app
        return { app.run(tr("Eliminado.", "Deleted.")) { try app.container.records.deleteRecord(r.id) } }
    }

    private func save() -> String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return tr("Escribe un título.", "Enter a title.") }
        let a = moneyOrNil(amount)
        if !amount.trimmingCharacters(in: .whitespaces).isEmpty && a == nil { return tr("El valor no es válido.", "Invalid amount.") }
        let record = HomeRecord(id: existing?.id ?? 0, module: module, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                details: details.trimmingCharacters(in: .whitespacesAndNewlines), amountMinor: a ?? 0,
                                kind: existing?.kind ?? "expense", status: status, dueDate: due?.iso ?? "")
        let error = app.attempt { try app.container.records.saveRecord(record) }
        if error == nil { app.say(tr("Guardado.", "Saved."), kind: .success) }
        return error
    }
}
