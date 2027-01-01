import SwiftUI
import UIKit
import CollezioneCore

// The Objective-C runtime also has a `Category`: this one wins in the app.
typealias Category = CollezioneCore.Category

enum AppTab: Hashable { case collection, series, wishes, stats, more }

enum Route: Hashable {
    case item(UUID)
    case series(UUID)
}

/// Global flows, shown as a sheet over any tab.
enum AppSheet: Identifiable {
    case scan
    case search(CategoryChoice)
    case editor(ItemDraft)
    case bulk(UUID?)
    case importer(String)
    case prompt
    /// Lists in CSV, Excel, PDF and text; nil = no piece selected yet.
    case extract(Set<UUID>?)

    var id: String {
        switch self {
        case .scan: return "scan"
        case .search: return "search"
        case .editor(let d): return "editor-\(d.item.id)"
        case .bulk: return "bulk"
        case .importer: return "importer"
        case .prompt: return "prompt"
        case .extract: return "extract"
        }
    }
}

/// Category and subcategory last used to insert.
struct CategoryChoice: Equatable, Codable {
    var categoryID: UUID?
    var subcategoryID: UUID?
}

/// A piece being written, not saved yet. The series is a name: it is
/// created only when the piece is saved.
struct ItemDraft {
    var item: Item
    var series = ""
    var seriesTotal: Int?
    /// Cover found online, not on disk yet.
    var cover: UIImage?
}

