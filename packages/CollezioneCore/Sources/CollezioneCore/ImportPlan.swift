import Foundation

public enum ImportMode: String, CaseIterable, Sendable {
    case add, replace
    public var title: String { self == .add ? "In aggiunta" : "Totale" }
}

/// A name in the JSON the collection does not have: the app asks whether to
/// create it or to match it with an existing one.
public struct UnknownName: Equatable, Identifiable, Sendable {
    public enum Kind: Int, Sendable { case category, subcategory, field, option, condition }
    public struct Choice: Equatable, Identifiable, Sendable {
        public var id: UUID
        public var name: String
    }

    public var id: String
    public var kind: Kind
    public var name: String
    /// "Giochi", "Giochi › Regione".
    public var context: String
    public var count: Int
    public var choices: [Choice]
    /// Most similar existing one, if it is really similar.
    public var suggestion: Choice?

    public var question: String {
        switch kind {
        case .category: return "Categoria «\(name)»"
        case .subcategory: return "Sottocategoria «\(name)»"
        case .field: return "Campo «\(name)»"
        case .option: return "Valore «\(name)»"
        case .condition: return "Condizione «\(name)»"
        }
    }
}

public enum NameResolution: Equatable, Sendable {
    case create
    case match(UUID)
    case ignore
}

public struct EvaluatedRow: Equatable, Identifiable, Sendable {
    public enum State: Equatable, Sendable {
        case new
        /// The piece is already there (or in a previous row of the same file).
        case duplicate(of: UUID, sameFile: Bool, action: DuplicateAction)
        case pending
        case error(String)
        case excluded
    }

    public var id: UUID
    public var number: Int
    public var state: State
    public var item: Item?
    public var seriesName: String
    public var warnings: [String]
    public var toVerify: String?

    public var isError: Bool { if case .error = state { return true }; return false }
    public var isDuplicate: Bool { if case .duplicate = state { return true }; return false }
}

/// Everything needed to undo an import, saved next to the data.
public struct ImportRecord: Codable, Equatable, Sendable {
    public var date: Date
    public var replaced: Bool
    public var before: CollectionData
    public var added: [UUID]
    public var updated: [UUID]
    public var categoriesAfter: [Category]
    public var conditionsAfter: [ListOption]

    /// Data without the import. Pieces inserted later stay; code numbers
    /// already given are not reused.
    public func undone(_ current: CollectionData) -> CollectionData {
        let addedSet = Set(added), previous = Dictionary(before.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let later = current.items.filter { !addedSet.contains($0.id) && previous[$0.id] == nil }
        var out = current
        if replaced {
            out.items = before.items + later
            out.categories = before.categories
            out.series = before.series
            out.settings.conditions = before.settings.conditions
        } else {
            let updatedSet = Set(updated)
            out.items = current.items.compactMap { it in
                if addedSet.contains(it.id) { return nil }
                return updatedSet.contains(it.id) ? previous[it.id] ?? it : it
            }
            // Categories go back only if not touched after the import.
            out.categories = current.categories.map { c in
                categoriesAfter.contains(c) ? before.categories.first { $0.id == c.id } ?? c : c
            }
            if current.settings.conditions == conditionsAfter { out.settings.conditions = before.settings.conditions }
        }
        // What was created by the import goes away unless later pieces use it.
        let usedCategories = Set(out.items.map(\.categoryID)), usedSeries = Set(out.items.compactMap(\.seriesID))
        let oldCategories = Set(before.categories.map(\.id)), oldSeries = Set(before.series.map(\.id)), after = Set(categoriesAfter.map(\.id))
        for c in current.categories where usedCategories.contains(c.id) && !out.categories.contains(where: { $0.id == c.id }) { out.categories.append(c) }
        for s in current.series where usedSeries.contains(s.id) && !out.series.contains(where: { $0.id == s.id }) { out.series.append(s) }
        out.categories.removeAll { !oldCategories.contains($0.id) && after.contains($0.id) && !usedCategories.contains($0.id) }
        out.series.removeAll { !oldSeries.contains($0.id) && !usedSeries.contains($0.id) }
        out.counters.merge(before.counters) { max($0, $1) }
        out.registerCodes(current.items.map(\.code))
        out.revision = current.revision + 1
        return out
    }
}

public struct ImportResult: Equatable, Sendable {
    public var data: CollectionData
    public var rows: [EvaluatedRow]
    public var unknown: [UnknownName]
    public var added: [UUID]
    public var updated: [UUID]

