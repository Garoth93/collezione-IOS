import Foundation

// Generic article registry ("anagrafica"): nothing here knows about games,
// cards or comics. Categories, their fields and their functions are data.

// MARK: - Fields

public enum FieldKind: String, Codable, CaseIterable, Sendable {
    case text, number, date, bool, price, link, list

    public var title: String {
        switch self {
        case .text: return "Testo"
        case .number: return "Numero"
        case .date: return "Data"
        case .bool: return "Sì / No"
        case .price: return "Prezzo"
        case .link: return "Link"
        case .list: return "Lista valori"
        }
    }
}

public struct ListOption: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

/// Value of an extra field.
public enum FieldValue: Codable, Equatable, Hashable, Sendable {
    case text(String)
    case number(Double)
    case bool(Bool)
    case date(Date)

    private enum K: String, CodingKey { case t, n, b, d }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        if let v = try c.decodeIfPresent(String.self, forKey: .t) { self = .text(v); return }
        if let v = try c.decodeIfPresent(Double.self, forKey: .n) { self = .number(v); return }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .b) { self = .bool(v); return }
        self = .date(try c.decode(Date.self, forKey: .d))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        switch self {
        case .text(let v): try c.encode(v, forKey: .t)
        case .number(let v): try c.encode(v, forKey: .n)
        case .bool(let v): try c.encode(v, forKey: .b)
        case .date(let v): try c.encode(v, forKey: .d)
        }
    }

    public var isEmpty: Bool {
        if case .text(let s) = self { return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return false
    }

    public var text: String? { if case .text(let v) = self { return v }; return nil }
    public var number: Double? { if case .number(let v) = self { return v }; return nil }
    public var bool: Bool? { if case .bool(let v) = self { return v }; return nil }
    public var date: Date? { if case .date(let v) = self { return v }; return nil }
}

/// Extra field of a category. The order is the position in `Category.fields`.
public struct FieldDefinition: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: FieldKind
    public var options: [ListOption]
    public var required: Bool
    public var defaultValue: FieldValue?
    public var showInList: Bool
    public var filterable: Bool
    /// nil = whole category.
    public var subcategoryID: UUID?
    /// Removed or replaced while it had data: hidden, values kept.
    public var archived: Bool
    /// Which online datum fills this field (see `OnlineKey`), chosen by the user.
    public var onlineKey: String?
    /// Two pieces with different values here are not duplicates (card number, language…).
    public var identity: Bool

    public init(id: UUID = UUID(), name: String, kind: FieldKind = .text, options: [ListOption] = [], required: Bool = false,
                defaultValue: FieldValue? = nil, showInList: Bool = false, filterable: Bool = true,
                subcategoryID: UUID? = nil, archived: Bool = false, onlineKey: String? = nil, identity: Bool = false) {
        self.id = id; self.name = name; self.kind = kind; self.options = options; self.required = required
        self.defaultValue = defaultValue; self.showInList = showInList; self.filterable = filterable
        self.subcategoryID = subcategoryID; self.archived = archived; self.onlineKey = onlineKey; self.identity = identity
    }

    private enum K: String, CodingKey { case id, name, kind, options, required, defaultValue, showInList, filterable, subcategoryID, archived, onlineKey, identity }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        self.init(id: c.lenient(.id) ?? UUID(), name: c.lenient(.name) ?? "Campo", kind: c.lenient(.kind) ?? .text,
                  options: c.lenient(.options) ?? [], required: c.lenient(.required) ?? false, defaultValue: c.lenient(.defaultValue),
                  showInList: c.lenient(.showInList) ?? false, filterable: c.lenient(.filterable) ?? true,
                  subcategoryID: c.lenient(.subcategoryID), archived: c.lenient(.archived) ?? false, onlineKey: c.lenient(.onlineKey),
                  identity: c.lenient(.identity) ?? false)
    }

    public func option(named s: String) -> ListOption? {
        let q = Search.normalize(s)
        return options.first { Search.normalize($0.name) == q }
    }
}

// MARK: - Category

public struct Subcategory: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var code: String
    /// Online sources of this subcategory; empty = those of the category.
    public var sources: [String]

    public init(id: UUID = UUID(), name: String, code: String, sources: [String] = []) {
        self.id = id; self.name = name; self.code = code; self.sources = sources
    }

    private enum K: String, CodingKey { case id, name, code, sources }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        self.init(id: c.lenient(.id) ?? UUID(), name: c.lenient(.name) ?? "", code: c.lenient(.code) ?? "SUB", sources: c.lenient(.sources) ?? [])
    }
}

