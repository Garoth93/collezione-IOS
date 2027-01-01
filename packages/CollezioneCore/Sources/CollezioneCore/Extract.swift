import Foundation

public enum ExtractFormat: String, CaseIterable, Identifiable, Sendable {
    case csv, excel, pdf, text

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .csv: return "CSV"
        case .excel: return "Excel"
        case .pdf: return "PDF"
        case .text: return "Testo"
        }
    }
    public var fileExtension: String {
        switch self {
        case .csv: return "csv"
        case .excel: return "xlsx"
        case .pdf: return "pdf"
        case .text: return "txt"
        }
    }
    /// One row per piece with columns; the others are lists to read.
    public var isTable: Bool { self == .csv || self == .excel }
}

public enum ExtractCell: Equatable, Sendable {
    case empty, text(String), number(Double), money(Double), date(Date)

    public var isEmpty: Bool { self == .empty }

    /// To be read by a person.
    public var display: String {
        switch self {
        case .empty: return ""
        case .text(let s): return s
        case .number(let n): return Fmt.number(n, decimals: 6)
        case .money(let n): return Fmt.euro(n)
        case .date(let d): return Fmt.day(d)
        }
    }
}

public struct ExtractColumn: Equatable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
}

/// One piece of a PDF or text list.
public struct ExtractLine: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var photo: String?
    public var title: String
    public var details: String
}

public struct ExtractGroup: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var color: String
    public var pieces: Int
    public var lines: [ExtractLine]
}

/// Lists of chosen pieces for other programs and for people. Not meant to be
/// imported again: the JSON export is for that.
public enum Extract {
    static let common: [ExtractColumn] = [
        ("code", "Codice"), ("status", "Stato"), ("category", "Categoria"), ("subcategory", "Sottocategoria"), ("title", "Titolo"), ("series", "Serie"),
        ("volume", "Volume"), ("condition", "Condizione"), ("quantity", "Quantità"), ("purchaseDate", "Data acquisto"), ("price", "Prezzo acquisto"),
        ("value", "Valore stimato"), ("location", "Posizione"), ("barcode", "Codice a barre"), ("tags", "Tag"), ("notes", "Note"), ("loan", "In prestito a"), ("warranty", "Garanzia fino al")
    ].map { ExtractColumn(id: $0.0, name: $0.1) }

    /// Columns with something inside for these pieces. Fields with the same
    /// name in several categories share a column.
    public static func columns(_ items: [Item], in data: CollectionData) -> [ExtractColumn] {
        let always: Set<String> = ["code", "title", "category", "quantity"]
        var out = common.filter { c in always.contains(c.id) || items.contains { !cell(c.id, $0, data).isEmpty } }
        let byCategory = Dictionary(grouping: items, by: \.categoryID)
        for c in data.categories {
            guard let mine = byCategory[c.id] else { continue }
            for f in c.fields where mine.contains(where: { !($0.values[f.id]?.isEmpty ?? true) }) {
                let id = fieldID(f)
                if !out.contains(where: { $0.id == id }) { out.append(ExtractColumn(id: id, name: f.name)) }
            }
        }
        return out
    }

    /// Columns proposed for a format: all in a table, the essential in a list.
    public static func proposed(_ format: ExtractFormat, from all: [ExtractColumn]) -> Set<String> {
        let ids = Set(all.map(\.id))
        switch format {
        case .csv, .excel: return ids
        case .pdf: return ids.intersection(["title", "code", "subcategory", "condition", "quantity", "value"])
        case .text: return ids.intersection(["title", "subcategory", "quantity"])
        }
    }

    private static func fieldID(_ f: FieldDefinition) -> String { "field:\(Search.key(f.name))" }

    static func cell(_ id: String, _ it: Item, _ d: CollectionData) -> ExtractCell {
        func text(_ s: String?) -> ExtractCell { s.flatMap { $0.isEmpty ? nil : .text($0) } ?? .empty }
        switch id {
        case "code": return text(it.code)
        case "status": return .text(it.status == .owned ? "Collezione" : "Desideri")
        case "category": return text(d.category(it.categoryID)?.name)
        case "subcategory": return text(d.category(it.categoryID)?.subcategory(it.subcategoryID)?.name)
        case "title": return .text(it.displayTitle)
        case "series": return text(d.series(it.seriesID)?.name)
        case "volume": return it.volume.map { .number(Double($0)) } ?? .empty
        case "condition": return text(it.condition)
        case "quantity": return .number(Double(it.quantity))
        case "purchaseDate": return it.purchaseDate.map { .date($0) } ?? .empty
        case "price": return it.purchasePrice.map { .money($0) } ?? .empty
        case "value": return it.estimatedValue.map { .money($0) } ?? .empty
        case "location": return text(it.location)
        case "barcode": return text(it.barcode)
        case "tags": return text(it.tags.joined(separator: ", "))
        case "notes": return text(it.notes)
        case "loan": return text(it.openLoan?.person)
        case "warranty": return it.warrantyUntil.map { .date($0) } ?? .empty
        default:
            guard let f = d.category(it.categoryID)?.fields.first(where: { fieldID($0) == id && !(it.values[$0.id]?.isEmpty ?? true) }), let v = it.values[f.id] else { return .empty }
            switch v {
            case .number(let n): return f.kind == .price ? .money(n) : .number(n)
            case .date(let x): return .date(x)
            default: return text(f.display(v))
            }
        }
    }

