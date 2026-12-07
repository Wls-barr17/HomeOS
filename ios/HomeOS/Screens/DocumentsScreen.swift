import SwiftUI
import Combine
import PhotosUI
import QuickLook
import UniformTypeIdentifiers
import HomeOSKit

/// Invoices, warranties, contracts and receipts (PDF or image), grouped by type. Files stay on the device;
/// only the metadata syncs. Opening a document uses Quick Look.
struct DocumentsScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @StateObject private var data = DocumentsData()
    @State private var chooseSource = false
    @State private var importingFile = false
    @State private var pickingPhoto = false
    @State private var photoItem: PhotosPickerItem?
    @State private var sheet: DocumentsSheet?
    @State private var deleting: HomeDocument?
    @State private var preview: URL?

    var body: some View {
        ScreenScaffold(tr("Documentos", "Documents"), fab: Fab(tr("Documento", "Document")) { chooseSource = true }) {
            HomeList {
                if data.documents.isEmpty {
                    EmptyState("doc.text.fill", title: tr("Sin documentos", "No documents yet"),
                               message: tr("Guarda facturas, garantías, contratos y recibos (PDF o imagen). Te avisamos antes de que venzan.",
                                           "Store invoices, warranties, contracts and receipts (PDF or image). We'll remind you before they expire."))
                        .homeRow()
                }
                ForEach(groups) { group in
                    SectionTitle(group.type.label).homeRow(top: 4, bottom: 0)
                    ForEach(group.docs) { d in
                        row(d)
                            .homeRow()
                            .transition(.listItem)
                            .rowSwipeActions(edit: { sheet = .edit(d) }, delete: { deleting = d })
                    }
                }
                Color.clear.frame(height: 80).homeRow()
            }
        }
        .task { data.bind(app.container) }
        .confirmationDialog(tr("Añadir documento", "Add document"), isPresented: $chooseSource, titleVisibility: .visible) {
            Button(tr("Archivo (PDF o imagen)", "File (PDF or image)")) { importingFile = true }
            Button(tr("Foto de la galería", "Photo from library")) { pickingPhoto = true }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        }
        .fileImporter(isPresented: $importingFile, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { sheet = .new(.file(url)) }
            case .failure(let error):
                app.say(app.friendly(error), kind: .error)
            }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { @MainActor in
                do {
                    guard let bytes = try await item.loadTransferable(type: Data.self) else {
                        app.say(tr("No se pudo leer el archivo.", "Couldn't read the file."), kind: .error)
                        return
                    }
                    let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                    let stamp = Dates.today().iso
                    sheet = .new(.data(bytes, fileName: "\(tr("foto", "photo"))-\(stamp).\(ext)"))
                } catch {
                    app.say(app.friendly(error), kind: .error)
                }
            }
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .new(let source): DocumentsForm(existing: nil, source: source)
            case .edit(let d): DocumentsForm(existing: d, source: nil)
            }
        }
        .confirmDialog(item: $deleting, title: tr("Eliminar", "Delete"), message: { $0.title }) { d in
            app.run(tr("Documento eliminado.", "Document deleted.")) { try app.container.documents.delete(d) }
        }
        .quickLookPreview($preview)
    }

    /// Documents grouped by type, keeping the newest-first order of first appearance (like Android's groupBy).
    private var groups: [DocumentsGroup] {
        var order: [DocType] = []
        var byType: [DocType: [HomeDocument]] = [:]
        for d in data.documents {
            if byType[d.type] == nil { order.append(d.type) }
            byType[d.type, default: []].append(d)
        }
        return order.map { DocumentsGroup(type: $0, docs: byType[$0] ?? []) }
    }

    private func row(_ d: HomeDocument) -> some View {
        let exp = LocalDate.parse(d.expiresOn)
        let today = Dates.today()
        let parts: [String?] = [
            d.fileName,
            d.issuedOn.map { tr("Emitido \(Dates.showIso($0))", "Issued \(Dates.showIso($0))") },
            exp.map { tr("Vence \(Dates.show($0))", "Expires \(Dates.show($0))") },
        ]
        let dot: Color = {
            guard let exp else { return StatusColors.muted }
            if exp < today { return StatusColors.danger }
            if exp < today.plusDays(30) { return StatusColors.warning }
            return StatusColors.success
        }()
        return ListRow(d.title, subtitle: parts.compactMap { $0 }.joined(separator: " · "), dot: dot, onTap: { sheet = .edit(d) }) {
            Image(systemName: d.mimeType.hasPrefix("image/") ? "photo" : "doc.richtext")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(width: 24)
        } accessory: {
            Button { open(d) } label: {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(palette.accent)
            .accessibilityLabel(tr("Abrir \(d.title)", "Open \(d.title)"))
        }
    }

    private func open(_ d: HomeDocument) {
        guard let url = app.container.documents.file(d) else {
            app.say(tr("El archivo no está en este dispositivo (solo se sincronizan los datos del documento).",
                       "The file isn't on this device (only the document details are synced)."))
            return
        }
        preview = url
    }
}