/// Functions the user switches on per category.
public struct CategoryFeatures: Codable, Equatable, Hashable, Sendable {
    public var series = false
    public var barcode = false
    public var online = false
    public var loans = false
    public var wishlist = false
    public var warranty = false
    /// Ids of the online sources, in order of preference (`OnlineSource`).
    public var sources: [String] = []
    /// How the category calls a series and its pieces ("Serie", "Volume").
    public var seriesLabel = "Serie"
    public var volumeLabel = "Volume"

    public init(series: Bool = false, barcode: Bool = false, online: Bool = false, loans: Bool = false, wishlist: Bool = false,
                warranty: Bool = false, sources: [String] = [], seriesLabel: String = "Serie", volumeLabel: String = "Volume") {
        self.series = series; self.barcode = barcode; self.online = online; self.loans = loans; self.wishlist = wishlist
        self.warranty = warranty; self.sources = sources; self.seriesLabel = seriesLabel; self.volumeLabel = volumeLabel
    }

    private enum K: String, CodingKey { case series, barcode, online, loans, wishlist, warranty, sources, seriesLabel, volumeLabel }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        self.init(series: c.lenient(.series) ?? false, barcode: c.lenient(.barcode) ?? false, online: c.lenient(.online) ?? false,
                  loans: c.lenient(.loans) ?? false, wishlist: c.lenient(.wishlist) ?? false, warranty: c.lenient(.warranty) ?? false,
                  sources: c.lenient(.sources) ?? [], seriesLabel: c.lenient(.seriesLabel) ?? "Serie", volumeLabel: c.lenient(.volumeLabel) ?? "Volume")
    }
}

public struct Category: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var code: String
    public var color: String
    public var icon: String
    /// How the category calls its subcategories ("Console", "Editore").
    public var subcategoryLabel: String
    public var subcategories: [Subcategory]
    public var fields: [FieldDefinition]
    public var features: CategoryFeatures

    public init(id: UUID = UUID(), name: String, code: String, color: String = "#5b4bd6", icon: String = "shippingbox.fill",
                subcategoryLabel: String = "Sottocategoria", subcategories: [Subcategory] = [], fields: [FieldDefinition] = [],
                features: CategoryFeatures = CategoryFeatures()) {
        self.id = id; self.name = name; self.code = code; self.color = color; self.icon = icon
        self.subcategoryLabel = subcategoryLabel; self.subcategories = subcategories; self.fields = fields; self.features = features
    }

    private enum K: String, CodingKey { case id, name, code, color, icon, subcategoryLabel, subcategories, fields, features }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        self.init(id: c.lenient(.id) ?? UUID(), name: c.lenient(.name) ?? "Categoria", code: c.lenient(.code) ?? "CAT",
                  color: c.lenient(.color) ?? Palette.defaultAccent, icon: c.lenient(.icon) ?? "shippingbox.fill",
                  subcategoryLabel: c.lenient(.subcategoryLabel) ?? "Sottocategoria", subcategories: c.lenient(.subcategories) ?? [],
                  fields: c.lenient(.fields) ?? [], features: c.lenient(.features) ?? CategoryFeatures())
    }

    /// Fields to show for a piece of that subcategory, in order.
    public func activeFields(for subcategoryID: UUID?) -> [FieldDefinition] {
        fields.filter { !$0.archived && ($0.subcategoryID == nil || $0.subcategoryID == subcategoryID) }
    }

    /// Online sources to ask for a piece, in order.
    public func sources(for subcategoryID: UUID?) -> [OnlineSource] {
        guard features.online else { return [] }
        let own = subcategory(subcategoryID)?.sources ?? []
        return (own.isEmpty ? features.sources : own).compactMap(OnlineSource.init(rawValue:))
    }

    public var activeFields: [FieldDefinition] { fields.filter { !$0.archived } }
    public var archivedFields: [FieldDefinition] { fields.filter(\.archived) }

    public func field(_ id: UUID) -> FieldDefinition? { fields.first { $0.id == id } }

    public func field(named s: String, subcategoryID: UUID? = nil) -> FieldDefinition? {
        let q = Search.key(s)
        let c = fields.filter { !$0.archived && Search.key($0.name) == q }
        return c.first { $0.subcategoryID != nil && $0.subcategoryID == subcategoryID } ?? c.first { $0.subcategoryID == nil }
    }

    public func subcategory(_ id: UUID?) -> Subcategory? {
        guard let id else { return nil }
        return subcategories.first { $0.id == id }
    }
}

