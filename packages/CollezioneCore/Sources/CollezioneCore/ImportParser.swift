import Foundation

/// JSON with types kept apart (true ≠ 1 on every platform).
public enum JSONValue: Decodable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null } else if let v = try? c.decode(Bool.self) { self = .bool(v) } else if let v = try? c.decode(Double.self) { self = .number(v) } else if let v = try? c.decode(String.self) { self = .string(v) } else if let v = try? c.decode([JSONValue].self) { self = .array(v) } else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    /// Text of a simple value; nil for null and for "null", "n/d", "?".
    var plain: String? {
        switch self {
        case .null, .object: return nil
        case .bool(let b): return b ? "sì" : "no"
        case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .string(let s):
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return ["", "null", "n/d", "n.d.", "nd", "?", "-", "none", "sconosciuto", "non leggibile", "unknown"].contains(t.lowercased()) ? nil : t
        case .array(let a):
            let t = a.compactMap(\.plain)
            return t.isEmpty ? nil : t.joined(separator: ", ")
        }
    }

    var object: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var array: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
}

/// Where a piece is in a photo, as fractions of width and height from the
/// top left corner. The AI writes it as [left, top, right, bottom] in 0…1000.
public struct CropBox: Equatable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }

    /// nil when the numbers can't be a usable box.
    init?(_ v: [Double]) {
        guard v.count == 4, v.allSatisfy({ $0.isFinite && $0 >= 0 }), let top = v.max(), top <= 1050 else { return nil }
        let n = v.map { min(1, top <= 1 ? $0 : $0 / 1000) }
        self.init(x: n[0], y: n[1], width: n[2] - n[0], height: n[3] - n[1])
        guard width >= 0.02, height >= 0.02 else { return nil }
    }

    public func expanded(by k: Double) -> CropBox {
        let l = max(0, x - width * k), t = max(0, y - height * k)
        return CropBox(x: l, y: t, width: min(1, x + width * (1 + k)) - l, height: min(1, y + height * (1 + k)) - t)
    }

    /// 0…1: how much two boxes are the same (intersection over union).
    public func overlap(_ o: CropBox) -> Double {
        let w = min(x + width, o.x + o.width) - max(x, o.x), h = min(y + height, o.y + o.height) - max(y, o.y)
        guard w > 0, h > 0 else { return 0 }
        return w * h / (width * height + o.width * o.height - w * h)
    }
}

public struct RawField: Equatable, Sendable {
    public var name: String
    public var value: String
}

/// One piece as written in the JSON, still made of names.
public struct RawPiece: Equatable, Sendable {
    public var category = ""
    public var subcategory = ""
    public var title = ""
    public var series = ""
    public var seriesTotal: Int?
    public var volume: Int?
    public var quantity: Int?
    public var condition = ""
    public var purchaseDate = ""
    public var purchasePrice = ""
    public var estimatedValue = ""
    public var location = ""
    public var notes = ""
    public var tags: [String] = []
    public var barcode = ""
    public var wish: Bool?
    public var fields: [RawField] = []
    public var toVerify: String?
    /// Number of the photo, from 1, and place of the piece in it.
    public var photo: Int?
    public var box: CropBox?
    /// The original piece, when the file is an export of the app.
    public var base: Item?
}

public struct ImportRow: Equatable, Identifiable, Sendable {
    public var id = UUID()
    /// Position in the file, from 1.
    public var number: Int
    public var raw = RawPiece()
    /// Unreadable row: the text found.
    public var broken: String?
    public var included = true
    /// nil = the choice made for all.
    public var action: DuplicateAction?
    /// Row corrected by hand.
    public var override: Item?
    public var overrideSeries: String?
    /// Name of the photo cut out by the app; the file is written at the confirmation.
    public var crop: String?
}

public enum DuplicateAction: String, CaseIterable, Sendable {
    case skip, photo, update, sum, create

    public var title: String {
        switch self {
        case .skip: return "Salta"
        case .photo: return "Solo la foto"
        case .update: return "Aggiorna"
        case .sum: return "Somma quantità"
        case .create: return "Crea comunque"
        }
    }
}