/// Files of the app in Application Support.
enum AppFiles {
    private static func folder(_ name: String, in base: URL) -> URL {
        let dir = base.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static let support = folder("Collezione", in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    static let photos = folder("Photos", in: support)
    /// Copies made before a total import or a restore.
    static let safety = folder("Safety", in: support)

    static var data: URL { support.appendingPathComponent("collezione-data.json") }
    static var previous: URL { support.appendingPathComponent("collezione-data.json.bak") }
    static var lastImport: URL { support.appendingPathComponent("last-import.json") }
    static func photo(_ name: String) -> URL { photos.appendingPathComponent(name) }
}

/// Serial writer: atomic write, previous version kept as `.bak`, never
/// overwrites newer data with older (revision).
actor DataWriter {
    private let store = JSONFileStore<CollectionData>(url: AppFiles.data, compact: true)
    private var lastRevision = -1

    func save(_ data: CollectionData) throws {
        guard data.revision > lastRevision else { return }
        let fm = FileManager.default
        if fm.fileExists(atPath: AppFiles.data.path) {
            try? fm.removeItem(at: AppFiles.previous)
            try? fm.copyItem(at: AppFiles.data, to: AppFiles.previous)
        }
        try store.save(data)
        lastRevision = data.revision
    }
}

struct Toast: Identifiable, Equatable {
    enum Style { case success, info, error }
    let id = UUID()
    let message: String
    let icon: String
    let style: Style
}

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()
    nonisolated static let backupTaskID = "com.garoth93.collezione.backup"

    private(set) var data = CollectionData()
    private(set) var isLoaded = false
    private(set) var lastImport: ImportRecord?
    /// Automatic copies, newest first.
    private(set) var safetyCopies: [URL] = []

    var tab: AppTab = .collection
    var path: [Route] = []
    var filter = ItemFilter()
    var sheet: AppSheet?
    var toast: Toast?
    var errorMessage: String?

    var choice = CategoryChoice() {
        didSet { if let d = try? JSONEncoder().encode(choice) { UserDefaults.standard.set(d, forKey: "lastChoice") } }
    }

    private let writer = DataWriter()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    private init() {
        if let d = UserDefaults.standard.data(forKey: "lastChoice"), let c = try? JSONDecoder().decode(CategoryChoice.self, from: d) { choice = c }
        Task { await load() }
    }

    var seedColor: String { data.settings.seed }

    // MARK: - Loading and saving

    private func load() async {
        let (found, damaged, record) = await Task.detached(priority: .userInitiated) { () -> (CollectionData?, Bool, ImportRecord?) in
            let record = try? JSONFileStore<ImportRecord>(url: AppFiles.lastImport).load()
            if let d = try? JSONFileStore<CollectionData>(url: AppFiles.data).load() { return (d, false, record) }
            guard FileManager.default.fileExists(atPath: AppFiles.data.path) else { return (nil, false, record) }
            // Unreadable: keep it aside and try the previous version.
            let aside = AppFiles.support.appendingPathComponent("collezione-data-illeggibile-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: AppFiles.data, to: aside)
            return (try? JSONFileStore<CollectionData>(url: AppFiles.previous).load(), true, record)
        }.value
        data = found ?? .initial()
        lastImport = record
        if damaged {
            errorMessage = found == nil
                ? "Il file dei dati non era leggibile ed è stato messo da parte. Puoi ripristinare un backup da Altro › Backup."
                : "Il file dei dati non era leggibile: è stata ripristinata la copia precedente."
        }
        isLoaded = true
        #if DEBUG
        if Demo.screen != nil { return Demo.start(self) }
        #endif
        refreshSafetyCopies()
        cleanupOrphanPhotos()
        Reminders.sync(data)
        Task { await CloudBackupService.shared.offerRestoreIfNeeded() }
    }

    /// The only place where the data change. Never read `data` inside the closure.
    func mutate(_ change: (inout CollectionData) -> Void) {
        change(&data)
        data.revision += 1
        scheduleSave()
        CloudBackupService.shared.schedule()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = data
        let writer = writer
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            Reminders.sync(snapshot)
            do { try await writer.save(snapshot) } catch { errorMessage = "Salvataggio non riuscito: \(error.localizedDescription)" }
        }
    }

    func setActive(_ active: Bool) {
        guard !active, isLoaded else { return }
        saveTask?.cancel()
        let snapshot = data
        let writer = writer
        Reminders.sync(snapshot)
        BackgroundWork.run("save") {
            try? await writer.save(snapshot)
            await CloudBackupService.shared.backup(force: false)
        }
        CloudBackupService.scheduleBackgroundRefresh()
    }

    func show(_ message: String, icon: String = "checkmark.circle.fill", style: Toast.Style = .success) {
        toast = Toast(message: message, icon: icon, style: style)
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }

    // MARK: - Pieces

    /// Category to start from: the last one used, or the first.
    var startCategory: Category? { data.category(choice.categoryID) ?? data.categories.first }

    func newDraft(status: ItemStatus = .owned, barcode: String = "", title: String = "") -> ItemDraft? {
        guard let c = startCategory else {
            errorMessage = "Prima crea una categoria da Altro › Categorie."
            return nil
        }
        var it = data.newItem(categoryID: c.id, subcategoryID: c.subcategory(choice.subcategoryID)?.id, status: status)
        it.barcode = barcode
        it.title = title
        return ItemDraft(item: it)
    }

    @discardableResult
    func save(_ draft: ItemDraft) -> Item {
        var draft = draft
        if let cover = draft.cover, let name = savePhoto(cover) { draft.item.photos.append(name) }
        var saved = draft.item
        let ready = draft
        mutate { d in
            var it = ready.item
            it.seriesID = d.findOrCreateSeries(ready.series, categoryID: it.categoryID, subcategoryID: it.subcategoryID, total: ready.seriesTotal)
            saved = d.save(it)
        }
        choice = CategoryChoice(categoryID: saved.categoryID, subcategoryID: saved.subcategoryID)
        return saved
    }

    func delete(_ ids: Set<UUID>) {
        mutate { $0.delete(items: ids) }
        path.removeAll { r in if case .item(let id) = r { return ids.contains(id) }; return false }
        show(ids.count == 1 ? "Pezzo eliminato" : "\(ids.count) pezzi eliminati", icon: "trash.fill", style: .info)
    }

    /// Many pieces at once: a copy to go back to is saved first.
    func deleteMany(_ ids: Set<UUID>) async -> Bool {
        if ids.count > 1 {
            guard await makeSafetyCopy() else {
                errorMessage = "Non riesco a salvare la copia automatica, quindi non ho eliminato niente."
                return false
            }
        }
        delete(ids)
        return true
    }

    func duplicate(_ item: Item) {
        let copy = data.duplicated(item)
        var saved = copy
        mutate { saved = $0.save(copy) }
        show(saved.code.isEmpty ? "Duplicato" : "Duplicato: \(saved.code)", icon: "plus.square.on.square")
    }

    func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard var it = data.item(id) else { return }
        change(&it)
        let new = it
        mutate { $0.save(new) }
    }

