import Foundation

// All the changes to the collection. The app calls these inside
// `AppModel.mutate`; every rule here has a test.

public enum CodeRules {
    /// Used when a piece has no subcategory: "GIO-GEN-0001".
    public static let genericSub = "GEN"

    /// Uppercase letters and digits, max 5.
    public static func clean(_ raw: String) -> String {
        let s = raw.folding(options: .diacriticInsensitive, locale: Locale(identifier: "it_IT")).uppercased()
        return String(s.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(5))
    }

    /// First free code for a name: "Orologi" → "ORO", then "ORO2".
    public static func suggest(for name: String, taken: Set<String>) -> String {
        let letters = clean(String(name.folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber }))
        let base = letters.isEmpty ? "CAT" : String(letters.prefix(3))
        if !taken.contains(base) { return base }
        var n = 2
        while taken.contains("\(base)\(n)") { n += 1 }
        return "\(base)\(n)"
    }

    public static func prefix(_ category: Category?, _ subcategoryID: UUID?) -> String {
        "\(category?.code ?? "CAT")-\(category?.subcategory(subcategoryID)?.code ?? genericSub)"
    }

    /// "GIO-PS2-0012" → ("GIO-PS2", 12)
    public static func split(_ code: String) -> (prefix: String, number: Int)? {
        guard let dash = code.lastIndex(of: "-"), let n = Int(code[code.index(after: dash)...]) else { return nil }
        return (String(code[..<dash]), n)
    }
}

public enum FieldChange: Equatable, Sendable {
    case archived(String)
    case converted(String, kept: Int)
}

extension CollectionData {
    // MARK: Codes

    /// Next code of a prefix. The counter only grows and also considers the
    /// codes present, so a number is never given twice.
    public mutating func takeCode(categoryID: UUID, subcategoryID: UUID?) -> String {
        let prefix = CodeRules.prefix(category(categoryID), subcategoryID)
        if counters[prefix] == nil { registerCodes(items.map(\.code)) }
        let n = (counters[prefix] ?? 0) + 1
        counters[prefix] = n
        return "\(prefix)-\(String(format: "%04d", n))"
    }

    /// Raises the counters to cover these codes.
    public mutating func registerCodes(_ codes: [String]) {
        for c in codes { if let (p, n) = CodeRules.split(c) { counters[p] = max(counters[p] ?? 0, n) } }
    }

    // MARK: Items

    /// Inserts or updates a piece. The code is assigned here and never
    /// changes, whatever the caller passes for an existing piece.
    @discardableResult
    public mutating func save(_ item: Item, now: Date = Date()) -> Item {
        var it = item
        it.title = it.title.trimmingCharacters(in: .whitespacesAndNewlines)
        it.location = it.location.trimmingCharacters(in: .whitespacesAndNewlines)
        it.barcode = Barcode.normalize(it.barcode)
        it.quantity = max(1, it.quantity)
        it.tags = Self.cleanTags(it.tags)
        it.values = it.values.filter { !$0.value.isEmpty }
        if it.title.isEmpty, let s = series(it.seriesID) { it.title = Volumes.title(s.name, it.volume) }
        it.updatedAt = now
        if let i = items.firstIndex(where: { $0.id == it.id }) {
            if !items[i].code.isEmpty { it.code = items[i].code }
            it.createdAt = items[i].createdAt
            if it.categoryID != items[i].categoryID { carryValues(of: &it, from: items[i].categoryID) }
            if it.code.isEmpty, it.status == .owned { it.code = takeCode(categoryID: it.categoryID, subcategoryID: it.subcategoryID) }
            items[i] = it
        } else {
            if it.code.isEmpty, it.status == .owned { it.code = takeCode(categoryID: it.categoryID, subcategoryID: it.subcategoryID) }
            items.append(it)
        }
        return it
    }