// MARK: - Series

public struct Series: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var categoryID: UUID
    public var subcategoryID: UUID?
    /// Total volumes, editable; nil = unknown / ongoing.
    public var total: Int?
    public var notes: String

    public init(id: UUID = UUID(), name: String, categoryID: UUID, subcategoryID: UUID? = nil, total: Int? = nil, notes: String = "") {
        self.id = id; self.name = name; self.categoryID = categoryID; self.subcategoryID = subcategoryID
        self.total = total; self.notes = notes
    }

    private enum K: String, CodingKey { case id, name, categoryID, subcategoryID, total, notes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        self.init(id: c.lenient(.id) ?? UUID(), name: c.lenient(.name) ?? "Serie", categoryID: try c.decode(UUID.self, forKey: .categoryID),
                  subcategoryID: c.lenient(.subcategoryID), total: c.lenient(.total), notes: c.lenient(.notes) ?? "")
    }
}

// MARK: - Item

public struct Loan: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var person: String
    public var since: Date
    /// When to be reminded to ask for it back.
    public var remindAt: Date?
    public var returnedAt: Date?
    public var note: String

    public init(id: UUID = UUID(), person: String, since: Date = Date(), remindAt: Date? = nil, returnedAt: Date? = nil, note: String = "") {
        self.id = id; self.person = person; self.since = since; self.remindAt = remindAt; self.returnedAt = returnedAt; self.note = note
    }

    public var isOpen: Bool { returnedAt == nil }
}

public enum ItemStatus: String, Codable, Sendable { case owned, wish }