// MARK: - Data

@MainActor
private final class DocumentsData: ObservableObject {
    @Published private(set) var documents: [HomeDocument] = []
    private var bag: AnyCancellable?

    func bind(_ c: HomeContainer) {
        guard bag == nil else { return }
        let docs = c.documents
        bag = c.store.observe(docs.tables) { try docs.documents() }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] list in
                guard let self, list != self.documents else { return }
                Motion.animate { self.documents = list }
            }
    }
}

private struct DocumentsGroup: Identifiable {
    let type: DocType
    let docs: [HomeDocument]
    var id: String { type.rawValue }
}

private enum DocumentsSource {
    case file(URL)
    case data(Data, fileName: String)
}

private enum DocumentsSheet: Identifiable {
    case new(DocumentsSource)
    case edit(HomeDocument)
    var id: String {
        switch self {
        case .new(.file(let url)): "new-\(url.absoluteString)"
        case .new(.data(_, let name)): "new-\(name)"
        case .edit(let d): "edit-\(d.id)"
        }
    }
}

// MARK: - Form

private struct DocumentsForm: View {
    @EnvironmentObject var app: AppModel
    let existing: HomeDocument?
    let source: DocumentsSource?
    @State private var title: String
    @State private var type: DocType
    @State private var issued: LocalDate?
    @State private var expires: LocalDate?

    init(existing: HomeDocument?, source: DocumentsSource?) {
        self.existing = existing; self.source = source
        _title = State(initialValue: existing?.title ?? "")
        _type = State(initialValue: existing?.type ?? .INVOICE)
        _issued = State(initialValue: LocalDate.parse(existing?.issuedOn))
        _expires = State(initialValue: LocalDate.parse(existing?.expiresOn))
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Guardar documento", "Save document") : tr("Documento", "Document"),
                  onSave: save, onDelete: deleteAction) {
            if let name = sourceName {
                Label(name, systemImage: "paperclip")
                    .font(.footnote)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            TextInput(tr("Título (vacío = nombre del archivo)", "Title (empty = file name)"), text: $title)
            Dropdown(tr("Tipo", "Type"), options: DocType.allCases.map { ($0, $0.label) }, selection: $type)
            DateField(tr("Fecha de emisión", "Issue date"), date: $issued)
            DateField(tr("Vence (garantías, contratos…)", "Expires (warranties, contracts…)"), date: $expires)
        }
    }

    private var sourceName: String? {
        if let existing { return existing.fileName }
        switch source {
        case .file(let url): return url.lastPathComponent
        case .data(_, let name): return name
        case nil: return nil
        }
    }

    private var deleteAction: (() -> Void)? {
        guard let d = existing else { return nil }
        let app = app
        return { app.run(tr("Documento eliminado.", "Document deleted.")) { try app.container.documents.delete(d) } }
    }

    private func save() -> String? {
        let docs = app.container.documents
        let issuedOn = issued?.iso, expiresOn = expires?.iso
        let error = app.attempt {
            if let existing {
                var d = existing
                let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                d.title = clean.isEmpty ? existing.fileName : clean
                d.type = type
                d.issuedOn = issuedOn
                d.expiresOn = expiresOn
                try docs.save(d)
            } else {
                switch source {
                case .file(let url):
                    try docs.importFile(url, title: title, type: type, issuedOn: issuedOn, expiresOn: expiresOn, linkedType: nil, linkedId: nil)
                case .data(let bytes, let name):
                    try docs.importData(bytes, fileName: name, title: title, type: type, issuedOn: issuedOn, expiresOn: expiresOn, linkedType: nil, linkedId: nil)
                case nil:
                    break
                }
            }
        }
        if error == nil { app.say(tr("Documento guardado.", "Document saved."), kind: .success) }
        return error
    }
}