    public static func cleanTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert(Search.normalize($0)).inserted }
    }

    public mutating func delete(items ids: Set<UUID>) {
        registerCodes(items.filter { ids.contains($0.id) }.map(\.code))
        items.removeAll { ids.contains($0.id) }
    }

    /// Copy without code, loans and photos' ownership (files are shared).
    public func duplicated(_ item: Item, now: Date = Date()) -> Item {
        var c = item
        c.id = UUID()
        c.code = ""
        c.loans = []
        c.toVerify = nil
        c.createdAt = now
        c.updatedAt = now
        return c
    }

    /// New piece with the defaults of the category.
    public func newItem(categoryID: UUID, subcategoryID: UUID? = nil, status: ItemStatus = .owned) -> Item {
        var it = Item(categoryID: categoryID, subcategoryID: subcategoryID, status: status)
        applyDefaults(&it)
        return it
    }

    /// Fills the empty fields that have a default.
    public func applyDefaults(_ it: inout Item) {
        for f in category(it.categoryID)?.activeFields(for: it.subcategoryID) ?? [] {
            if it.values[f.id] == nil, let d = f.defaultValue { it.values[f.id] = d }
        }
    }

    public func missingRequired(_ it: Item) -> [FieldDefinition] {
        (category(it.categoryID)?.activeFields(for: it.subcategoryID) ?? []).filter { $0.required && (it.values[$0.id]?.isEmpty ?? true) }
    }

    /// Wish → collection: gets its code now.
    @discardableResult
    public mutating func markBought(_ id: UUID, price: Double?, date: Date?, location: String, now: Date = Date()) -> Item? {
        guard var it = item(id) else { return nil }
        it.status = .owned
        if let price { it.purchasePrice = price }
        it.purchaseDate = date
        if !location.isEmpty { it.location = location }
        return save(it, now: now)
    }

    /// Values of fields that are archived or out of scope for this piece.
    public func hiddenValues(_ it: Item) -> [(field: FieldDefinition, value: FieldValue)] {
        guard let c = category(it.categoryID) else { return [] }
        let shown = Set(c.activeFields(for: it.subcategoryID).map(\.id))
        return c.fields.filter { !shown.contains($0.id) }.compactMap { f in it.values[f.id].map { (f, $0) } }
    }

    /// Moving a piece to another category: values go to the field with the
    /// same name and kind; the others keep an archived copy of their field.
    mutating func carryValues(of it: inout Item, from oldID: UUID) {
        guard let old = category(oldID), let ci = categories.firstIndex(where: { $0.id == it.categoryID }) else { return }
        if categories[ci].subcategory(it.subcategoryID) == nil { it.subcategoryID = nil }
        for (fid, v) in it.values {
            guard categories[ci].field(fid) == nil, let f = old.field(fid) else { continue }
            if !f.archived, let t = categories[ci].field(named: f.name, subcategoryID: it.subcategoryID), let nv = t.parse(f.plain(v)) {
                it.values[fid] = nil
                if it.values[t.id] == nil { it.values[t.id] = nv }
            } else {
                var copy = f
                copy.archived = true
                copy.subcategoryID = nil
                categories[ci].fields.append(copy)
            }
        }
        if let s = series(it.seriesID), s.categoryID != it.categoryID {
            it.seriesID = findOrCreateSeries(s.name, categoryID: it.categoryID, subcategoryID: it.subcategoryID, total: s.total)
        }
    }

    // MARK: Categories

    public func hasData(_ fieldID: UUID) -> Bool { items.contains { !($0.values[fieldID]?.isEmpty ?? true) } }

    public func problems(_ c: Category) -> [String] {
        var out: [String] = []
        if c.name.trimmingCharacters(in: .whitespaces).isEmpty { out.append("Manca il nome della categoria.") }
        if c.code.count < 2 { out.append("La sigla deve avere da 2 a 5 lettere o numeri.") }
        if categories.contains(where: { $0.id != c.id && $0.code == c.code }) { out.append("La sigla \(c.code) è già usata da un'altra categoria.") }
        if categories.contains(where: { $0.id != c.id && Search.key($0.name) == Search.key(c.name) }) { out.append("Esiste già una categoria «\(c.name)».") }
        var codes = Set<String>(), names = Set<String>()
        for s in c.subcategories {
            if s.name.trimmingCharacters(in: .whitespaces).isEmpty { out.append("Una sottocategoria non ha il nome.") }
            if s.code.count < 2 { out.append("La sigla di «\(s.name)» deve avere da 2 a 5 lettere o numeri.") }
            if !codes.insert(s.code).inserted { out.append("La sigla \(s.code) è ripetuta tra le sottocategorie.") }
            if !names.insert(Search.key(s.name)).inserted { out.append("La sottocategoria «\(s.name)» è ripetuta.") }
        }
        var fields = Set<String>()
        for f in c.activeFields {
            if f.name.trimmingCharacters(in: .whitespaces).isEmpty { out.append("Un campo non ha il nome.") }
            if !fields.insert(Search.key(f.name) + (f.subcategoryID?.uuidString ?? "")).inserted { out.append("Il campo «\(f.name)» è ripetuto.") }
            if f.kind == .list, f.options.isEmpty { out.append("La lista «\(f.name)» non ha valori.") }
        }
        return out
    }

    /// Saves a category without losing data: a removed field with data is
    /// archived, a field whose kind changes is archived and replaced by a new
    /// one (values converted when possible), renamed list values are renamed
    /// in the pieces.
    @discardableResult
    public mutating func save(category new: Category) -> [FieldChange] {
        guard let ci = categories.firstIndex(where: { $0.id == new.id }) else {
            categories.append(new)
            return []
        }
        let old = categories[ci]
        var out = new
        var changes: [FieldChange] = []

        // Subcategories removed: pieces and series stay, without subcategory.
        let subs = Set(new.subcategories.map(\.id))
        let gone = Set(old.subcategories.map(\.id)).subtracting(subs)
        if !gone.isEmpty {
            for i in items.indices where items[i].categoryID == new.id {
                if let s = items[i].subcategoryID, gone.contains(s) { items[i].subcategoryID = nil }
            }
            for i in series.indices { if let s = series[i].subcategoryID, gone.contains(s) { series[i].subcategoryID = nil } }
        }

        for f in old.fields {
            guard let ni = out.fields.firstIndex(where: { $0.id == f.id }) else {
                // Removed.
                if hasData(f.id) {
                    var a = f
                    a.archived = true
                    if let s = a.subcategoryID, gone.contains(s) { a.subcategoryID = nil }
                    out.fields.append(a)
                    if !f.archived { changes.append(.archived(f.name)) }
                }
                continue
            }
            var n = out.fields[ni]
            if let s = n.subcategoryID, gone.contains(s) {
                n.subcategoryID = nil
                n.archived = true
                out.fields[ni] = n
            }
            if n.kind != f.kind {
                guard hasData(f.id) else { continue }
                var a = f
                a.archived = true
                n.id = UUID()
                out.fields[ni] = n
                out.fields.append(a)
                var kept = 0
                for i in items.indices {
                    if let v = items[i].values[f.id], let c = n.parse(f.plain(v)) {
                        items[i].values[n.id] = c
                        kept += 1
                    }
                }
                changes.append(.converted(f.name, kept: kept))
            } else if n.kind == .list {
                var renamed: [String: String] = [:]
                for o in f.options { if let r = n.options.first(where: { $0.id == o.id }), r.name != o.name { renamed[o.name] = r.name } }
                guard !renamed.isEmpty else { continue }
                for i in items.indices {
                    if case .text(let s)? = items[i].values[f.id], let r = renamed[s] { items[i].values[f.id] = .text(r) }
                }
                if case .text(let s)? = n.defaultValue, let r = renamed[s] { out.fields[ni].defaultValue = .text(r) }
            }
        }
        categories[ci] = out
        return changes
    }

    /// Copy to start a new category from: fields, subcategories and
    /// functions, no pieces and no archived fields.
    public func duplicated(category c: Category) -> Category {
        var n = c
        n.id = UUID()
        n.name = "\(c.name) copia"
        var k = 2
        while categories.contains(where: { Search.key($0.name) == Search.key(n.name) }) { n.name = "\(c.name) copia \(k)"; k += 1 }
        n.code = CodeRules.suggest(for: c.code, taken: Set(categories.map(\.code)))
        var map: [UUID: UUID] = [:]
        n.subcategories = c.subcategories.map { s in
            let id = UUID()
            map[s.id] = id
            return Subcategory(id: id, name: s.name, code: s.code, sources: s.sources)
        }
        n.fields = c.activeFields.map { f in
            var f = f
            f.id = UUID()
            f.subcategoryID = f.subcategoryID.flatMap { map[$0] }
            f.options = f.options.map { ListOption(name: $0.name) }
            return f
        }
        return n
    }

    /// Deletes a category; its pieces go to `target`, or are deleted when nil.
    public mutating func delete(category id: UUID, movingItemsTo target: UUID?) {
        registerCodes(items.filter { $0.categoryID == id }.map(\.code))
        if let target, target != id, category(target) != nil {
            for i in items.indices where items[i].categoryID == id {
                var it = items[i]
                it.categoryID = target
                carryValues(of: &it, from: id)
                items[i] = it
            }
        } else {
            items.removeAll { $0.categoryID == id }
        }
        series.removeAll { $0.categoryID == id }
        categories.removeAll { $0.id == id }
    }

    public mutating func save(conditions new: [ListOption]) {
        for o in settings.conditions {
            guard let n = new.first(where: { $0.id == o.id }), n.name != o.name else { continue }
            for i in items.indices where items[i].condition == o.name { items[i].condition = n.name }
        }
        settings.conditions = new
    }

    /// Starting categories the user no longer has.
    public var missingPresets: [Category] {
        Presets.categories.filter { p in !categories.contains { $0.id == p.id || $0.code == p.code || Search.key($0.name) == Search.key(p.name) } }
    }

    // MARK: Series

    public func findSeries(_ name: String, categoryID: UUID, subcategoryID: UUID?) -> Series? {
        let q = Search.key(name)
        guard !q.isEmpty else { return nil }
        let c = series.filter { $0.categoryID == categoryID && Search.key($0.name) == q }
        return c.first { $0.subcategoryID == subcategoryID } ?? c.first { $0.subcategoryID == nil || subcategoryID == nil }
    }

    @discardableResult
    public mutating func findOrCreateSeries(_ name: String, categoryID: UUID, subcategoryID: UUID?, total: Int? = nil) -> UUID? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        if let s = findSeries(n, categoryID: categoryID, subcategoryID: subcategoryID) {
            if s.total == nil, let total, let i = series.firstIndex(where: { $0.id == s.id }) { series[i].total = total }
            return s.id
        }
        let s = Series(name: n, categoryID: categoryID, subcategoryID: subcategoryID, total: total)
        series.append(s)
        return s.id
    }

    /// Removes a series; its pieces stay, without series.
    public mutating func delete(series id: UUID) {
        for i in items.indices where items[i].seriesID == id { items[i].seriesID = nil }
        series.removeAll { $0.id == id }
    }

    /// "Volumes 1 to 20" in one go: one piece per volume from the template.
    /// Volumes already owned are skipped; wished ones become owned.
    @discardableResult
    public mutating func addVolumes(_ volumes: [Int], template: Item, skipOwned: Bool = true, now: Date = Date()) -> (added: [Item], skipped: [Int]) {
        guard let sid = template.seriesID, let s = series(sid) else { return ([], volumes) }
        var added: [Item] = [], skipped: [Int] = []
        for v in volumes {
            let same = items.filter { $0.seriesID == sid && $0.volume == v }
            if skipOwned, same.contains(where: { $0.status == .owned || template.status == .wish }) { skipped.append(v); continue }
            if template.status == .owned, let w = same.first(where: { $0.status == .wish }) {
                if let b = markBought(w.id, price: template.purchasePrice, date: template.purchaseDate, location: template.location, now: now) { added.append(b) }
                continue
            }
            var it = template
            it.id = UUID()
            it.code = ""
            it.volume = v
            it.title = Volumes.title(s.name, v)
            it.createdAt = now
            added.append(save(it, now: now))
        }
        return (added, skipped)
    }

    // MARK: Loans

    public mutating func lend(_ id: UUID, _ loan: Loan) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        if let l = items[i].loans.firstIndex(where: { $0.id == loan.id }) { items[i].loans[l] = loan } else { items[i].loans.append(loan) }
        items[i].updatedAt = Date()
    }

    public mutating func returnLoan(_ id: UUID, on date: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        for l in items[i].loans.indices where items[i].loans[l].isOpen { items[i].loans[l].returnedAt = date }
        items[i].updatedAt = Date()
    }
}