public struct Item: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// "GIO-PS2-0001": assigned once by the app, never changed or reused.
    /// Empty while the piece is only wished for.
    public var code: String
    public var categoryID: UUID
    public var subcategoryID: UUID?
    public var status: ItemStatus
    public var title: String
    /// File names; the first is the cover.
    public var photos: [String]
    public var condition: String?
    public var quantity: Int
    public var purchaseDate: Date?
    /// Per piece, like `estimatedValue`.
    public var purchasePrice: Double?
    public var estimatedValue: Double?
    public var location: String
    public var notes: String
    public var tags: [String]
    public var barcode: String
    public var seriesID: UUID?
    public var volume: Int?
    public var values: [UUID: FieldValue]
    public var loans: [Loan]
    public var warrantyUntil: Date?
    public var warrantyRemindDays: Int?
    /// Reason from the AI import; nil = nothing to check.
    public var toVerify: String?
    /// "source:id" of the online record used.
    public var onlineRef: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), code: String = "", categoryID: UUID, subcategoryID: UUID? = nil, status: ItemStatus = .owned, title: String = "",
                photos: [String] = [], condition: String? = nil, quantity: Int = 1, purchaseDate: Date? = nil, purchasePrice: Double? = nil,
                estimatedValue: Double? = nil, location: String = "", notes: String = "", tags: [String] = [], barcode: String = "",
                seriesID: UUID? = nil, volume: Int? = nil, values: [UUID: FieldValue] = [:], loans: [Loan] = [], warrantyUntil: Date? = nil,
                warrantyRemindDays: Int? = nil, toVerify: String? = nil, onlineRef: String? = nil, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.code = code; self.categoryID = categoryID; self.subcategoryID = subcategoryID; self.status = status
        self.title = title; self.photos = photos; self.condition = condition; self.quantity = quantity; self.purchaseDate = purchaseDate
        self.purchasePrice = purchasePrice; self.estimatedValue = estimatedValue; self.location = location; self.notes = notes
        self.tags = tags; self.barcode = barcode; self.seriesID = seriesID; self.volume = volume; self.values = values; self.loans = loans
        self.warrantyUntil = warrantyUntil; self.warrantyRemindDays = warrantyRemindDays; self.toVerify = toVerify; self.onlineRef = onlineRef
        self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    private enum K: String, CodingKey {
        case id, code, categoryID, subcategoryID, status, title, photos, condition, quantity, purchaseDate, purchasePrice, estimatedValue
        case location, notes, tags, barcode, seriesID, volume, values, loans, warrantyUntil, warrantyRemindDays, toVerify, onlineRef, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        let raw: [String: FieldValue] = c.lenient(.values) ?? [:]
        var values: [UUID: FieldValue] = [:]
        for (k, v) in raw { if let id = UUID(uuidString: k) { values[id] = v } }
        let created: Date = c.lenient(.createdAt) ?? Date()
        self.init(id: c.lenient(.id) ?? UUID(), code: c.lenient(.code) ?? "", categoryID: try c.decode(UUID.self, forKey: .categoryID),
                  subcategoryID: c.lenient(.subcategoryID), status: c.lenient(.status) ?? .owned, title: c.lenient(.title) ?? "",
                  photos: c.lenient(.photos) ?? [], condition: c.lenient(.condition), quantity: max(1, c.lenient(.quantity) ?? 1),
                  purchaseDate: c.lenient(.purchaseDate), purchasePrice: c.lenient(.purchasePrice), estimatedValue: c.lenient(.estimatedValue),
                  location: c.lenient(.location) ?? "", notes: c.lenient(.notes) ?? "", tags: c.lenient(.tags) ?? [], barcode: c.lenient(.barcode) ?? "",
                  seriesID: c.lenient(.seriesID), volume: c.lenient(.volume), values: values, loans: c.lenient(.loans) ?? [],
                  warrantyUntil: c.lenient(.warrantyUntil), warrantyRemindDays: c.lenient(.warrantyRemindDays), toVerify: c.lenient(.toVerify),
                  onlineRef: c.lenient(.onlineRef), createdAt: created, updatedAt: c.lenient(.updatedAt) ?? created)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.encode(id, forKey: .id)
        try c.encode(code, forKey: .code)
        try c.encode(categoryID, forKey: .categoryID)
        try c.encodeIfPresent(subcategoryID, forKey: .subcategoryID)
        try c.encode(status, forKey: .status)
        try c.encode(title, forKey: .title)
        try c.encode(photos, forKey: .photos)
        try c.encodeIfPresent(condition, forKey: .condition)
        try c.encode(quantity, forKey: .quantity)
        try c.encodeIfPresent(purchaseDate, forKey: .purchaseDate)
        try c.encodeIfPresent(purchasePrice, forKey: .purchasePrice)
        try c.encodeIfPresent(estimatedValue, forKey: .estimatedValue)
        try c.encode(location, forKey: .location)
        try c.encode(notes, forKey: .notes)
        try c.encode(tags, forKey: .tags)
        try c.encode(barcode, forKey: .barcode)
        try c.encodeIfPresent(seriesID, forKey: .seriesID)
        try c.encodeIfPresent(volume, forKey: .volume)
        try c.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.uuidString, $0.value) }), forKey: .values)
        try c.encode(loans, forKey: .loans)
        try c.encodeIfPresent(warrantyUntil, forKey: .warrantyUntil)
        try c.encodeIfPresent(warrantyRemindDays, forKey: .warrantyRemindDays)
        try c.encodeIfPresent(toVerify, forKey: .toVerify)
        try c.encodeIfPresent(onlineRef, forKey: .onlineRef)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
    }

    public var cover: String? { photos.first }
    public var openLoan: Loan? { loans.last(where: \.isOpen) }
    public var displayTitle: String { title.isEmpty ? "Senza titolo" : title }
}

// MARK: - Settings and root

public enum Appearance: String, Codable, CaseIterable, Sendable {
    case system, light, dark
    public var title: String {
        switch self {
        case .system: return "Sistema"
        case .light: return "Chiaro"
        case .dark: return "Scuro"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var seed = Palette.defaultAccent
    public var appearance = Appearance.system
    public var cloudBackup = true
    /// Look for covers and missing data after an import.
    public var autoEnrich = true
    public var gridView = true
    public var conditions: [ListOption] = AppSettings.defaultConditions

    public static let defaultConditions: [ListOption] = ["Nuovo", "Come nuovo", "Ottimo", "Buono", "Discreto", "Rovinato"]
        .map { ListOption(id: StableID.uuid("condition.\($0)"), name: $0) }

    public init() {}

    private enum K: String, CodingKey { case seed, appearance, cloudBackup, autoEnrich, gridView, conditions }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        seed = c.lenient(.seed) ?? Palette.defaultAccent
        appearance = c.lenient(.appearance) ?? .system
        cloudBackup = c.lenient(.cloudBackup) ?? true
        autoEnrich = c.lenient(.autoEnrich) ?? true
        gridView = c.lenient(.gridView) ?? true
        conditions = c.lenient(.conditions) ?? AppSettings.defaultConditions
    }
}

public struct CollectionData: Codable, Equatable, Sendable {
    public var categories: [Category]
    public var series: [Series]
    public var items: [Item]
    /// Last progressive used per prefix ("GIO-PS2"). Only grows.
    public var counters: [String: Int]
    public var settings: AppSettings
    public var revision: Int