    // MARK: Tables

    public static func csv(_ items: [Item], columns: [ExtractColumn], in data: CollectionData) -> Data {
        func quoted(_ s: String) -> String {
            s.contains(where: { $0 == ";" || $0 == "\"" || $0.isNewline }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        func plain(_ c: ExtractCell) -> String {
            switch c {
            case .empty: return ""
            case .text(let s): return quoted(s)
            case .number(let n), .money(let n): return number(n).replacingOccurrences(of: ".", with: ",")
            case .date(let d): return Fmt.isoDay(d)
            }
        }
        // Semicolon, decimal comma and BOM: opens well in the Italian Excel.
        var out = "\u{FEFF}" + columns.map { quoted($0.name) }.joined(separator: ";") + "\r\n"
        for it in items { out += columns.map { plain(cell($0.id, it, data)) }.joined(separator: ";") + "\r\n" }
        return Data(out.utf8)
    }

    private static func number(_ n: Double) -> String { n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n) }

    /// A real .xlsx: numbers, dates and prices keep their type, with a fixed
    /// header row and the automatic filter.
    public static func xlsx(_ items: [Item], columns: [ExtractColumn], in data: CollectionData) -> Data {
        var widths = columns.map { $0.name.count + 4 }
        func textCell(_ ref: String, _ s: String, _ style: Int) -> String { "<c r=\"\(ref)\" s=\"\(style)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(String(s.prefix(32_000))))</t></is></c>" }
        var rows = "<row r=\"1\">" + columns.enumerated().map { textCell("\(letters($0.offset))1", $0.element.name, 1) }.joined() + "</row>"
        for (i, it) in items.enumerated() {
            rows += "<row r=\"\(i + 2)\">"
            for (k, col) in columns.enumerated() {
                let ref = "\(letters(k))\(i + 2)", c = cell(col.id, it, data)
                widths[k] = max(widths[k], min(50, c.display.count + 2))
                switch c {
                case .empty: break
                case .text(let s): rows += textCell(ref, s, 0)
                case .number(let n): rows += "<c r=\"\(ref)\"><v>\(number(n))</v></c>"
                case .money(let n): rows += "<c r=\"\(ref)\" s=\"2\"><v>\(number(n))</v></c>"
                case .date(let d): rows += "<c r=\"\(ref)\" s=\"3\"><v>\(serial(d))</v></c>"
                }
            }
            rows += "</row>"
        }
        let last = "\(letters(max(0, columns.count - 1)))\(items.count + 1)"
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main", rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", pack = "http://schemas.openxmlformats.org/package/2006"
        let sheet = head + "<worksheet xmlns=\"\(main)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>"
            + widths.enumerated().map { "<col min=\"\($0.offset + 1)\" max=\"\($0.offset + 1)\" width=\"\($0.element)\" customWidth=\"1\"/>" }.joined()
            + "</cols><sheetData>\(rows)</sheetData><autoFilter ref=\"A1:\(last)\"/></worksheet>"
        let styles = head + "<styleSheet xmlns=\"\(main)\"><numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"#,##0.00\\ &quot;€&quot;\"/></numFmts>"
            + "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>"
            + "<fills count=\"3\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill><fill><patternFill patternType=\"solid\"><fgColor rgb=\"FFE6DFFF\"/></patternFill></fill></fills>"
            + "<borders count=\"1\"><border/></borders><cellStyleXfs count=\"1\"><xf/></cellStyleXfs><cellXfs count=\"4\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>"
            + "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"2\" borderId=\"0\" xfId=\"0\" applyFont=\"1\" applyFill=\"1\"/><xf numFmtId=\"164\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/>"
            + "<xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/></cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>"
        let type = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        return Zip.stored([
            ("[Content_Types].xml", head + "<Types xmlns=\"\(pack)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"\(type).sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"\(type).worksheet+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"\(type).styles+xml\"/></Types>"),
            ("_rels/.rels", head + "<Relationships xmlns=\"\(pack)/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", head + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(rel)\"><sheets><sheet name=\"Collezione\" sheetId=\"1\" r:id=\"rId1\"/></sheets><definedNames><definedName name=\"_xlnm._FilterDatabase\" localSheetId=\"0\" hidden=\"1\">Collezione!$A$1:$\(letters(max(0, columns.count - 1)))$\(items.count + 1)</definedName></definedNames></workbook>"),
            ("xl/_rels/workbook.xml.rels", head + "<Relationships xmlns=\"\(pack)/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\"\(rel)/styles\" Target=\"styles.xml\"/></Relationships>"),
            ("xl/styles.xml", styles),
            ("xl/worksheets/sheet1.xml", sheet)
        ].map { ($0.0, Data($0.1.utf8)) })
    }

    /// 0 → A, 26 → AA.
    static func letters(_ i: Int) -> String {
        var n = i + 1, s = ""
        while n > 0 { s = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + s; n = (n - 1) / 26 }
        return s
    }

    /// Days since 30/12/1899, as Excel counts them.
    static func serial(_ d: Date) -> Int {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let p = Fmt.isoDay(d).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let day = utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2])), let zero = utc.date(from: DateComponents(year: 1899, month: 12, day: 30)) else { return 0 }
        return Int((day.timeIntervalSince(zero) / 86_400).rounded())
    }

    static func xml(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            switch u {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\t", "\n": out.unicodeScalars.append(u)
            default: if u.value >= 32, u.value != 0xFFFE, u.value != 0xFFFF { out.unicodeScalars.append(u) } // the others break the file
            }
        }
        return out
    }

    // MARK: Lists

    /// Pieces by category, in the order of the categories.
    public static func groups(_ items: [Item], columns: [ExtractColumn], in data: CollectionData) -> [ExtractGroup] {
        let clear: Set<String> = ["code", "subcategory", "condition", "location", "series", "tags", "notes"] // need no label
        let by = Dictionary(grouping: items, by: \.categoryID)
        return data.categories.compactMap { c in
            guard let mine = by[c.id] else { return nil }
            let lines = mine.map { it -> ExtractLine in
                let parts = columns.compactMap { col -> String? in
                    let v = cell(col.id, it, data)
                    switch col.id {
                    case "title", "category": return nil
                    case "quantity": return it.quantity > 1 ? "×\(it.quantity)" : nil
                    case "status": return it.status == .wish ? "desiderio" : nil
                    default: return v.isEmpty ? nil : clear.contains(col.id) ? v.display : "\(col.name): \(v.display)"
                    }
                }
                return ExtractLine(id: it.id, photo: it.photos.first, title: it.displayTitle, details: parts.map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }.joined(separator: " · "))
            }
            return ExtractGroup(id: c.id, name: c.name, color: c.color, pieces: mine.reduce(0) { $0 + $1.quantity }, lines: lines)
        }
    }

    /// "25 pezzi · valore stimato 981 €"; the value only if its column is there.
    public static func summary(_ items: [Item], columns: [ExtractColumn]) -> String {
        let n = items.reduce(0) { $0 + $1.quantity }
        var s = n == 1 ? "1 pezzo" : "\(n) pezzi"
        let value = items.reduce(0) { $0 + ($1.estimatedValue ?? 0) * Double($1.quantity) }
        if value > 0, columns.contains(where: { $0.id == "value" }) { s += " · valore stimato \(Fmt.euro(value))" }
        return s
    }

    public static func text(_ items: [Item], columns: [ExtractColumn], in data: CollectionData, now: Date = Date()) -> String {
        var out = "Collezione · \(Fmt.day(now))\n\(summary(items, columns: columns))\n"
        for g in groups(items, columns: columns, in: data) {
            out += "\n\(g.name.uppercased()) (\(g.pieces))\n"
            for l in g.lines { out += "- \(l.title)\(l.details.isEmpty ? "" : " · \(l.details)")\n" }
        }
        return out
    }
}