// MARK: - Volumes

public enum Volumes {
    public static func title(_ series: String, _ volume: Int?) -> String { volume.map { "\(series) \($0)" } ?? series }

    /// "1-20", "1 a 20", "da 1 a 20", "1-5, 8, 10-12" → sorted, no repeats, max 2000.
    public static func parse(_ raw: String) -> [Int] {
        var s = raw.lowercased().replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
        for w in ["volumi", "volume", "vol.", "vol", "numeri", "numero", "n.", "da ", "dal ", "#"] { s = s.replacingOccurrences(of: w, with: " ") }
        s = s.replacingOccurrences(of: " al ", with: "-").replacingOccurrences(of: " a ", with: "-").replacingOccurrences(of: " e ", with: ",")
        var out = Set<Int>()
        for part in s.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" }) {
            let b = part.split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            if b.count == 1 {
                // "1 3 5"
                for n in part.split(separator: " ").compactMap({ Int($0) }) where n >= 0 { out.insert(n) }
            } else if b.count == 2, let x = b[0], let y = b[1], abs(y - x) < 2000 {
                for n in min(x, y)...max(x, y) { out.insert(n) }
            }
        }
        return Array(out.sorted().prefix(2000))
    }

    /// [1,2,3,5] → "1-3, 5"
    public static func compact(_ v: [Int]) -> String {
        var out: [String] = []
        var i = 0
        while i < v.count {
            var j = i
            while j + 1 < v.count, v[j + 1] == v[j] + 1 { j += 1 }
            out.append(i == j ? "\(v[i])" : j == i + 1 ? "\(v[i]), \(v[j])" : "\(v[i])-\(v[j])")
            i = j + 1
        }
        return out.joined(separator: ", ")
    }

    /// Splits "One Piece 71" / "One Piece vol. 71" / "One Piece n° 71".
    public static func split(_ title: String) -> (name: String, volume: Int)? {
        let words = title.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)
        guard words.count > 1, let last = words.last, let n = Int(last.filter { $0 != "#" && $0 != "." }), n >= 0, n < 5000 else { return nil }
        var name = Array(words.dropLast())
        if let w = name.last, ["vol", "vol.", "volume", "n", "n.", "n°", "nr", "nr.", "numero", "#"].contains(w.lowercased()) { name.removeLast() }
        let s = name.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,-:"))
        return s.isEmpty ? nil : (s, n)
    }
}