    public init(categories: [Category] = [], series: [Series] = [], items: [Item] = [], counters: [String: Int] = [:],
                settings: AppSettings = AppSettings(), revision: Int = 0) {
        self.categories = categories; self.series = series; self.items = items; self.counters = counters
        self.settings = settings; self.revision = revision
    }

    /// First launch: the starting categories, ordinary editable data.
    public static func initial() -> CollectionData { CollectionData(categories: Presets.categories) }

    private enum K: String, CodingKey { case categories, series, items, counters, settings, revision }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        // Categories and items are required: a damaged file must not be
        // read as an empty collection.
        self.init(categories: try c.decode([Category].self, forKey: .categories), series: try c.decodeIfPresent([Series].self, forKey: .series) ?? [],
                  items: try c.decode([Item].self, forKey: .items), counters: c.lenient(.counters) ?? [:],
                  settings: c.lenient(.settings) ?? AppSettings(), revision: c.lenient(.revision) ?? 0)
    }

    /// Nothing of the user inside: never overwrites a backup.
    public var isEmpty: Bool { items.isEmpty && series.isEmpty && counters.isEmpty && categories == Presets.categories }

    public func category(_ id: UUID?) -> Category? { categories.first { $0.id == id } }
    public func item(_ id: UUID) -> Item? { items.first { $0.id == id } }
    public func series(_ id: UUID?) -> Series? {
        guard let id else { return nil }
        return series.first { $0.id == id }
    }

    public var photoNames: Set<String> { Set(items.flatMap(\.photos)) }
    public var locations: [String] { Set(items.map(\.location)).filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    public var allTags: [String] { Set(items.flatMap(\.tags)).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
}

// MARK: - Helpers

extension KeyedDecodingContainer {
    /// Missing or malformed value → nil (old and hand-edited files still open).
    func lenient<T: Decodable>(_ key: Key) -> T? { (try? decodeIfPresent(T.self, forKey: key)) ?? nil }
}

/// Fixed ids for preset data, from a name.
public enum StableID {
    public static func uuid(_ key: String) -> UUID {
        func fnv(_ seed: UInt64) -> UInt64 {
            var h = seed
            for b in key.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
            return h
        }
        let a = fnv(0xcbf2_9ce4_8422_2325), b = fnv(0x9ae1_6a3b_2f90_404f)
        var bytes = (0..<8).map { UInt8(truncatingIfNeeded: a >> (8 * UInt64($0))) } + (0..<8).map { UInt8(truncatingIfNeeded: b >> (8 * UInt64($0))) }
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

public enum Search {
    /// Lowercase, no accents, single spaces.
    public static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "it_IT")).lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Letters and digits only: "Yu-Gi-Oh!" = "yugioh", "da_verificare" = "Da verificare".
    public static func key(_ s: String) -> String { String(normalize(s).filter { $0.isLetter || $0.isNumber }) }

    /// Every word of the query appears in the text.
    public static func matches(_ query: String, _ text: String) -> Bool {
        let t = normalize(text)
        return normalize(query).split(separator: " ").allSatisfy { t.contains($0) }
    }

    /// 0…1, shared letter pairs: suggests which existing value is meant.
    public static func similarity(_ a: String, _ b: String) -> Double {
        let x = key(a), y = key(b), (s, l) = x.count < y.count ? (x, y) : (y, x)
        return s.count >= 3 && l.contains(s) ? max(letterPairs(a, b), 0.75) : letterPairs(a, b)
    }

    static func letterPairs(_ a: String, _ b: String) -> Double {
        let x = Array(key(a)), y = Array(key(b))
        if x == y { return 1 }
        guard x.count > 1, y.count > 1 else { return 0 }
        var pairs: [String: Int] = [:]
        for i in 0..<(x.count - 1) { pairs[String(x[i...(i + 1)]), default: 0] += 1 }
        var hit = 0
        for i in 0..<(y.count - 1) {
            let p = String(y[i...(i + 1)])
            if let n = pairs[p], n > 0 { pairs[p] = n - 1; hit += 1 }
        }
        return 2 * Double(hit) / Double(x.count + y.count - 2)
    }
}

/// Italian formats and tolerant parsing.
public enum Fmt {
    public static func number(_ v: Double, decimals: Int = 2) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.numberStyle = .decimal
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }

    public static func euro(_ v: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.numberStyle = .decimal
        f.minimumFractionDigits = v == v.rounded() ? 0 : 2
        f.maximumFractionDigits = 2
        return (f.string(from: NSNumber(value: v)) ?? "\(v)") + " €"
    }

    private static func formatter(_ format: String, _ locale: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale)
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = format
        f.isLenient = false
        return f
    }