public struct ImportDraft: Equatable, Sendable {
    public var rows: [ImportRow]
    /// Set when the file is an export of the app.
    public var export: BackupFile?
    public var isExport: Bool { export != nil }
    /// How many photos the boxes refer to; 0 = no piece to cut out.
    public var photosNeeded: Int { rows.compactMap { $0.raw.box == nil ? nil : $0.raw.photo }.max() ?? 0 }

    public enum ParseError: Error, Equatable, LocalizedError {
        case noJSON, noPieces

        public var errorDescription: String? {
            switch self {
            case .noJSON: return "Nel testo non c'è un JSON. Incolla la risposta dell'AI così com'è, con le parentesi graffe."
            case .noPieces: return "Il JSON non contiene pezzi: manca l'elenco «pezzi»."
            }
        }
    }
}

/// Reads the pasted text or the file: code fences, text around, trailing
/// commas, curly quotes and cut answers are accepted; a broken row is
/// reported and the others go on.
public enum ImportParser {
    public static func parse(_ text: String) throws -> ImportDraft {
        let whole = Data(text.utf8)
        if BackupFile.isExport(whole) { return draft(from: try BackupFile.decode(whole)) }
        for b in blocks(text) where BackupFile.isExport(Data(b.utf8)) { return draft(from: try BackupFile.decode(Data(b.utf8))) }

        var rows: [ImportRow] = []
        var found = false
        for b in blocks(text) {
            guard let v = decode(b) else {
                let r = salvage(b)
                if !r.isEmpty { found = true; rows += r }
                continue
            }
            found = true
            rows += read(v)
        }
        guard found else { throw ImportDraft.ParseError.noJSON }
        guard !rows.isEmpty else { throw ImportDraft.ParseError.noPieces }
        for i in rows.indices { rows[i].number = i + 1 }
        return ImportDraft(rows: rows)
    }

    // MARK: Text → JSON