public struct SeriesProgress: Equatable, Sendable {
    public struct Cell: Equatable, Identifiable, Sendable {
        public enum State: Equatable, Sendable { case owned, wished, missing }
        public var volume: Int
        public var state: State
        public var itemIDs: [UUID]
        public var id: Int { volume }
    }

    public var cells: [Cell]
    /// Pieces of the series without a volume number.
    public var unnumbered: [UUID]
    public var total: Int?
    public var owned: Int { cells.filter { $0.state == .owned }.count }
    public var missing: [Int] { cells.filter { $0.state != .owned }.map(\.volume) }
    /// Known total and no holes.
    public var isComplete: Bool { total != nil && !cells.isEmpty && missing.isEmpty }
    public var fraction: Double {
        let n = max(total ?? 0, cells.count)
        return n == 0 ? 0 : min(1, Double(owned) / Double(n))
    }

    /// Grid from 1 (0 if there is a volume 0) to the total or the last known volume.
    public init(series: Series, items: [Item]) {
        let mine = items.filter { $0.seriesID == series.id }
        total = series.total
        unnumbered = mine.filter { $0.volume == nil }.map(\.id)
        let byVolume = Dictionary(grouping: mine.filter { $0.volume != nil }, by: { $0.volume! })
        let last = min(5000, max(series.total ?? 0, byVolume.keys.max() ?? 0))
        let first = min(1, byVolume.keys.min() ?? 1)
        cells = last < first ? [] : (first...last).map { v in
            let g = byVolume[v] ?? []
            let state: Cell.State = g.contains { $0.status == .owned } ? .owned : g.isEmpty ? .missing : .wished
            return Cell(volume: v, state: state, itemIDs: g.map(\.id))
        }
    }
}