    func open(item id: UUID) {
        sheet = nil
        tab = .collection
        path = [.item(id)]
    }

    /// Adds a value to a list field, from the piece being written.
    func addOption(_ name: String, to field: UUID, of category: UUID) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard var c = data.category(category), let i = c.fields.firstIndex(where: { $0.id == field }), !n.isEmpty, c.fields[i].option(named: n) == nil else { return }
        c.fields[i].options.append(ListOption(name: n))
        let new = c
        mutate { $0.save(category: new) }
    }

    func save(category c: Category) {
        var changes: [FieldChange] = []
        mutate { changes = $0.save(category: c) }
        guard let first = changes.first else { return show("Categoria salvata") }
        if changes.count > 1 { return show("\(changes.count) campi archiviati: i dati restano", icon: "archivebox.fill", style: .info) }
        switch first {
        case .archived(let n): show("«\(n)» archiviato: i dati restano", icon: "archivebox.fill", style: .info)
        case .converted(let n, let kept): show("«\(n)» convertito: \(kept) valori, gli originali sono archiviati", icon: "archivebox.fill", style: .info)
        }
    }

    // MARK: - Import

    /// Writes an import already evaluated and confirmed by the user.
    /// `crops`: covers cut out of the photos, by file name.
    func commit(_ evaluated: ImportResult, mode: ImportMode, export: BackupFile?, crops: [String: UIImage] = [:]) async -> Bool {
        var result = evaluated
        let before = data
        if mode == .replace {
            guard await makeSafetyCopy() else {
                errorMessage = "Non riesco a salvare il backup automatico, quindi non ho sostituito niente."
                return false
            }
        }
        if let export { await writePhotos(export.photoData) }
        let wanted = result.data.photoNames
        for (name, image) in crops where wanted.contains(name) {
            if savePhoto(image, name: name) == nil { for i in result.data.items.indices { result.data.items[i].photos.removeAll { $0 == name } } }
        }
        let final = result
        let record = ImportPlan.record(final, mode: mode, before: before)
        mutate { $0 = final.data }
        lastImport = record
        Task.detached(priority: .utility) { try? JSONFileStore<ImportRecord>(url: AppFiles.lastImport, compact: true).save(record) }
        Haptics.success()
        show("Import fatto: \(counted(result.added.count, "nuovo", "nuovi")), \(counted(result.updated.count, "aggiornato", "aggiornati"))", icon: "square.and.arrow.down.fill")
        if data.settings.autoEnrich { EnrichmentService.shared.add(result.added + result.updated) }
        return true
    }

    func undoImport() {
        guard let r = lastImport else { return }
        EnrichmentService.shared.stop()
        let old = r.undone(data)
        mutate { $0 = old }
        lastImport = nil
        path = []
        try? FileManager.default.removeItem(at: AppFiles.lastImport)
        show("Import annullato", icon: "arrow.uturn.backward.circle.fill")
    }

    /// Replaces everything with a backup (iCloud or automatic copy).
    func apply(_ file: BackupFile) {
        let old = data
        if !old.isEmpty { try? BackupFile(data: old).encoded().write(to: safetyURL(), options: .atomic) }
        let new = old.replaced(by: file.data)
        mutate { $0 = new }
        lastImport = nil
        try? FileManager.default.removeItem(at: AppFiles.lastImport)
        path = []
        refreshSafetyCopies()
        show("Backup ripristinato: \(pieces(new.items.count))", icon: "arrow.counterclockwise.circle.fill")
    }

    // MARK: Automatic copies on the phone

    private func safetyURL() -> URL { AppFiles.safety.appendingPathComponent("Collezione-copia-\(Int(Date().timeIntervalSince1970)).json") }

    private func makeSafetyCopy() async -> Bool {
        let snapshot = data, url = safetyURL()
        let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
            guard let d = try? BackupFile(data: snapshot).encoded() else { return false }
            return (try? d.write(to: url, options: .atomic)) != nil
        }.value
        refreshSafetyCopies()
        return ok
    }

    private func refreshSafetyCopies() {
        let all = ((try? FileManager.default.contentsOfDirectory(at: AppFiles.safety, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for u in all.dropFirst(5) { try? FileManager.default.removeItem(at: u) }
        safetyCopies = Array(all.prefix(5))
    }

    func safetyDate(_ url: URL) -> Date {
        Date(timeIntervalSince1970: Double(url.deletingPathExtension().lastPathComponent.split(separator: "-").last ?? "0") ?? 0)
    }

    func restore(copy url: URL) {
        guard let raw = try? Data(contentsOf: url), let f = try? BackupFile.decode(raw) else { return errorMessage = "Copia non leggibile." }
        apply(f)
    }

    // MARK: - Photos

    /// Saves a photo (JPEG, max 1600 px) and returns its file name.
    func savePhoto(_ image: UIImage, name: String = "\(UUID().uuidString.lowercased()).jpg") -> String? {
        guard let jpeg = image.resizedForStorage(maxSide: 1600).jpegData(compressionQuality: 0.82) else { return nil }
        do {
            try jpeg.write(to: AppFiles.photo(name), options: .atomic)
            return name
        } catch {
            errorMessage = "Non riesco a salvare la foto: \(error.localizedDescription)"
            return nil
        }
    }

    /// Removes photo files no piece uses, including those still needed to
    /// undo the import or to restore an automatic copy. Files of the last
    /// hour stay: they can belong to a piece being written.
    func cleanupOrphanPhotos() {
        guard isLoaded else { return }
        let used = data.photoNames.union(lastImport?.before.photoNames ?? []), copies = safetyCopies
        Task.detached(priority: .utility) {
            var keep = used
            for u in copies {
                // An unreadable copy: better not to delete anything.
                guard let raw = try? Data(contentsOf: u), let f = try? BackupFile.decode(raw) else { return }
                keep.formUnion(f.data.photoNames)
            }
            let files = (try? FileManager.default.contentsOfDirectory(at: AppFiles.photos, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for f in files where !keep.contains(f.lastPathComponent) {
                let date = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
                if date < Date().addingTimeInterval(-3600) { try? FileManager.default.removeItem(at: f) }
            }
        }
    }

    private func writePhotos(_ photos: [String: Data]) async {
        await Task.detached(priority: .userInitiated) {
            for (name, d) in photos where !name.contains("/") && !name.hasPrefix(".") {
                let url = AppFiles.photo(name)
                if !FileManager.default.fileExists(atPath: url.path) { try? d.write(to: url, options: .atomic) }
            }
        }.value
    }

    // MARK: - Export

    func exportJSON(photos: Bool) async -> Data? {
        let snapshot = data
        return await Task.detached(priority: .userInitiated) { () -> Data? in
            var files: [String: Data] = [:]
            if photos { for n in snapshot.photoNames { files[n] = try? Data(contentsOf: AppFiles.photo(n)) } }
            return try? BackupFile(data: snapshot, photos: photos ? files : nil).encoded(pretty: !photos)
        }.value
    }

    /// JSON opened with the app: goes to the import, which shows a preview.
    func handle(url: URL) {
        guard url.isFileURL else { return }
        switch FileText.read(url) {
        case .success(let text): sheet = .importer(text)
        case .failure: errorMessage = "Non riesco a leggere il file."
        }
    }

    func updateSettings(_ change: (inout AppSettings) -> Void) { mutate { change(&$0.settings) } }
}

enum FileText {
    static func read(_ url: URL) -> Result<String, Error> {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return Result {
            let d = try Data(contentsOf: url)
            guard let s = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .utf16) ?? String(data: d, encoding: .windowsCP1252) else { throw BackupError.unreadable }
            return s
        }
    }
}

extension UIImage {
    func resizedForStorage(maxSide: CGFloat) -> UIImage {
        let side = max(size.width, size.height) * scale
        guard side > maxSide else { return self }
        let k = maxSide / side * scale
        let target = CGSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