/// Zip without compression: all that an .xlsx needs.
enum Zip {
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }

    static func crc(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }

    static func stored(_ files: [(String, Data)]) -> Data {
        var out = Data(), central = Data()
        func put16(_ v: Int, _ d: inout Data) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8 & 0xFF)) }
        func put32(_ v: Int, _ d: inout Data) { put16(v & 0xFFFF, &d); put16(v >> 16 & 0xFFFF, &d) }
        for (name, body) in files {
            let n = Data(name.utf8), at = out.count
            var common = Data()
            put16(20, &common); put16(0x0800, &common); put16(0, &common); put16(0, &common); put16(0x21, &common) // 1/1/1980
            put32(Int(crc(body)), &common); put32(body.count, &common); put32(body.count, &common); put16(n.count, &common); put16(0, &common)
            put32(0x0403_4B50, &out); out += common + n + body
            put32(0x0201_4B50, &central); put16(20, &central); central += common
            put16(0, &central); put16(0, &central); put16(0, &central); put32(0, &central); put32(at, &central)
            central += n
        }
        let start = out.count
        out += central
        put32(0x0605_4B50, &out); put16(0, &out); put16(0, &out); put16(files.count, &out); put16(files.count, &out)
        put32(central.count, &out); put32(start, &out); put16(0, &out)
        return out
    }
}