// MARK: - Barcodes and duplicates

public enum Barcode {
    /// Digits only for product codes; UPC-A → EAN-13, ISBN-10 → ISBN-13.
    public static func normalize(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = t.uppercased().filter { $0.isNumber || $0 == "X" }
        guard t.allSatisfy({ $0.isNumber || $0 == "-" || $0 == " " || $0 == "X" || $0 == "x" }) else { return t }
        if c.count == 12, !c.contains("X") { return "0" + c }
        if c.count == 10, c.dropLast().allSatisfy(\.isNumber), isbn10Valid(c) { return isbn13(fromISBN10: c) }
        return c
    }

    static func isbn10Valid(_ c: String) -> Bool {
        var sum = 0
        for (i, ch) in c.enumerated() {
            let v = ch == "X" ? 10 : ch.wholeNumberValue ?? 0
            sum += (10 - i) * v
        }
        return sum % 11 == 0
    }

    static func isbn13(fromISBN10 c: String) -> String {
        let body = "978" + c.dropLast()
        return body + String(checkDigit(body))
    }

    /// EAN check digit of the first digits.
    static func checkDigit(_ body: String) -> Int {
        var sum = 0
        for (i, ch) in body.reversed().enumerated() { sum += (ch.wholeNumberValue ?? 0) * (i % 2 == 0 ? 3 : 1) }
        return (10 - sum % 10) % 10
    }