    public static func day(_ d: Date) -> String { formatter("d MMM yyyy", "it_IT").string(from: d) }
    public static func isoDay(_ d: Date) -> String { formatter("yyyy-MM-dd", "en_US_POSIX").string(from: d) }

    /// "2024-03-09", "09/03/2024", "2024-03", "2024" (noon, so the day never shifts).
    public static func parseDay(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        for f in ["yyyy-MM-dd", "yyyy/MM/dd", "dd/MM/yyyy", "dd-MM-yyyy", "dd.MM.yyyy", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM", "MM/yyyy", "yyyy"] {
            guard let d = formatter(f, "en_US_POSIX").date(from: s) else { continue }
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = .current
            guard cal.component(.year, from: d) > 1000 else { continue }
            return cal.date(bySettingHour: 12, minute: 0, second: 0, of: d)
        }
        return nil
    }

    /// "12,50 €", "1.234,56", "1,234.56", "€ 5".
    public static func parseNumber(_ raw: String) -> Double? {
        var s = raw.filter { $0.isNumber || $0 == "," || $0 == "." || $0 == "-" }
        guard s.contains(where: \.isNumber) else { return nil }
        if let c = s.lastIndex(of: ","), let d = s.lastIndex(of: ".") {
            s = c > d ? s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") : s.replacingOccurrences(of: ",", with: "")
        } else if s.contains(",") {
            s = s.replacingOccurrences(of: ",", with: ".")
        } else if s.contains("."), raw.contains("€") || s.filter({ $0 == "." }).count > 1 {
            // Italian thousands: "1.500 €".
            let parts = s.split(separator: ".")
            if parts.count > 1, parts.dropFirst().allSatisfy({ $0.count == 3 }) { s = parts.joined() }
        }
        return Double(s)
    }

    public static func parseBool(_ raw: String) -> Bool? {
        switch Search.key(raw) {
        case "true", "si", "yes", "1", "vero", "x", "y", "s": return true
        case "false", "no", "0", "falso", "n": return false
        default: return nil
        }
    }
}

extension FieldDefinition {
    /// Text → value of this field's kind; nil when it does not fit. List
    /// values must be among the options (canonical spelling is used).
    public func parse(_ raw: String) -> FieldValue? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        switch kind {
        case .text, .link: return .text(s)
        case .number, .price: return Fmt.parseNumber(s).map { .number($0) }
        case .bool: return Fmt.parseBool(s).map { .bool($0) }
        case .date: return Fmt.parseDay(s).map { .date($0) }
        case .list: return option(named: s).map { .text($0.name) }
        }
    }

    public func display(_ v: FieldValue) -> String {
        switch v {
        case .text(let s): return s
        case .number(let n): return kind == .price ? Fmt.euro(n) : Fmt.number(n, decimals: 6)
        case .bool(let b): return b ? "Sì" : "No"
        case .date(let d): return Fmt.day(d)
        }
    }

    /// Plain form for JSON/CSV export and conversions.
    public func plain(_ v: FieldValue) -> String {
        switch v {
        case .text(let s): return s
        case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .bool(let b): return b ? "sì" : "no"
        case .date(let d): return Fmt.isoDay(d)
        }
    }
}