    public var newCount: Int { rows.filter { $0.state == .new }.count }
    public var duplicateCount: Int { rows.filter(\.isDuplicate).count }
    public var errorCount: Int { rows.filter(\.isError).count }
    public var pendingCount: Int { rows.filter { $0.state == .pending }.count }
    public var verifyCount: Int { rows.filter { $0.toVerify != nil && $0.state != .excluded }.count }
    /// To check first, then errors, then the rest in the order of the file.
    public var sortedRows: [EvaluatedRow] {
        func rank(_ r: EvaluatedRow) -> Int { r.state == .excluded ? 4 : r.toVerify != nil ? 0 : r.isError ? 1 : r.isDuplicate ? 2 : 3 }
        return rows.sorted { (rank($0), $0.number) < (rank($1), $1.number) }
    }
}

/// An import being prepared. `evaluate` runs the whole import on a copy:
/// the preview shows its outcome, and nothing is written until the app
/// takes `result.data` after the confirmation.
public struct ImportPlan: Sendable {
    public var draft: ImportDraft
    public var mode: ImportMode
    public var resolutions: [String: NameResolution] = [:]
    /// Choice for all the duplicates; nil = skip the pieces already there,
    /// sum the equal rows of the same file.
    public var defaultAction: DuplicateAction?
    private let session = UUID().uuidString

    public init(draft: ImportDraft, mode: ImportMode = .add) {
        self.draft = draft
        self.mode = mode
    }

    public func evaluate(on base: CollectionData, now: Date = Date()) -> ImportResult {
        var run = Run(plan: self, base: base, now: now, session: session)
        return run.go()
    }

    public static func record(_ r: ImportResult, mode: ImportMode, before: CollectionData, now: Date = Date()) -> ImportRecord {
        ImportRecord(date: now, replaced: mode == .replace, before: before, added: r.added, updated: r.updated,
                     categoriesAfter: r.data.categories, conditionsAfter: r.data.settings.conditions)
    }

    // MARK: - Execution

    private struct Run {
        let plan: ImportPlan
        let base: CollectionData
        let now: Date
        let session: String
        var d: CollectionData
        var unknown: [String: UnknownName] = [:]
        var unknownOrder: [String] = []
        var createdCategories = Set<UUID>()
        var added: [UUID] = []
        var updated: [UUID] = []
        var index = Index()

        init(plan: ImportPlan, base: CollectionData, now: Date, session: String) {
            self.plan = plan; self.base = base; self.now = now; self.session = session
            d = base
        }

        /// Candidates for the duplicate check, without scanning everything per row.
        struct Index {
            var barcode: [String: [UUID]] = [:]
            var volume: [String: [UUID]] = [:]
            var title: [String: [UUID]] = [:]
            var positions: [UUID: Int] = [:]

            mutating func add(_ it: Item, at i: Int) {
                positions[it.id] = i
                if !it.barcode.isEmpty { barcode[it.barcode, default: []].append(it.id) }
                if let s = it.seriesID, let v = it.volume { volume["\(s)|\(v)", default: []].append(it.id) }
                title["\(it.categoryID)|\(Search.key(it.title))", default: []].append(it.id)
            }

            func candidates(_ it: Item) -> [UUID] {
                var out = it.barcode.isEmpty ? [] : barcode[Barcode.normalize(it.barcode)] ?? []
                if let s = it.seriesID, let v = it.volume { out += volume["\(s)|\(v)"] ?? [] }
                out += title["\(it.categoryID)|\(Search.key(it.title))"] ?? []
                var seen = Set<UUID>()
                return out.filter { seen.insert($0).inserted }
            }
        }

