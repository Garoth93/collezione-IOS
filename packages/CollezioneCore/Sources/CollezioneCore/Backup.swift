import Foundation

/// Minimal JSON persistence for any `Codable` value (atomic writes).
public struct JSONFileStore<Value: Codable>: Sendable {
    public let url: URL
    public let compact: Bool

    public init(url: URL, compact: Bool = false) {
        self.url = url
        self.compact = compact
    }

    /// nil when the file does not exist yet.
    public func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.decoder.decode(Value.self, from: Data(contentsOf: url))
    }

    public func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder(compact: compact).encode(value).write(to: url, options: .atomic)
    }

    public static func encoder(compact: Bool = false) -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = compact ? [.sortedKeys] : [.prettyPrinted, .sortedKeys]
        return e
    }

    public static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

public enum BackupError: Error, Equatable, LocalizedError {
    case wrongApp
    case unreadable
    case newerVersion

    public var errorDescription: String? {
        switch self {
        case .wrongApp: return "Questo file non è un backup di Collezione."
        case .unreadable: return "File non leggibile."
        case .newerVersion: return "Il file è stato creato da una versione più recente dell'app: aggiornala e riprova."
        }
    }
}

/// Versioned backup file (JSON). In iCloud the photos are separate files
/// next to it; the manual export embeds them in base64 (`photos`).
public struct BackupFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let appName = "Collezione"

    public var version: Int
    public var app: String
    public var exportedAt: Date
    public var data: CollectionData
    /// File name → base64 JPEG (manual export only).
    public var photos: [String: String]?

    public init(data: CollectionData, photos: [String: Data]? = nil, now: Date = Date()) {
        version = Self.currentVersion
        app = Self.appName
        exportedAt = now
        self.data = data
        self.photos = photos?.mapValues { $0.base64EncodedString() }
    }

    public func encoded(pretty: Bool = false) throws -> Data {
        try JSONFileStore<BackupFile>.encoder(compact: !pretty).encode(self)
    }

    public static func decode(_ data: Data) throws -> BackupFile {
        guard let file = try? JSONFileStore<BackupFile>.decoder.decode(BackupFile.self, from: data) else {
            throw BackupError.unreadable
        }
        guard file.app == appName else { throw BackupError.wrongApp }
        guard file.version <= currentVersion else { throw BackupError.newerVersion }
        return file
    }

    /// Looks like an export of this app (used to choose the import path).
    public static func isExport(_ data: Data) -> Bool {
        struct Head: Decodable { var app: String; var version: Int }
        return (try? JSONDecoder().decode(Head.self, from: data))?.app == appName
    }

    public static func fileName(_ kind: String, ext: String, date: Date = Date()) -> String { "Collezione-\(kind)-\(Fmt.isoDay(date)).\(ext)" }

    public var photoData: [String: Data] {
        (photos ?? [:]).compactMapValues { Data(base64Encoded: $0) }
    }
}

/// Automatic backups in iCloud Drive: shared container
/// `iCloud.com.garoth93.backup`, sub-folder "collezione", visible in Files.
///
/// Files: `Collezione-backup-yyyy-MM-dd.json` (one per day, the last
/// `keepDaily` kept), `Collezione-backup-latest.json`, and `photos/<name>`
/// written once (photos never change: a new photo gets a new name).
public enum CloudBackupPlan {
    public static let containerID = "iCloud.com.garoth93.backup"
    public static let folderName = "collezione"
    public static let latestName = "Collezione-backup-latest.json"
    public static let prefix = "Collezione-backup-"
    public static let photosFolder = "photos"
    public static let keepDaily = 30

    public struct Entry: Equatable, Hashable, Sendable, Identifiable {
        public var id: String { name }
        public var name: String
        /// Day of the backup (nil for "latest").
        public var day: Date?
        public var isLatest: Bool { day == nil }
    }

    private static func dayFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    public static func dailyName(for date: Date) -> String {
        "\(prefix)\(dayFormatter().string(from: date)).json"
    }

    /// iCloud placeholder of a file not downloaded yet: ".name.json.icloud".
    public static func realName(_ fileName: String) -> String {
        guard fileName.hasPrefix("."), fileName.hasSuffix(".icloud") else { return fileName }
        return String(fileName.dropFirst().dropLast(".icloud".count))
    }