    /// The JSON parts of a text: fenced blocks, or from the first bracket to the last.
    static func blocks(_ text: String) -> [String] {
        func cut(_ s: String) -> String? {
            guard let a = s.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
            // Cut answers have no closing bracket: keep all the rest.
            let z = s.lastIndex(where: { $0 == "}" || $0 == "]" })
            var end = z.map { $0 > a ? s.index(after: $0) : s.endIndex } ?? s.endIndex
            if s[end...].contains("{") { end = s.endIndex } // cut in the middle of a piece: it must be reported
            let out = String(s[a..<end])
            return out.contains("\"") || out.contains("“") || out.contains("[]") ? out : nil
        }
        let parts = text.components(separatedBy: "```")
        if parts.count > 1 {
            let inside = parts.enumerated().filter { $0.offset % 2 == 1 }.compactMap { cut($0.element) }
            if !inside.isEmpty { return inside }
        }
        // Plain text: skip brackets of the introduction, e.g. "Ecco [12 pezzi]:".
        if let r = text.range(of: #"[\{\[]\s*[\{\["“\]\}]"#, options: .regularExpression) { return [cut(String(text[r.lowerBound...]))].compactMap { $0 } }
        return []
    }

    static func decode(_ s: String) -> JSONValue? {
        if let v = try? JSONDecoder().decode(JSONValue.self, from: Data(s.utf8)) { return v }
        return try? JSONDecoder().decode(JSONValue.self, from: Data(repaired(s).utf8))
    }

    /// Curly quotes used as delimiters, trailing commas, non-breaking spaces, Python words.
    static func repaired(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{FEFF}", with: "")
        if !t.contains("\"") || t.range(of: #"[\{,]\s*[“”]"#, options: .regularExpression) != nil {
            t = t.replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
        }
        for (a, b) in [(#",(\s*[\}\]])"#, "$1"), (#":\s*None\b"#, ": null"), (#":\s*True\b"#, ": true"), (#":\s*False\b"#, ": false"), (#"(?m)^\s*//.*$"#, "")] {
            t = t.replacingOccurrences(of: a, with: b, options: .regularExpression)
        }
        return t
    }

    /// The JSON as a whole does not parse: read piece by piece. Pieces are
    /// split where one object ends and the next begins.
    static func salvage(_ s: String) -> [ImportRow] {
        var body = Substring(s)
        var common: [String: JSONValue] = [:]
        if let r = s.range(of: #""(pezzi|elementi|items|articoli)"\s*:\s*\["#, options: .regularExpression) {
            body = s[r.upperBound...]
            if let c = s[..<r.lowerBound].range(of: #""comuni"\s*:\s*\{"#, options: .regularExpression) {
                let rest = String(s[s.index(before: c.upperBound)..<r.lowerBound])
                if let z = rest.lastIndex(of: "}") { common = decode(String(rest[...z]))?.object ?? [:] }
            }
        } else if s.hasPrefix("[") { body = s.dropFirst() }
        let marked = String(body).replacingOccurrences(of: #"\}\s*,?\s*\{"#, with: "}\u{1}{", options: .regularExpression)
        var rows: [ImportRow] = []
        for chunk in marked.split(separator: "\u{1}") {
            var t = String(chunk).trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.contains(where: \.isLetter) else { continue }
            var value = decode(t)
            // Last piece: drop the closing brackets of the list, one at a time.
            while value == nil, let last = t.last, "]},\n\r\t ".contains(last) {
                t.removeLast()
                value = decode(t)
            }
            if let o = value?.object, let r = piece(o, common: common) {
                rows += r.map { ImportRow(number: 0, raw: $0) }
            } else {
                rows.append(ImportRow(number: 0, broken: String(chunk.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))))
            }
        }
        return rows
    }

    // MARK: JSON → pieces

    static let listKeys: Set<String> = ["pezzi", "elementi", "items", "articoli", "collezione", "oggetti", "data"]

    static func read(_ v: JSONValue) -> [ImportRow] {
        var list: [JSONValue] = []
        var common: [String: JSONValue] = [:]
        switch v {
        case .array(let a): list = a
        case .object(let o):
            common = o.first { Search.key($0.key) == "comuni" }?.value.object ?? [:]
            if let l = o.first(where: { listKeys.contains(Search.key($0.key)) && $0.value.array != nil })?.value.array { list = l } else if piece(o, common: [:]) != nil { list = [v] }
        default: break
        }
        return list.flatMap { e -> [ImportRow] in
            if let o = e.object, let r = piece(o, common: common) { return r.map { ImportRow(number: 0, raw: $0) } }
            return [ImportRow(number: 0, broken: e.plain ?? "riga vuota")]
        }
    }

    /// nil when the object has nothing that looks like a piece. A range of
    /// volumes ("1-20") becomes one piece per volume.
    static func piece(_ o: [String: JSONValue], common: [String: JSONValue]) -> [RawPiece]? {
        var p = RawPiece()
        var volumes: [Int] = []
        func add(_ key: String, _ v: JSONValue, onlyIfEmpty: Bool) {
            func put(_ path: WritableKeyPath<RawPiece, String>) {
                guard let s = v.plain, !onlyIfEmpty || p[keyPath: path].isEmpty else { return }
                p[keyPath: path] = s
            }
            switch Search.key(key) {
            case "categoria", "category": put(\.category)
            case "sottocategoria", "subcategory": put(\.subcategory)
            case "titolo", "title", "nome", "name": put(\.title)
            case "serie", "series": put(\.series)
            case "totalevolumi", "volumitotali": p.seriesTotal = p.seriesTotal ?? v.plain.flatMap { Int($0) }
            case "volume", "volumi", "numerovolume":
                guard volumes.isEmpty, let s = v.plain else { return }
                volumes = Volumes.parse(s)
                if volumes.isEmpty { p.fields.append(RawField(name: key, value: s)) }
            case "quantita", "quantity", "qta": if p.quantity == nil { p.quantity = v.plain.flatMap(Fmt.parseNumber).map { max(1, Int($0)) } }
            case "condizione", "condition", "stato": 
                // "stato" is also used for collection / wish list.
                if let s = v.plain, let w = wishWord(s) { p.wish = p.wish ?? w } else { put(\.condition) }
            case "desideri", "wishlist": if let b = v.plain.flatMap(Fmt.parseBool) { p.wish = p.wish ?? b }
            case "dataacquisto", "datadiacquisto", "purchasedate": put(\.purchaseDate)
            case "prezzoacquisto", "prezzodiacquisto", "prezzo", "purchaseprice": put(\.purchasePrice)
            case "valorestimato", "valore", "estimatedvalue": put(\.estimatedValue)
            case "posizione", "location": put(\.location)
            case "note", "notes": put(\.notes)
            case "tag", "tags":
                let t = v.array?.compactMap(\.plain) ?? v.plain?.split(whereSeparator: { $0 == "," || $0 == ";" }).map { $0.trimmingCharacters(in: .whitespaces) } ?? []
                p.tags = CollectionData.cleanTags(p.tags + t)
            case "barcode", "codiceabarre", "ean", "isbn", "upc": put(\.barcode)
            case "daverificare", "toverify":
                if case .bool(false) = v { return }
                if case .bool(true) = v { p.toVerify = p.toVerify ?? "Da controllare"; return }
                if let s = v.plain, Fmt.parseBool(s) != false, p.toVerify == nil { p.toVerify = Fmt.parseBool(s) == true ? "Da controllare" : s }
            case "foto", "photo": p.photo = p.photo ?? v.plain.flatMap(Fmt.parseNumber).flatMap { $0 >= 1 && $0 <= 1000 ? Int($0) : nil }
            case "riquadro", "ritaglio", "box": p.box = p.box ?? CropBox((v.array ?? []).compactMap { $0.plain.flatMap(Double.init) })
            case "campi", "fields": for (k, f) in (v.object ?? [:]).sorted(by: { $0.key < $1.key }) { field(k, f) }
            case "codice", "code", "id", "comuni": break // the code is always given by the app
            default: field(key, v)
            }
        }
        func field(_ name: String, _ v: JSONValue) {
            guard let s = v.plain, !p.fields.contains(where: { Search.key($0.name) == Search.key(name) }) else { return }
            p.fields.append(RawField(name: name, value: s))
        }
        for (k, v) in o.sorted(by: { $0.key < $1.key }) { add(k, v, onlyIfEmpty: false) }
        guard !p.title.isEmpty || !p.series.isEmpty || !p.barcode.isEmpty || !p.category.isEmpty || !p.fields.isEmpty else { return nil }
        for (k, v) in common.sorted(by: { $0.key < $1.key }) { add(k, v, onlyIfEmpty: true) }
        if p.box != nil, p.photo == nil { p.photo = 1 }
        if volumes.count > 1 { p.box = nil } // one box can't be the cover of many volumes
        guard volumes.count > 1 else {
            p.volume = volumes.first
            return [p]
        }
        return volumes.map { v in
            var c = p
            c.volume = v
            if !p.series.isEmpty { c.title = Volumes.title(p.series, v) }
            return c
        }
    }

    static func wishWord(_ s: String) -> Bool? {
        switch Search.key(s) {
        case "desideri", "desiderato", "wishlist", "listadesideri", "wish": return true
        case "collezione", "posseduto", "incollezione", "owned": return false
        default: return nil
        }
    }

    // MARK: Export of the app

    static func draft(from file: BackupFile) -> ImportDraft {
        let d = file.data
        let rows = d.items.enumerated().map { i, it -> ImportRow in
            let c = d.category(it.categoryID), s = d.series(it.seriesID)
            var p = RawPiece()
            p.category = c?.name ?? ""
            p.subcategory = c?.subcategory(it.subcategoryID)?.name ?? ""
            p.title = it.title
            p.series = s?.name ?? ""
            p.seriesTotal = s?.total
            p.volume = it.volume
            p.quantity = it.quantity
            p.condition = it.condition ?? ""
            p.location = it.location
            p.notes = it.notes
            p.tags = it.tags
            p.barcode = it.barcode
            p.wish = it.status == .wish
            p.toVerify = it.toVerify
            p.fields = (c?.activeFields(for: it.subcategoryID) ?? []).compactMap { f in it.values[f.id].map { RawField(name: f.name, value: f.plain($0)) } }
            p.base = it
            return ImportRow(number: i + 1, raw: p)
        }
        return ImportDraft(rows: rows, export: file)
    }
}