        mutating func go() -> ImportResult {
            let export = plan.draft.export
            if plan.mode == .replace, let export { return replaceAll(export) }
            // Codes given so far are never reused, even after a total import.
            d.registerCodes(base.items.map(\.code))
            if plan.mode == .replace {
                d.items = []
                d.series = []
            }
            if let export { d.counters.merge(export.data.counters) { max($0, $1) } }
            for (i, it) in d.items.enumerated() { index.add(it, at: i) }
            let existing = Set(d.items.map(\.id))
            let rows = plan.draft.rows.map { row($0, existing: existing) }
            if plan.mode == .replace { updated = [] }
            d.revision = base.revision + 1
            return ImportResult(data: d, rows: rows, unknown: unknownOrder.compactMap { unknown[$0] }, added: added, updated: updated)
        }

        /// Restore of an export: everything as it was, codes included.
        private mutating func replaceAll(_ file: BackupFile) -> ImportResult {
            var out = base.replaced(by: file.data)
            out.items = []
            var rows: [EvaluatedRow] = []
            for r in plan.draft.rows {
                guard var it = r.override ?? r.raw.base else { continue }
                if let b = r.raw.base { it.id = b.id; it.code = b.code; it.createdAt = b.createdAt } // corrected rows keep their code
                if let s = r.overrideSeries { it.seriesID = out.findOrCreateSeries(s, categoryID: it.categoryID, subcategoryID: it.subcategoryID) }
                var e = EvaluatedRow(id: r.id, number: r.number, state: .excluded, item: it, seriesName: out.series(it.seriesID)?.name ?? "", warnings: [], toVerify: it.toVerify)
                if r.included {
                    e.state = .new
                    if it.code.isEmpty, it.status == .owned { it.code = out.takeCode(categoryID: it.categoryID, subcategoryID: it.subcategoryID) }
                    out.items.append(it)
                    added.append(it.id)
                }
                rows.append(e)
            }
            return ImportResult(data: out, rows: rows, unknown: [], added: added, updated: [])
        }

        // MARK: One row

        private mutating func row(_ r: ImportRow, existing: Set<UUID>) -> EvaluatedRow {
            var e = EvaluatedRow(id: r.id, number: r.number, state: .excluded, item: nil, seriesName: r.overrideSeries ?? r.raw.series, warnings: [], toVerify: r.override.map(\.toVerify) ?? r.raw.toVerify)
            if let b = r.broken, r.override == nil {
                e.state = r.included ? .error("Riga non leggibile: \(b)") : .excluded
                return e
            }
            guard r.included || r.override == nil else { e.item = r.override; return e }
            if !r.included { return e }

            var pending = false
            var it = resolve(r, &e.warnings, &pending)
            if let o = r.override {
                it = o
                it?.id = r.id
                if d.category(o.categoryID) == nil { it = nil }
                pending = false
                if it != nil { it!.seriesID = seriesID(r.overrideSeries ?? "", o.categoryID, o.subcategoryID, nil) }
            }
            if pending { e.state = .pending; e.item = it; return e }
            guard var item = it else {
                e.state = .error(r.raw.category.isEmpty ? "Manca la categoria." : "Categoria «\(r.raw.category)» ignorata.")
                return e
            }
            if item.title.trimmingCharacters(in: .whitespaces).isEmpty { item.title = d.series(item.seriesID).map { Volumes.title($0.name, item.volume) } ?? "" }
            if let crop = r.crop, !item.photos.contains(crop) { item.photos.append(crop) }
            e.item = item
            if item.title.isEmpty, item.barcode.isEmpty {
                e.state = .error("Manca il titolo.")
                return e
            }
            for f in d.missingRequired(item) { e.warnings.append("Manca «\(f.name)», che è obbligatorio.") }

            // Already there?
            var match: Item?
            if let b = r.raw.base { match = d.items.first { $0.id == b.id || (!b.code.isEmpty && $0.code == b.code && Search.key($0.title) == Search.key(b.title)) } }
            if match == nil {
                let near = index.candidates(item).compactMap { index.positions[$0].map { d.items[$0] } }
                match = Duplicates.find(item, among: near, in: d).first
            }
            if let m = match {
                let sameFile = !existing.contains(m.id)
                let becomesOwned = m.status == .wish && item.status == .owned
                let action = r.action ?? plan.defaultAction ?? (becomesOwned ? .update : sameFile ? .sum : .skip)
                e.state = .duplicate(of: m.id, sameFile: sameFile, action: action)
                if becomesOwned, action == .update { e.warnings.append("Era nei desideri: passa in collezione.") }
                switch action {
                case .skip: return e
                case .photo:
                    // The new cover goes first; everything else stays as it is.
                    let new = item.photos.filter { !m.photos.contains($0) }
                    if new.isEmpty { return e }
                    var p = m
                    p.photos = new + m.photos
                    change(p)
                case .update: change(merge(item, over: m, raw: r))
                case .sum:
                    var s = m
                    if s.status == .wish, item.status == .owned { s.status = .owned; s.quantity = item.quantity } else { s.quantity += item.quantity }
                    if s.toVerify == nil { s.toVerify = item.toVerify }
                    change(s)
                case .create: insert(&item, r, keepIdentity: false)
                }
                return e
            }
            insert(&item, r, keepIdentity: true)
            e.state = .new
            return e
        }