    public static func isValidEAN(_ s: String) -> Bool {
        guard s.count == 13 || s.count == 8, s.allSatisfy(\.isNumber), let last = s.last?.wholeNumberValue else { return false }
        return checkDigit(String(s.dropLast())) == last
    }

    /// 8-digit UPC-E as read by the camera → UPC-A.
    public static func expandUPCE(_ s: String) -> String {
        let d = Array(s)
        guard d.count == 8, d.allSatisfy(\.isNumber) else { return s }
        let m = d[1...6].map { String($0) }
        let body: String
        switch m[5] {
        case "0", "1", "2": body = m[0] + m[1] + m[5] + "0000" + m[2] + m[3] + m[4]
        case "3": body = m[0] + m[1] + m[2] + "00000" + m[3] + m[4]
        case "4": body = m[0] + m[1] + m[2] + m[3] + "00000" + m[4]
        default: body = m[0] + m[1] + m[2] + m[3] + m[4] + "0000" + m[5]
        }
        return String(d[0]) + body + String(d[7])
    }

    public static func isISBN(_ s: String) -> Bool { s.count == 13 && (s.hasPrefix("978") || s.hasPrefix("979")) }

    /// Newsstand magazines (ISSN): the same code on every issue of the
    /// title, so it identifies the series and not the piece.
    public static func isPeriodical(_ s: String) -> Bool { s.count == 13 && s.hasPrefix("977") }
}

public enum Duplicates {
    /// Pieces that are the same thing as the candidate, best match first.
    /// Works offline on the local data.
    public static func find(_ c: Item, in data: CollectionData) -> [Item] { find(c, among: data.items, in: data) }

    static func find(_ c: Item, among items: [Item], in data: CollectionData) -> [Item] {
        let code = Barcode.normalize(c.barcode)
        let titleKey = Search.key(c.title)
        let identity = data.category(c.categoryID)?.activeFields.filter(\.identity) ?? []
        var strong: [Item] = [], weak: [Item] = []
        for it in items where it.id != c.id {
            if !code.isEmpty, !Barcode.isPeriodical(code), it.barcode == code { strong.append(it); continue }
            guard it.categoryID == c.categoryID else { continue }
            // Two different unique codes: different editions.
            if !code.isEmpty, !it.barcode.isEmpty, it.barcode != code, !Barcode.isPeriodical(code) { continue }
            if let a = c.subcategoryID, let b = it.subcategoryID, a != b { continue }
            if identity.contains(where: { f in
                guard let a = c.values[f.id], let b = it.values[f.id], !a.isEmpty, !b.isEmpty else { return false }
                return !same(a, b)
            }) { continue }
            if let s = c.seriesID, let v = c.volume, let sv = it.volume, it.seriesID != nil {
                if s == it.seriesID, v == sv { strong.append(it) }
                continue
            }
            if !titleKey.isEmpty, Search.key(it.title) == titleKey { weak.append(it) }
        }
        return strong + weak
    }

    static func same(_ a: FieldValue, _ b: FieldValue) -> Bool {
        if case .text(let x) = a, case .text(let y) = b {
            // "004/102" = "4/102" = "4"
            func n(_ s: String) -> String {
                let head = s.split(separator: "/").first.map(String.init) ?? s
                let k = Search.key(head)
                return k.allSatisfy(\.isNumber) ? String(Int(k) ?? 0) : k
            }
            return Search.key(x) == Search.key(y) || n(x) == n(y)
        }
        return a == b
    }

    /// Scanner check: owned/wished pieces with that barcode.
    public static func find(barcode raw: String, in data: CollectionData) -> [Item] {
        let code = Barcode.normalize(raw)
        return code.isEmpty ? [] : data.items.filter { $0.barcode == code }
    }
}
