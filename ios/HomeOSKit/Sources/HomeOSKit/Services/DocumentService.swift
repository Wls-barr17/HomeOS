import Foundation
import UniformTypeIdentifiers

/// Documents are copied into app-private storage (`filesDirectory/documents`); metadata syncs, files stay on the device.
public final class DocumentService {
    let store: Store
    public let filesDirectory: URL
    public let tables: Set<String> = ["document"]

    public init(store: Store, filesDirectory: URL) { self.store = store; self.filesDirectory = filesDirectory }

    var documentsDirectory: URL { filesDirectory.appendingPathComponent("documents", isDirectory: true) }

    public func documents() throws -> [HomeDocument] { try store.list(HomeDocument.self, order: "created_at DESC") }
    public func expiring(days: Int = 30) throws -> [HomeDocument] {
        try store.list(HomeDocument.self, "expires_on IS NOT NULL AND expires_on BETWEEN ? AND ?",
                       [Dates.today().iso, Dates.today().plusDays(days).iso], order: "expires_on")
    }

    /// Copies the file at `url` (e.g. from a document picker; security-scoped URLs are handled) and stores its metadata.
    @discardableResult
    public func importFile(_ url: URL, title: String, type: DocType, issuedOn: String?, expiresOn: String?, linkedType: String?, linkedId: String?) throws -> HomeDocument {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent.isEmpty ? tr("documento", "document") : url.lastPathComponent
        let ext = String(url.pathExtension.prefix(8))
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var doc = HomeDocument(householdId: try store.hid, title: cleanTitle.isEmpty ? name : title, type: type, fileName: name, mimeType: mime,
                               sizeBytes: 0, localPath: "", issuedOn: issuedOn, expiresOn: expiresOn, linkedType: linkedType, linkedId: linkedId)
        let fm = FileManager.default
        try fm.createDirectory(at: documentsDirectory, withIntermediateDirectories: true)
        let dest = documentsDirectory.appendingPathComponent(doc.id + (ext.isEmpty ? "" : ".\(ext)"))
        do {
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.copyItem(at: url, to: dest)
        } catch {
            throw HomeError.user(tr("No se pudo leer el archivo.", "Couldn't read the file."))
        }
        doc.localPath = dest.path
        doc.sizeBytes = ((try? fm.attributesOfItem(atPath: dest.path)[.size]) as? NSNumber)?.int64Value ?? 0
        return try store.save(doc)
    }

    /// Stores raw bytes (e.g. a scanned page or a photo) as a document.
    @discardableResult
    public func importData(_ data: Data, fileName: String, title: String, type: DocType, issuedOn: String?, expiresOn: String?, linkedType: String?, linkedId: String?) throws -> HomeDocument {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let file = tmp.appendingPathComponent(fileName.isEmpty ? "document" : fileName)
        try data.write(to: file)
        return try importFile(file, title: title, type: type, issuedOn: issuedOn, expiresOn: expiresOn, linkedType: linkedType, linkedId: linkedId)
    }

    @discardableResult public func save(_ d: HomeDocument) throws -> HomeDocument { try store.save(d) }

    public func delete(_ d: HomeDocument) throws {
        try store.tx { try store.softDelete("document", d.id) }
        if let url = file(d) { try? FileManager.default.removeItem(at: url) }
    }

    /// The stored file, if it is on this device. App container paths change between installs, so the file is also
    /// looked up by name inside the current documents directory.
    public func file(_ d: HomeDocument) -> URL? {
        let fm = FileManager.default
        if !d.localPath.isEmpty, fm.fileExists(atPath: d.localPath) { return URL(fileURLWithPath: d.localPath) }
        guard !d.localPath.isEmpty else { return nil }
        let candidate = documentsDirectory.appendingPathComponent(URL(fileURLWithPath: d.localPath).lastPathComponent)
        return fm.fileExists(atPath: candidate.path) ? candidate : nil
    }
}