        private mutating func change(_ it: Item) {
            d.save(it, now: now)
            if !added.contains(it.id), !updated.contains(it.id) { updated.append(it.id) }
        }

        private mutating func insert(_ item: inout Item, _ r: ImportRow, keepIdentity: Bool) {
            item.id = r.id
            item.code = ""
            item.createdAt = now
            if let b = r.raw.base {
                if keepIdentity {
                    item.id = b.id
                    item.createdAt = b.createdAt
                    // An export keeps its codes, unless another piece has it.
                    if !b.code.isEmpty, !d.items.contains(where: { $0.code == b.code }) { item.code = b.code; d.registerCodes([b.code]) }
                }
            }
            let saved = d.save(item, now: now)
            added.append(saved.id)
            index.add(saved, at: d.items.count - 1)
        }

        /// "Aggiorna": what the file says wins, what it does not say stays.
        private func merge(_ n: Item, over old: Item, raw r: ImportRow) -> Item {
            var m = old
            if n.status == .owned { m.status = .owned }
            if !n.title.isEmpty { m.title = n.title }
            m.subcategoryID = n.categoryID == old.categoryID ? n.subcategoryID ?? old.subcategoryID : old.subcategoryID
            m.condition = n.condition ?? old.condition
            if r.raw.quantity != nil || r.override != nil { m.quantity = n.quantity }
            m.purchaseDate = n.purchaseDate ?? old.purchaseDate
            m.purchasePrice = n.purchasePrice ?? old.purchasePrice
            m.estimatedValue = n.estimatedValue ?? old.estimatedValue
            if !n.location.isEmpty { m.location = n.location }
            if !n.notes.isEmpty { m.notes = n.notes }
            m.tags = CollectionData.cleanTags(old.tags + n.tags)
            if !n.barcode.isEmpty { m.barcode = n.barcode }
            m.photos = old.photos + n.photos.filter { !old.photos.contains($0) }
            m.seriesID = n.seriesID ?? old.seriesID
            m.volume = n.volume ?? old.volume
            let written = Set(r.raw.fields.map { Search.key($0.name) })
            for (k, v) in n.values {
                // Defaults filled by the app do not overwrite.
                if old.values[k] == nil || r.override != nil || written.contains(Search.key(d.category(n.categoryID)?.field(k)?.name ?? "")) { m.values[k] = v }
            }
            m.toVerify = n.toVerify ?? old.toVerify
            m.warrantyUntil = n.warrantyUntil ?? old.warrantyUntil
            m.warrantyRemindDays = n.warrantyRemindDays ?? old.warrantyRemindDays
            for l in n.loans where !m.loans.contains(where: { $0.id == l.id }) { m.loans.append(l) }
            return m
        }

