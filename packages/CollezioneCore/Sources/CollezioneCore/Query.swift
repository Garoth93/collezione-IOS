import Foundation

public enum FieldFilter: Codable, Equatable, Hashable, Sendable {
    case options(Set<String>)
    case bool(Bool)
    case range(min: Double?, max: Double?)
    case dates(from: Date?, to: Date?)
    case contains(String)

    public var isEmpty: Bool {
        switch self {
        case .options(let s): return s.isEmpty
        case .bool: return false
        case .range(let a, let b): return a == nil && b == nil
        case .dates(let a, let b): return a == nil && b == nil
        case .contains(let s): return s.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    func matches(_ v: FieldValue?) -> Bool {
        switch self {
        case .options(let s): return v?.text.map { s.contains($0) } ?? false
        case .bool(let b): return (v?.bool ?? false) == b
        case .range(let a, let b):
            guard let n = v?.number else { return false }
            return n >= (a ?? -.infinity) && n <= (b ?? .infinity)
        case .dates(let a, let b):
            guard let d = v?.date else { return false }
            return d >= (a ?? .distantPast) && d <= (b ?? .distantFuture)
        case .contains(let s): return v?.text.map { Search.matches(s, $0) } ?? false
        }
    }
}

/// All the conditions are combined (AND); inside one, any value (OR).
public struct ItemFilter: Equatable, Sendable {
    public var text = ""
    public var status: ItemStatus? = .owned
    public var categoryID: UUID?
    public var subcategoryIDs: Set<UUID> = []
    public var conditions: Set<String> = []
    public var tags: Set<String> = []
    public var locations: Set<String> = []
    public var fields: [UUID: FieldFilter] = [:]
    public var minValue: Double?
    public var maxValue: Double?
    public var onLoan = false
    public var multiple = false
    public var toVerify = false
    public var withoutPhoto = false

    public init() {}

    /// How many conditions are set, besides text, status and category.
    public var activeCount: Int {
        [!subcategoryIDs.isEmpty, !conditions.isEmpty, !tags.isEmpty, !locations.isEmpty, minValue != nil || maxValue != nil,
         onLoan, multiple, toVerify, withoutPhoto].filter { $0 }.count + fields.values.filter { !$0.isEmpty }.count
    }

    public mutating func reset() {
        var f = ItemFilter()
        f.text = text
        f.status = status
        f.categoryID = categoryID
        self = f
    }
}

public enum ItemSort: String, Codable, CaseIterable, Sendable {
    case added, title, code, purchaseDate, value, price, condition, location

    public var title: String {
        switch self {
        case .added: return "Ultimi inseriti"
        case .title: return "Titolo"
        case .code: return "Codice"
        case .purchaseDate: return "Data di acquisto"
        case .value: return "Valore stimato"
        case .price: return "Prezzo di acquisto"
        case .condition: return "Condizione"
        case .location: return "Posizione"
        }
    }
}

public enum Query {
    public static func searchText(_ it: Item, _ data: CollectionData, category c: Category?, series s: Series?) -> String {
        var parts = [it.title, it.code, it.barcode, it.location, it.notes, it.condition ?? "", c?.name ?? "", c?.subcategory(it.subcategoryID)?.name ?? "", s?.name ?? ""]
        parts += it.tags
        for f in c?.fields ?? [] { if let v = it.values[f.id] { parts.append(f.display(v)) } }
        return parts.joined(separator: " ")
    }

    public static func run(_ f: ItemFilter, sort: ItemSort = .added, ascending: Bool = false, in data: CollectionData) -> [Item] {
        let cats = Dictionary(data.categories.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let series = Dictionary(data.series.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let text = f.text.trimmingCharacters(in: .whitespaces)
        let active = f.fields.filter { !$0.value.isEmpty }
        let out = data.items.filter { it in
            if let s = f.status, it.status != s { return false }
            if let c = f.categoryID, it.categoryID != c { return false }
            if !f.subcategoryIDs.isEmpty, !(it.subcategoryID.map { f.subcategoryIDs.contains($0) } ?? false) { return false }
            if !f.conditions.isEmpty, !(it.condition.map { f.conditions.contains($0) } ?? false) { return false }
            if !f.tags.isEmpty, f.tags.isDisjoint(with: it.tags) { return false }
            if !f.locations.isEmpty, !f.locations.contains(it.location) { return false }
            if f.minValue != nil || f.maxValue != nil {
                guard let v = it.estimatedValue ?? it.purchasePrice, v >= (f.minValue ?? 0), v <= (f.maxValue ?? .infinity) else { return false }
            }
            if f.onLoan, it.openLoan == nil { return false }
            if f.multiple, it.quantity < 2 { return false }
            if f.toVerify, it.toVerify == nil { return false }
            if f.withoutPhoto, !it.photos.isEmpty { return false }
            for (id, ff) in active where !ff.matches(it.values[id]) { return false }
            if !text.isEmpty, !Search.matches(text, searchText(it, data, category: cats[it.categoryID], series: it.seriesID.flatMap { series[$0] })) { return false }
            return true
        }
        return sorted(out, by: sort, ascending: ascending, conditions: data.settings.conditions.map(\.name))
    }

    /// Pieces without the value go last in both directions.
    public static func sorted(_ items: [Item], by sort: ItemSort, ascending: Bool, conditions: [String] = []) -> [Item] {
        func title(_ a: Item, _ b: Item) -> Bool { a.title.localizedStandardCompare(b.title) == .orderedAscending }
        func by<T: Comparable>(_ key: (Item) -> T?) -> [Item] {
            items.map { ($0, key($0)) }.sorted { a, b in
                switch (a.1, b.1) {
                case let (x?, y?): return x == y ? title(a.0, b.0) : ascending ? x < y : x > y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return title(a.0, b.0)
                }
            }.map(\.0)
        }
        switch sort {
        case .added: return by { $0.createdAt }
        case .title: return items.sorted { ascending ? title($0, $1) : title($1, $0) }
        case .code: return by { $0.code.isEmpty ? nil : $0.code }
        case .purchaseDate: return by { $0.purchaseDate }
        case .value: return by { $0.estimatedValue }
        case .price: return by { $0.purchasePrice }
        case .condition: return by { it in it.condition.flatMap { conditions.firstIndex(of: $0) } }
        case .location: return by { $0.location.isEmpty ? nil : $0.location.lowercased() }
        }
    }
}

// MARK: - Statistics

public struct CategoryStats: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var color: String
    public var icon: String
    public var titles = 0
    public var pieces = 0
    public var spent = 0.0
    public var value = 0.0
    /// Spent and value of the pieces having both, the only fair comparison.
    public var comparedSpent = 0.0
    public var comparedValue = 0.0
}

public struct CollectionStats: Equatable, Sendable {
    public var categories: [CategoryStats] = []
    public var pieces = 0
    public var spent = 0.0
    public var value = 0.0
    public var comparedSpent = 0.0
    public var comparedValue = 0.0
    public var withoutValue = 0
    public var seriesTotal = 0
    public var seriesComplete = 0
    public var missingVolumes = 0
    public var onLoan = 0
    public var wished = 0

    public init(_ data: CollectionData) {
        var by: [UUID: CategoryStats] = [:]
        for c in data.categories { by[c.id] = CategoryStats(id: c.id, name: c.name, color: c.color, icon: c.icon) }
        for it in data.items {
            guard it.status == .owned else { wished += 1; continue }
            let q = Double(it.quantity)
            var s = by[it.categoryID] ?? CategoryStats(id: it.categoryID, name: "Altro", color: Palette.defaultAccent, icon: "shippingbox.fill")
            s.titles += 1
            s.pieces += it.quantity
            s.spent += (it.purchasePrice ?? 0) * q
            s.value += (it.estimatedValue ?? 0) * q
            if let p = it.purchasePrice, let v = it.estimatedValue { s.comparedSpent += p * q; s.comparedValue += v * q }
            by[it.categoryID] = s
            if it.estimatedValue == nil { withoutValue += 1 }
            if it.openLoan != nil { onLoan += 1 }
        }
        categories = by.values.filter { $0.pieces > 0 }.sorted { ($0.pieces, $1.name) > ($1.pieces, $0.name) }
        pieces = categories.reduce(0) { $0 + $1.pieces }
        spent = categories.reduce(0) { $0 + $1.spent }
        value = categories.reduce(0) { $0 + $1.value }
        comparedSpent = categories.reduce(0) { $0 + $1.comparedSpent }
        comparedValue = categories.reduce(0) { $0 + $1.comparedValue }
        let byStories = Dictionary(grouping: data.items.filter { $0.seriesID != nil }, by: { $0.seriesID! })
        for s in data.series {
            let p = SeriesProgress(series: s, items: byStories[s.id] ?? [])
            guard p.owned > 0 else { continue }
            seriesTotal += 1
            if p.isComplete { seriesComplete += 1 }
            missingVolumes += p.missing.count
        }
    }
}

// MARK: - Reminders

public struct ReminderPlan: Equatable, Sendable {
    public var id: String
    public var itemID: UUID
    public var title: String
    public var body: String
    public var date: Date

    /// Loans to ask back and warranties about to expire, soonest first.
    /// iOS keeps at most 64 pending notifications.
    public static func plans(_ data: CollectionData, now: Date = Date(), limit: Int = 60, calendar: Calendar = .current) -> [ReminderPlan] {
        var out: [ReminderPlan] = []
        for it in data.items where it.status == .owned {
            if let l = it.openLoan, let d = l.remindAt, d > now {
                out.append(ReminderPlan(id: "collezione.loan.\(l.id.uuidString)", itemID: it.id, title: "Prestito a \(l.person)",
                                        body: "«\(it.displayTitle)» è fuori dal \(Fmt.day(l.since)). Chiedilo indietro.", date: d))
            }
            if let w = it.warrantyUntil, let days = it.warrantyRemindDays, data.category(it.categoryID)?.features.warranty == true,
               let d0 = calendar.date(byAdding: .day, value: -days, to: w), let d = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: d0), d > now {
                out.append(ReminderPlan(id: "collezione.warranty.\(it.id.uuidString)", itemID: it.id, title: "Garanzia in scadenza",
                                        body: "La garanzia di «\(it.displayTitle)» scade il \(Fmt.day(w)).", date: d))
            }
        }
        return Array(out.sorted { $0.date < $1.date }.prefix(limit))
    }
}