    /// Backups found in the folder, newest first ("latest" on top).
    public static func entries(fromFileNames names: [String]) -> [Entry] {
        let f = dayFormatter()
        var latest: Entry?
        var daily: [Entry] = []
        for raw in Set(names.map(realName)) {
            if raw == latestName {
                latest = Entry(name: raw, day: nil)
            } else if raw.hasPrefix(prefix), raw.hasSuffix(".json") {
                let stamp = String(raw.dropFirst(prefix.count).dropLast(5))
                if let d = f.date(from: stamp) { daily.append(Entry(name: raw, day: d)) }
            }
        }
        daily.sort { $0.day! > $1.day! }
        return (latest.map { [$0] } ?? []) + daily
    }

    /// Daily files beyond the newest `keep`.
    public static func namesToPrune(_ names: [String], keep: Int = keepDaily) -> [String] {
        let daily = entries(fromFileNames: names).filter { !$0.isLatest }
        return daily.count > keep ? daily[keep...].map(\.name) : []
    }

    /// Photos to upload: wanted ones not yet in iCloud.
    public static func missing(_ wanted: [String], existing: [String]) -> [String] {
        let have = Set(existing.map(realName))
        return wanted.filter { !have.contains($0) }
    }

    /// Fingerprint of the content (not of the moment): unchanged → no new
    /// backup needed.
    public static func fingerprint(_ backup: BackupFile) -> String {
        var b = backup
        b.exportedAt = Date(timeIntervalSince1970: 0)
        b.data.revision = 0
        guard let data = try? JSONFileStore<BackupFile>.encoder(compact: true).encode(b) else { return "" }
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in data {
            h ^= UInt64(byte)
            h = h &* 0x100_0000_01b3
        }
        return String(h, radix: 16) + "-" + String(data.count)
    }
}

/// Restoring a whole backup: the counters never go back, so codes given
/// after the backup are not reused.
extension CollectionData {
    public func replaced(by incoming: CollectionData) -> CollectionData {
        var out = incoming
        out.counters.merge(counters) { max($0, $1) }
        out.registerCodes(items.map(\.code) + incoming.items.map(\.code))
        out.revision = max(revision, incoming.revision) + 1
        return out
    }
}

/// CSV of all the pieces: `;` and BOM so that Excel in Italian opens it
/// directly; one column per extra field (same name = same column).
public enum CSVExport {
    public static func make(_ data: CollectionData, items: [Item]? = nil) -> String {
        let list = items ?? data.items
        var columns: [String] = []
        for c in data.categories where list.contains(where: { $0.categoryID == c.id }) {
            for f in c.fields where list.contains(where: { $0.values[f.id] != nil }) && !columns.contains(f.name) { columns.append(f.name) }
        }
        let head = ["Codice", "Stato", "Categoria", "Sottocategoria", "Titolo", "Serie", "Volume", "Condizione", "Quantità", "Data acquisto",
                    "Prezzo acquisto", "Valore stimato", "Posizione", "Codice a barre", "Tag", "Note", "In prestito a", "Garanzia fino al"] + columns
        var rows = [head]
        for it in list {
            let c = data.category(it.categoryID)
            let status: String = it.status == .owned ? "Collezione" : "Desideri"
            let sub: String = c?.subcategory(it.subcategoryID)?.name ?? ""
            let series: String = data.series(it.seriesID)?.name ?? ""
            let volume: String = it.volume.map { String($0) } ?? ""
            let bought: String = it.purchaseDate.map { Fmt.isoDay($0) } ?? ""
            let warranty: String = it.warrantyUntil.map { Fmt.isoDay($0) } ?? ""
            var r: [String] = [it.code, status, c?.name ?? "", sub, it.title, series, volume, it.condition ?? ""]
            r += [String(it.quantity), bought, number(it.purchasePrice), number(it.estimatedValue), it.location, it.barcode]
            r += [it.tags.joined(separator: ", "), it.notes, it.openLoan?.person ?? "", warranty]
            for col in columns {
                guard let f = c?.fields.first(where: { $0.name == col && it.values[$0.id] != nil }), let v = it.values[f.id] else { r.append(""); continue }
                r.append(v.number == nil ? f.plain(v) : number(v.number))
            }
            rows.append(r)
        }
        return "\u{FEFF}" + rows.map { $0.map(cell).joined(separator: ";") }.joined(separator: "\r\n") + "\r\n"
    }

    static func number(_ v: Double?) -> String {
        guard let v else { return "" }
        return (v == v.rounded() ? String(Int(v)) : String(v)).replacingOccurrences(of: ".", with: ",")
    }

    static func cell(_ s: String) -> String {
        s.contains(where: { $0 == ";" || $0 == "\"" || $0.isNewline }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}