        // MARK: Names → ids

        private mutating func ask(_ kind: UnknownName.Kind, _ key: String, _ name: String, _ context: String, _ choices: [UnknownName.Choice]) {
            if unknown[key] == nil {
                let best = choices.map { ($0, Search.similarity(name, $0.name)) }.max { $0.1 < $1.1 }
                unknown[key] = UnknownName(id: key, kind: kind, name: name, context: context, count: 0, choices: choices, suggestion: best.flatMap { $0.1 >= 0.5 ? $0.0 : nil })
                unknownOrder.append(key)
            }
            unknown[key]!.count += 1
        }

        private func newID(_ key: String) -> UUID { StableID.uuid("import|\(session)|\(key)") }

        private mutating func seriesID(_ name: String, _ category: UUID, _ sub: UUID?, _ total: Int?) -> UUID? {
            let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !n.isEmpty else { return nil }
            if d.findSeries(n, categoryID: category, subcategoryID: sub) == nil {
                d.series.append(Series(id: newID("series|\(category)|\(sub?.uuidString ?? "")|\(Search.key(n))"), name: n, categoryID: category, subcategoryID: sub, total: total))
            }
            return d.findOrCreateSeries(n, categoryID: category, subcategoryID: sub, total: total)
        }

        private mutating func resolve(_ r: ImportRow, _ warnings: inout [String], _ pending: inout Bool) -> Item? {
            let raw = r.raw
            guard let ci = categoryIndex(raw, &pending) else { return nil }
            let cid = d.categories[ci].id
            let fresh = createdCategories.contains(cid)
            let template = plan.draft.export?.data.category(raw.base?.categoryID)
            var fields = raw.fields
            var subName = raw.subcategory
            // "console": "PlayStation 2" → the category's own word for subcategory.
            if subName.isEmpty, let i = fields.firstIndex(where: { Search.key($0.name) == Search.key(d.categories[ci].subcategoryLabel) }) { subName = fields.remove(at: i).value }
            let sid = subcategory(subName, ci, fresh, template, &pending)

            var it = Item(id: r.id, categoryID: cid, subcategoryID: sid, status: raw.wish == true ? .wish : .owned, title: raw.title)
            if let b = raw.base {
                it.photos = b.photos; it.loans = b.loans; it.purchaseDate = b.purchaseDate; it.purchasePrice = b.purchasePrice
                it.estimatedValue = b.estimatedValue; it.warrantyUntil = b.warrantyUntil; it.warrantyRemindDays = b.warrantyRemindDays; it.onlineRef = b.onlineRef
            }
            it.quantity = raw.quantity ?? 1
            it.location = raw.location
            it.notes = raw.notes
            it.tags = raw.tags
            it.barcode = Barcode.normalize(raw.barcode)
            it.toVerify = raw.toVerify
            it.condition = condition(raw.condition, &pending)
            if !raw.purchaseDate.isEmpty {
                it.purchaseDate = Fmt.parseDay(raw.purchaseDate)
                if it.purchaseDate == nil { warnings.append("Data di acquisto «\(raw.purchaseDate)» non valida, lasciata vuota.") }
            }
            func money(_ s: String, _ name: String) -> Double? {
                guard !s.isEmpty else { return nil }
                let v = Fmt.parseNumber(s)
                if v == nil { warnings.append("\(name) «\(s)» non valido, lasciato vuoto.") }
                return v
            }
            if let v = money(raw.purchasePrice, "Prezzo") { it.purchasePrice = v }
            if let v = money(raw.estimatedValue, "Valore") { it.estimatedValue = v }

            // Series and volume, when the category uses them; "Numero" too,
            // if that is how the category calls the volume.
            let ft = d.categories[ci].features
            var series = raw.series, volume = raw.volume
            if ft.series {
                for (label, isSeries) in [(ft.seriesLabel, true), (ft.volumeLabel, false)] {
                    guard d.categories[ci].field(named: label, subcategoryID: sid) == nil, let i = fields.firstIndex(where: { Search.key($0.name) == Search.key(label) }) else { continue }
                    let v = fields[i].value
                    if isSeries { if series.isEmpty { series = v }; fields.remove(at: i) } else if volume == nil, let n = Volumes.parse(v).first { volume = n; fields.remove(at: i) }
                }
                if series.isEmpty, volume != nil, !raw.title.isEmpty { series = Volumes.split(raw.title)?.name ?? raw.title }
                it.seriesID = seriesID(series, cid, sid, raw.seriesTotal)
                it.volume = volume
            } else {
                if !series.isEmpty { fields.append(RawField(name: "Serie", value: series)) }
                if let volume { fields.append(RawField(name: "Volume", value: String(volume))) }
            }

            for f in fields { value(f, ci, fresh, template, &it, &warnings, &pending) }

            // Archived or out-of-scope data of an export: kept, archived.
            if let b = raw.base, let t = template {
                let shown = Set(t.activeFields(for: b.subcategoryID).map(\.id))
                for f in t.fields where !shown.contains(f.id) {
                    guard let v = b.values[f.id] else { continue }
                    if d.categories[ci].field(f.id) == nil {
                        var a = f
                        a.archived = true
                        a.subcategoryID = nil
                        d.categories[ci].fields.append(a)
                    }
                    it.values[f.id] = v
                }
            } else { d.applyDefaults(&it) }
            return it
        }

        private mutating func categoryIndex(_ raw: RawPiece, _ pending: inout Bool) -> Int? {
            let name = raw.category.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else {
                // Only one category, or none written: the name decides nothing.
                return d.categories.count == 1 ? 0 : nil
            }
            let k = Search.key(name)
            if let i = d.categories.firstIndex(where: { Search.key($0.name) == k }) ?? d.categories.firstIndex(where: { Search.key($0.code) == k }) { return i }
            let key = "category|\(k)"
            ask(.category, key, name, "", d.categories.filter { !createdCategories.contains($0.id) }.map { .init(id: $0.id, name: $0.name) })
            switch plan.resolutions[key] {
            case .match(let id)?: return d.categories.firstIndex { $0.id == id }
            case .ignore?: return nil
            case nil:
                pending = true
                return nil
            case .create?:
                var c: Category
                if var t = plan.draft.export?.data.category(raw.base?.categoryID) {
                    // From an export: with all its configuration.
                    t.fields.removeAll(where: \.archived)
                    c = t
                } else {
                    let color = Palette.categoryColors[d.categories.count % Palette.categoryColors.count]
                    c = Category(name: name, code: "", color: color, features: CategoryFeatures(series: !raw.series.isEmpty || raw.volume != nil, barcode: true, loans: true, wishlist: true))
                }
                if d.category(c.id) != nil || plan.draft.export == nil { c.id = newID(key) }
                let taken = Set(d.categories.map(\.code))
                if c.code.isEmpty || taken.contains(c.code) { c.code = CodeRules.suggest(for: c.name, taken: taken) }
                d.categories.append(c)
                createdCategories.insert(c.id)
                return d.categories.count - 1
            }
        }

        private mutating func subcategory(_ raw: String, _ ci: Int, _ fresh: Bool, _ template: Category?, _ pending: inout Bool) -> UUID? {
            let name = raw.trimmingCharacters(in: .whitespaces), k = Search.key(name)
            guard !k.isEmpty else { return nil }
            let c = d.categories[ci]
            if let s = c.subcategories.first(where: { Search.key($0.name) == k }) ?? c.subcategories.first(where: { Search.key($0.code) == k }) { return s.id }
            let key = "sub|\(c.id)|\(k)"
            var choice = plan.resolutions[key]
            if fresh { choice = .create } else { ask(.subcategory, key, name, c.name, c.subcategories.map { .init(id: $0.id, name: $0.name) }) }
            switch choice {
            case .match(let id)?: return id
            case .ignore?: return nil
            case nil: pending = true; return nil
            case .create?:
                let codes = Set(c.subcategories.map(\.code))
                var s = template?.subcategories.first { Search.key($0.name) == k } ?? Subcategory(id: newID(key), name: name, code: "")
                if c.subcategory(s.id) != nil { s.id = newID(key) }
                if s.code.isEmpty || codes.contains(s.code) { s.code = CodeRules.suggest(for: name, taken: codes) }
                d.categories[ci].subcategories.append(s)
                return s.id
            }
        }

        private mutating func condition(_ raw: String, _ pending: inout Bool) -> String? {
            let k = Search.key(raw)
            guard !k.isEmpty else { return nil }
            if let o = d.settings.conditions.first(where: { Search.key($0.name) == k }) { return o.name }
            let key = "condition|\(k)"
            ask(.condition, key, raw, "", d.settings.conditions.map { .init(id: $0.id, name: $0.name) })
            switch plan.resolutions[key] {
            case .match(let id)?: return d.settings.conditions.first { $0.id == id }?.name
            case .ignore?: return nil
            case nil: pending = true; return nil
            case .create?:
                d.settings.conditions.append(ListOption(id: newID(key), name: raw))
                return raw
            }
        }

        private mutating func value(_ f: RawField, _ ci: Int, _ fresh: Bool, _ template: Category?, _ it: inout Item, _ warnings: inout [String], _ pending: inout Bool) {
            let c = d.categories[ci], k = Search.key(f.name)
            guard !k.isEmpty else { return }
            var def = c.field(named: f.name, subcategoryID: it.subcategoryID)
            if def == nil {
                let key = "field|\(c.id)|\(k)"
                var choice = plan.resolutions[key]
                if fresh { choice = .create } else {
                    ask(.field, key, f.name, c.name, c.activeFields(for: it.subcategoryID).map { .init(id: $0.id, name: $0.name) })
                }
                switch choice {
                case .match(let id)?: def = c.field(id)
                case .ignore?: return
                case nil: pending = true; return
                case .create?:
                    var n = template?.fields.first { !$0.archived && Search.key($0.name) == k } ?? FieldDefinition(id: newID(key), name: f.name.prefix(1).uppercased() + f.name.dropFirst().replacingOccurrences(of: "_", with: " "),
                                                                                                                  kind: ["si", "no"].contains(Search.key(f.value)) ? .bool : .text)
                    if c.field(n.id) != nil { n.id = newID(key) }
                    if let s = n.subcategoryID {
                        let name = template?.subcategory(s)?.name ?? ""
                        n.subcategoryID = c.subcategories.first { Search.key($0.name) == Search.key(name) }?.id
                    }
                    d.categories[ci].fields.append(n)
                    def = n
                }
            }
            guard let def, it.values[def.id] == nil else { return }
            if let v = def.parse(f.value) { it.values[def.id] = v; return }
            guard def.kind == .list else {
                warnings.append("«\(f.value)» non va bene per «\(def.name)» (\(def.kind.title.lowercased())), lasciato vuoto.")
                return
            }
            let key = "option|\(def.id)|\(Search.key(f.value))"
            ask(.option, key, f.value, "\(c.name) › \(def.name)", def.options.map { .init(id: $0.id, name: $0.name) })
            switch plan.resolutions[key] {
            case .match(let id)?: if let o = def.options.first(where: { $0.id == id }) { it.values[def.id] = .text(o.name) }
            case .ignore?: break
            case nil: pending = true
            case .create?:
                if let fi = d.categories[ci].fields.firstIndex(where: { $0.id == def.id }) {
                    d.categories[ci].fields[fi].options.append(ListOption(id: newID(key), name: f.value))
                    it.values[def.id] = .text(f.value)
                }
            }
        }
    }
}
